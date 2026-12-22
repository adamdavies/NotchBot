// Run from the repo root with notch-demo and its dependencies installed alongside it.
import { readFile, writeFile, mkdir, unlink } from 'node:fs/promises'
import { createHash } from 'node:crypto'
import { createRequire } from 'node:module'
import { resolve } from 'node:path'
import assert from 'node:assert/strict'

const root = resolve('../notch-demo')
const require = createRequire(`${root}/package.json`)
const { createServer } = await import(require.resolve('vite'))
const { chromium } = require('playwright-core')
const sharp = require('sharp')
const output = 'Sources/NotchBot/Resources/Sprites'
const manifest = JSON.parse(await readFile(`${output}/manifest.json`, 'utf8'))
const previous = new Set(Object.values(manifest.layers).flatMap(Object.values))
manifest.layers = {}
await mkdir(`${output}/layers`, { recursive: true })
const server = await createServer({
  root,
  server: { host: '127.0.0.1', port: 0, hmr: false, watch: null },
  plugins: [{
    name: 'wardrobe',
    enforce: 'pre',
    transform(code, id) {
      if (!id.endsWith('/Character.tsx')) return
      // Mark paint boundaries in the demo without changing its animation rig.
      return code.replace('{!sleeping && glasses', '<g className="glasses">{!sleeping && glasses')
        .replace("{hat === 'Beanie'", `</g><g className="hat">{hat === 'Beanie'`)
        .replace(/<\/g>\s*<\/g>\s*\{working &&\s*!dog/, '</g></g></g>{working && !dog')
    },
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
        import { SpriteFrame } from './SpriteFrame.tsx'
        export function renderer(host) {
          const root = createRoot(host)
          return {
            draw: (props, mini) => flushSync(() => root.render(mini ? <Character {...props} /> : <SpriteFrame {...props} />)),
            dispose: () => root.unmount(),
          }
        }`
    },
  }],
})
// Choose the same name for shared layers regardless of which browser page finishes first.
async function publish(saved) {
  const names = new Map()
  manifest.layers = Object.fromEntries(Object.entries(manifest.layers).sort(([a], [b]) => a.localeCompare(b, 'en')))
  for (const [clip, files] of Object.entries(manifest.layers)) {
    for (const [key, hash] of Object.entries(files)) {
      if (!names.has(hash)) {
        const file = 'layers/' + `${clip}-${key}`.replaceAll(/[ /]/g, '-').replace(/-$/, '') + '.webp'
        names.set(hash, file)
        await writeFile(`${output}/${file}`, saved.get(hash))
        previous.delete(file)
      }
      files[key] = names.get(hash)
    }
  }
  await writeFile(`${output}/manifest.json`, JSON.stringify(manifest, null, 2) + '\n')
  for (const file of previous) {
    assert.match(file, /^layers\/[\w-]+\.webp$/)
    await unlink(`${output}/${file}`)
  }
}

let browser
try {
  await server.listen()
  browser = await chromium.launch({ channel: 'chrome' })
  const saved = new Map()
  const skins = { Cat: ['Bombay', 'Tabby', 'Siamese'], Robot: ['Pearl', 'Lilac', 'Cocoa'], Boxer: ['Boxer', 'Dalmatian', 'Husky'] }
  await Promise.all(Object.entries(skins).map(async ([pet, breeds]) => {
    const page = await browser.newPage()
    await page.goto(server.resolvedUrls.local[0])
    for (const [name, clip] of Object.entries(manifest.clips)) {
      const action = name.replace(/^Mini /, '')
      const layers = []
      for (const skin of breeds) {
        const outfit = skin === breeds[0] ? {} : { Skins: skin }
        for (const part of ['body', 'head', 'front']) layers.push([part, skin, outfit])
      }
      for (const Hats of ['Beanie', 'Sprout', 'Top hat', 'Crown', 'Starlight', 'Santa'])
        layers.push(['hat', Hats, { Hats }])
      if (!action.startsWith('Sleeping')) {
        for (const Glasses of ['Readers', 'Shades', 'Hearts', 'Aviators', 'Pixel', 'Visor'])
          layers.push(['glasses', Glasses, { Glasses }])
      }
      if (!clip.edge) {
        layers.push(['ground', '', { Glows: 'Ice' }])
        if (pet !== 'Robot' && !action.startsWith('Sleeping'))
          for (const part of ['collar', 'tag']) layers.push([part, '', { Glows: 'Ice' }])
      }
      const files = manifest.layers[`${pet}/${name}`] = {}
      for (const [part, item, outfit] of layers) {
        const key = `${part}/${item.replace(' ', '').replace(/^./, c => c.toLowerCase())}`
        const png = await page.evaluate(async ({ pet, part, outfit, action, clip, columns, fps }) => {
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
          root.draw({ pet, tier: 0, outfit, action, ms: i * 1000 / fps }, clip.surface === 'mini')
          const svg = host.querySelector('svg').cloneNode(true)
          const head = svg.querySelector('.head')
          const rig = head.parentElement.parentElement
          const collar = svg.querySelector('[data-level-glow="collar"]')
          const nodes = {
            body: [...rig.children].slice(0, [...rig.children].indexOf(head.parentElement)),
            head: [head],
            front: [...rig.children].slice([...rig.children].indexOf(head.parentElement) + 1)
              .concat([...rig.parentElement.children].slice([...rig.parentElement.children].indexOf(rig) + 1)),
            hat: [head.querySelector('.hat')],
            glasses: [head.querySelector('.glasses')],
            ground: [svg.querySelector('[data-level-glow="ground"]')],
            collar: [collar, collar?.nextElementSibling],
            tag: [collar?.nextElementSibling.nextElementSibling],
          }[part]
          if (!nodes.length) {
            root.dispose()
            return null
          }
          if (nodes.some(n => !n)) throw Error(`${pet} ${action} missing ${part}`)
          function isolate(parent) {
            for (const child of [...parent.children]) {
              if (child.tagName === 'defs' || nodes.includes(child)) continue
              if (nodes.some(node => child.contains(node))) isolate(child)
              else child.remove()
            }
          }
          isolate(svg)
          if (part === 'ground') {
            const [halo, rim] = nodes[0].querySelectorAll('ellipse')
            for (const ellipse of [halo, rim]) ellipse.setAttribute('cy', '157')
            halo.setAttribute('rx', '58')
            halo.setAttribute('opacity', '.8')
            rim.setAttribute('rx', '54')
            rim.setAttribute('fill-opacity', '.55')
            rim.setAttribute('stroke-width', '2.4')
          }
          svg.setAttribute('width', buffer.width)
          svg.setAttribute('height', buffer.height)
          const frame = new Image()
          frame.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg.outerHTML)
          await frame.decode()
          source.clearRect(0, 0, buffer.width, buffer.height)
          source.drawImage(frame, 0, 0)
          const x = (i % columns) * width, y = Math.floor(i / columns) * height
          ctx.drawImage(buffer, x, y, width, height)
          if (clip.surface === 'right') ctx.clearRect(x, y, clip.edge, height)
          if (clip.surface === 'bottom') ctx.clearRect(x, y, width, clip.edge)
        }
        root.dispose()
        return sheet.toDataURL()
        }, { pet, part, outfit, action, clip, columns: manifest.columns, fps: clip.fps ?? manifest.fps })
        if (!png) continue
        const bytes = Buffer.from(png.split(',')[1], 'base64')
        const hash = createHash('sha256').update(bytes).digest('hex')
        if (!saved.has(hash)) {
          const { data, info } = await sharp(bytes).webp({ lossless: true }).toBuffer({ resolveWithObject: true })
          saved.set(hash, data)
          assert.equal(info.width, clip.width * manifest.columns)
          assert.equal(info.height, clip.height * Math.ceil(clip.frames / manifest.columns))
        }
        files[key] = hash
      }
      console.log(pet, name, saved.size)
    }
  }))
  await publish(saved)
} finally {
  await browser?.close()
  await server.close()
}
