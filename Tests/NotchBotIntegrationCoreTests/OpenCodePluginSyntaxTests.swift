import Foundation
import Testing
@testable import NotchBotIntegrationCore

/// The plugin is assembled from a template rather than emitted by a JS toolchain, so a stray
/// edit can ship syntactically invalid JavaScript. Skipped when no `node` is on PATH.
@Test func generatedPluginIsSyntacticallyValidJavaScript() throws {
    guard let node = nodeExecutable() else { return }
    for includeCostTracking in [false, true] {
        let plugin = OpenCodePlugin.generate(
            hookPath: "/tmp/notchbot-hook",
            includeCostTracking: includeCostTracking
        )
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("notchbot-plugin-\(UUID().uuidString).mjs")
        try plugin.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }

        let process = Process()
        process.executableURL = node
        process.arguments = ["--check", url.path]
        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = Pipe()
        try process.run()
        let errorOutput = errorPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let diagnostic = "node --check rejected the generated plugin "
            + "(cost tracking: \(includeCostTracking)): "
            + String(decoding: errorOutput, as: UTF8.self)
        #expect(process.terminationStatus == 0, Comment(rawValue: diagnostic))
    }
}

@Test func generatedPluginHandlesOpenCodeV2Events() throws {
    guard let node = nodeExecutable() else { return }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).mjs")
    defer { try? FileManager.default.removeItem(at: url) }
    let plugin = OpenCodePlugin.generate(hookPath: "/unused", includeCostTracking: true)
    try plugin.write(to: url, atomically: true, encoding: .utf8)
    let process = Process()
    process.executableURL = node
    process.arguments = ["--input-type=module", "-e", #"""
    import assert from "node:assert/strict"
    import { pathToFileURL } from "node:url"
    const plugin = (await import(pathToFileURL(process.argv[1]))).default
    const sent = [], replies = []
    globalThis.Bun = { spawn(args) {
      return {
        stdin: { write(json) { sent.push({kind: args[4], ...JSON.parse(json)}) }, end() {} },
        stdout: '{"decision":"allowOnce"}', exited: Promise.resolve(0), kill() {},
      }
    }}
    const sessionID = "child", model = { id: "private", providerID: "private" }
    let context, finish
    const done = new Promise(resolve => { finish = resolve })
    const dispose = await plugin.setup({
      location: { directory: "/demo" },
      tool: { hook() {} },
      session: { hook(name, fn) { context = fn } },
      model: { list: async () => ({data: [{...model, limit: {context: 100}}]}) },
      permission: { reply: async input => replies.push(input) },
      event: { async *subscribe({types}) {
        const events = [
          ["session.created", {parentID: "parent"}],
          ["session.execution.started", {}],
          ["session.step.ended", {cost: 1, tokens: {input: 60, output: 2}}],
          ["session.step.ended", {cost: 0, tokens: {input: 61, output: 0}}],
          ["session.step.ended", {cost: 0, tokens: {input: 61, output: 3}}],
          ["permission.asked", {id: "perm", action: "read", resources: ["file"], save: ["*"]}],
          ["permission.replied", {requestID: "perm"}],
          ["session.execution.succeeded", {}],
        ]
        await context({sessionID, model})
        for (const [index, [type, data]] of events.entries()) {
          if (types.includes(type)) yield {type, id: `${type}-${index}`, data: {sessionID, ...data}}
          await new Promise(setImmediate)
        }
        finish()
      }},
    })
    await done
    await dispose()
    assert(sent.some(e => e.kind === "working" && e.parent_session_id === "parent"))
    assert(sent.some(e => e.cost_usd === 1 && e.context_window.used_percentage === 62))
    // An unpriced answered step re-reports the unchanged total so the cycle reads as tracked.
    assert.equal(sent.filter(e => "cost_usd" in e).length, 2)
    assert(sent.some(e => e.cost_usd === 1 && e.context_window?.used_percentage === 64))
    assert(!JSON.stringify(sent).includes("private"))
    assert(sent.some(e => e.permission_can_always === false))
    assert.deepEqual(replies, [{sessionID, requestID: "perm", decision: "once"}])
    assert(sent.some(e => e.kind === "request_resolved" && e.request_id === "perm"))
    assert.equal(sent.at(-1).kind, "cleared")
    """#, url.path]
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
}

private func nodeExecutable() -> URL? {
    for path in ["/opt/homebrew/bin/node", "/usr/local/bin/node", "/usr/bin/node"]
    where FileManager.default.isExecutableFile(atPath: path) {
        return URL(fileURLWithPath: path)
    }
    return nil
}
