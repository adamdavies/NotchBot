// Run from the repo root with notch-demo and its dependencies installed alongside it.
import { readFile, writeFile } from 'node:fs/promises'
import { createRequire } from 'node:module'
import { dirname, resolve } from 'node:path'
import assert from 'node:assert/strict'

const root = resolve('../notch-demo')
const require = createRequire(`${root}/package.json`)
const { createServer } = await import(require.resolve('vite'))
const { chromium } = require('playwright-core')
const sharp = require('sharp')
const output = 'Sources/NotchBot/Resources/Sprites'
const manifest = JSON.parse(await readFile(`${output}/manifest.json`, 'utf8'))
const server = await createServer({
  root,
  server: { host: '127.0.0.1', port: 0, hmr: false, watch: null },
  plugins: [{
    name: 'mini-sprites',
    resolveId(id) {
      if (id === '/mini.jsx') return `${root}/mini.jsx`
    },
    load(id) {
      if (id !== `${root}/mini.jsx`) return
      return `
        import React from 'react'
        import { createRoot } from 'react-dom/client'
        import { flushSync } from 'react-dom'
        import { Character } from './Character.tsx'
        export function renderer(host) {
          const root = createRoot(host)
          return {
            draw: props => flushSync(() => root.render(<Character {...props} />)),
            dispose: () => root.unmount(),
          }
        }`
    },
  }],
})
let browser
try {
  await server.listen()
  browser = await chromium.launch({ channel: 'chrome' })
  const page = await browser.newPage()
  await page.goto(server.resolvedUrls.local[0])
  for (const action of ['Wave', 'Success', 'Idle', 'Working', 'Sleeping']) {
    const name = `Mini ${action}`
    // The upright wave needs the full motion cycle, not the side peek's entrance and exit.
    const { frames, loop } = manifest.clips[action === 'Wave' ? 'Idle' : action]
    const clip = loop
      ? { width: 56, height: 60, frames: frames * 60 / manifest.fps, fps: 60, loop, surface: 'mini' }
      : { width: 64, height: 68, frames, loop, surface: 'mini' }
    manifest.clips[name] = clip
    for (const { files, ...costume } of manifest.costumes) {
      const png = await page.evaluate(async ({ costume, action, clip, columns, fps }) => {
        const { renderer } = await import('/mini.jsx')
        const { width, height, frames } = clip
        const host = document.createElement('div')
        const root = renderer(host)
        const sheet = document.createElement('canvas')
        sheet.width = columns * width
        sheet.height = Math.ceil(frames / columns) * height
        const ctx = sheet.getContext('2d')
        ctx.imageSmoothingQuality = 'high'
        // Downsample each 4× raster separately to avoid filtering across frame boundaries.
        const buffer = document.createElement('canvas')
        buffer.width = width * 4
        buffer.height = height * 4
        const source = buffer.getContext('2d')
        for (let i = 0; i < frames; i++) {
          root.draw({ ...costume, action, ms: i * 1000 / fps })
          const svg = host.querySelector('svg')
          svg.setAttribute('width', buffer.width)
          svg.setAttribute('height', buffer.height)
          const frame = new Image()
          frame.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg.outerHTML)
          await frame.decode()
          source.clearRect(0, 0, buffer.width, buffer.height)
          source.drawImage(frame, 0, 0)
          ctx.drawImage(buffer, (i % columns) * width, Math.floor(i / columns) * height, width, height)
        }
        root.dispose()
        return sheet.toDataURL()
      }, { costume, action, clip, columns: manifest.columns, fps: clip.fps ?? manifest.fps })
      files[name] = `${dirname(files.Idle)}/mini-${action.toLowerCase()}.webp`
      const info = await sharp(Buffer.from(png.split(',')[1], 'base64'))
        .webp({ lossless: true }).toFile(`${output}/${files[name]}`)
      assert.equal(info.width, clip.width * manifest.columns)
      assert.equal(info.height, clip.height * Math.ceil(clip.frames / manifest.columns))
    }
  }
  await writeFile(`${output}/manifest.json`, JSON.stringify(manifest, null, 2) + '\n')
} finally {
  await browser?.close()
  await server.close()
}
