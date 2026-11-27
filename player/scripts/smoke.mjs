/**
 * Headless smoke test of the BUILT player (assets/player): the exact files the app bundles.
 *
 * It serves them the way the app's loopback server does (127.0.0.1, random port, secret token
 * path, strict MIME types, CSP header), drives the page only through `window.dfx.receive` and
 * reads events from `window.__dfxEvents` (the bridge's fallback when no Flutter channel exists).
 *
 *   npm run smoke                       # everything
 *   SMOKE_ONLY=parity,clips npm run smoke
 *   SMOKE_HEADED=1 npm run smoke        # watch it
 *
 * Checks: boot + ready, heartbeat, bad commands, library text playback, release clips (json_quat,
 * glb, the 90% bone-coverage rule both ways, size cap, bad JSON, unsupported format), stop,
 * camera with a fake device (start, model, tracking, background stop), and recognizer parity
 * with the PyTorch pipeline on the fixture exported with the bundled weights.
 * Writes screenshots to player/.smoke/. Exits 1 on any failure.
 */
import { randomBytes } from 'node:crypto'
import { existsSync, readFileSync } from 'node:fs'
import { mkdir, readFile, stat } from 'node:fs/promises'
import { createServer } from 'node:http'
import { createRequire } from 'node:module'
import { dirname, extname, join, resolve, sep } from 'node:path'
import { fileURLToPath } from 'node:url'
import { gunzipSync } from 'node:zlib'

const require = createRequire(import.meta.url)
let chromium
try {
  ;({ chromium } = require('playwright'))
} catch {
  console.error('Playwright is not installed. Run: npm i --no-save playwright && npx playwright install chromium')
  process.exit(2)
}

const playerDir = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const assetsDir = resolve(playerDir, '..', 'assets', 'player')
const shotsDir = join(playerDir, '.smoke')
const parityPath = join(playerDir, 'fixtures', 'recognizer-parity.json.gz')
const only = new Set((process.env.SMOKE_ONLY ?? '').split(',').filter(Boolean))
const wants = (name) => !only.size || only.has(name)

// Same policy the app's server sends (lib/player/asset_server.dart).
const CSP = "default-src 'none'; script-src 'self' 'wasm-unsafe-eval' 'unsafe-eval'; connect-src 'self' data: blob:; img-src 'self' data: blob:; media-src 'self' blob: mediastream:; style-src 'self'; worker-src 'self' blob:; font-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json',
  '.wasm': 'application/wasm',
  '.glb': 'model/gltf-binary',
  '.gz': 'application/gzip',
}

// ── server ──────────────────────────────────────────────────────────────────────────────────────
function serve(token) {
  const prefix = `/${token}/player/`
  const server = createServer(async (req, res) => {
    const fail = (status) => {
      res.writeHead(status, { 'Content-Type': 'text/plain', 'Cache-Control': 'no-store' })
      res.end(String(status))
    }
    if (req.method !== 'GET' && req.method !== 'HEAD') return fail(405)
    const path = decodeURIComponent((req.url ?? '').split('?')[0])
    if (!path.startsWith(prefix)) return fail(404)
    const file = resolve(assetsDir, path.slice(prefix.length))
    if (!file.startsWith(assetsDir + sep)) return fail(403)
    try {
      if (!(await stat(file)).isFile()) return fail(404)
      const body = await readFile(file)
      res.writeHead(200, {
        'Content-Type': MIME[extname(file)] ?? 'application/octet-stream',
        'Content-Length': body.length,
        'Cache-Control': 'no-store',
        'X-Content-Type-Options': 'nosniff',
        'Cross-Origin-Resource-Policy': 'same-origin',
        ...(file.endsWith('.html') ? { 'Content-Security-Policy': CSP, 'Referrer-Policy': 'no-referrer' } : {}),
      })
      res.end(req.method === 'HEAD' ? undefined : body)
    } catch {
      fail(404)
    }
  })
  return new Promise((done) => server.listen(0, '127.0.0.1', () => done(server)))
}

// ── tiny harness ────────────────────────────────────────────────────────────────────────────────
const results = []
async function check(name, fn) {
  const started = Date.now()
  try {
    const note = await fn()
    results.push({ name, ok: true, note: note ?? '', ms: Date.now() - started })
    console.log(`  ok    ${name}${note ? `  (${note})` : ''}`)
  } catch (error) {
    results.push({ name, ok: false, note: error instanceof Error ? error.message : String(error), ms: Date.now() - started })
    console.log(`  FAIL  ${name}: ${error instanceof Error ? error.message : error}`)
  }
}
function assert(condition, message) {
  if (!condition) throw new Error(message)
}

class Events {
  constructor(page) {
    this.page = page
    this.all = []
  }
  async pull() {
    const fresh = await this.page.evaluate((from) => (window.__dfxEvents ?? []).slice(from), this.all.length)
    this.all.push(...fresh)
  }
  /** Next event at index >= `from` that matches; polls the page every 50 ms. */
  async wait(match, { from = 0, timeout = 15000, what = 'event' } = {}) {
    const deadline = Date.now() + timeout
    for (;;) {
      await this.pull()
      for (let i = from; i < this.all.length; i += 1) if (match(this.all[i])) return { event: this.all[i], index: i }
      if (Date.now() > deadline) throw new Error(`timed out after ${timeout} ms waiting for ${what}`)
      await new Promise((r) => setTimeout(r, 50))
    }
  }
  mark() {
    return this.all.length
  }
}

const send = (page, command) => page.evaluate((json) => window.dfx.receive(json), JSON.stringify(command))

// ── clip fixtures ───────────────────────────────────────────────────────────────────────────────
const dataUrl = (mime, bytes) => `data:${mime};base64,${Buffer.from(bytes).toString('base64')}`

/** A release-style json_quat: the motion file with rotations rounded (real exports are compact). */
function jsonQuat(file, rename = () => null) {
  const compact = {
    ...file,
    tracks: file.tracks.map((t) => ({ ...t, bone: rename(t.bone) ?? t.bone, values: t.values.map((v) => Math.round(v * 1e5) / 1e5) })),
  }
  return Buffer.from(JSON.stringify(compact))
}

/** Minimal GLB 2.0: one node per bone and one LINEAR rotation animation sampled at file.fps. */
function glbOf(file) {
  const tracks = file.tracks.filter((t) => t.path === 'rotation')
  const n = file.frameCount
  const times = new Float32Array(n).map((_, k) => k / file.fps)
  const chunks = [Buffer.from(times.buffer)]
  const bufferViews = [{ buffer: 0, byteOffset: 0, byteLength: times.byteLength }]
  const accessors = [{ bufferView: 0, componentType: 5126, count: n, type: 'SCALAR', min: [0], max: [times[n - 1]] }]
  let offset = times.byteLength
  for (const t of tracks) {
    const values = Float32Array.from(t.values)
    chunks.push(Buffer.from(values.buffer))
    bufferViews.push({ buffer: 0, byteOffset: offset, byteLength: values.byteLength })
    accessors.push({ bufferView: bufferViews.length - 1, componentType: 5126, count: n, type: 'VEC4' })
    offset += values.byteLength
  }
  const bin = Buffer.concat(chunks)
  const json = {
    asset: { version: '2.0', generator: 'deafference smoke' },
    scene: 0,
    scenes: [{ nodes: tracks.map((_, i) => i) }],
    nodes: tracks.map((t) => ({ name: t.bone })),
    buffers: [{ byteLength: bin.length }],
    bufferViews,
    accessors,
    animations: [
      {
        name: 'sign',
        samplers: tracks.map((_, i) => ({ input: 0, output: i + 1, interpolation: 'LINEAR' })),
        channels: tracks.map((_, i) => ({ sampler: i, target: { node: i, path: 'rotation' } })),
      },
    ],
  }
  const pad = (buf, byte) => Buffer.concat([buf, Buffer.alloc((4 - (buf.length % 4)) % 4, byte)])
  const jsonChunk = pad(Buffer.from(JSON.stringify(json)), 0x20)
  const binChunk = pad(bin, 0)
  const header = Buffer.alloc(12)
  header.writeUInt32LE(0x46546c67, 0)
  header.writeUInt32LE(2, 4)
  header.writeUInt32LE(12 + 8 + jsonChunk.length + 8 + binChunk.length, 8)
  const chunkHeader = (length, type) => {
    const h = Buffer.alloc(8)
    h.writeUInt32LE(length, 0)
    h.writeUInt32LE(type, 4)
    return h
  }
  return Buffer.concat([header, chunkHeader(jsonChunk.length, 0x4e4f534a), jsonChunk, chunkHeader(binChunk.length, 0x004e4942), binChunk])
}

// ── run ─────────────────────────────────────────────────────────────────────────────────────────
async function main() {
  assert(existsSync(join(assetsDir, 'player.js')), `no built player at ${assetsDir}; run npm run build`)
  await mkdir(shotsDir, { recursive: true })
  const token = randomBytes(16).toString('hex')
  const server = await serve(token)
  const origin = `http://127.0.0.1:${server.address().port}`
  const browser = await chromium.launch({
    headless: !process.env.SMOKE_HEADED,
    args: ['--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream', '--enable-unsafe-swiftshader', '--use-angle=swiftshader', '--ignore-gpu-blocklist'],
  })
  // A phone-shaped viewport, as in the app.
  const context = await browser.newContext({ viewport: { width: 390, height: 600 }, deviceScaleFactor: 1 })
  await context.grantPermissions(['camera'], { origin })
  const page = await context.newPage()
  const pageErrors = []
  const cspViolations = []
  const offOrigin = []
  page.on('pageerror', (error) => pageErrors.push(error.message))
  page.on('console', (message) => {
    if (/Content Security Policy|Refused to/i.test(message.text())) cspViolations.push(message.text())
  })
  page.on('request', (request) => {
    const url = request.url()
    if (!url.startsWith(origin) && !url.startsWith('data:') && !url.startsWith('blob:')) offOrigin.push(url)
  })
  const failedAssets = []
  page.on('response', (response) => {
    const url = response.url()
    if (url.startsWith(origin) && response.status() >= 400 && !url.endsWith('/asl/missing.json')) failedAssets.push(`${response.status()} ${url.slice(origin.length)}`)
  })
  const events = new Events(page)
  const base = `${origin}/${token}/player/index.html?debug=1`
  let ready = null

  console.log(`player smoke @ ${origin}/<token>/player/  (assets: ${assetsDir})`)

  await check('boot: page loads and emits loaded{protocol:1}', async () => {
    await page.goto(base)
    const { event } = await events.wait((e) => e.type === 'loaded', { what: 'loaded' })
    assert(event.protocol === 1, `protocol ${event.protocol}`)
  })

  await check('server: token path required, traversal refused', async () => {
    const statusOf = async (path) => (await fetch(`${origin}${path}`)).status
    assert((await statusOf('/player/index.html')) === 404, 'served without token')
    assert((await statusOf(`/${token}/player/%2e%2e/%2e%2e/package.json`)) !== 200, 'traversal served a file')
    assert((await statusOf(`/${token}/player/asl/mediapipe/0.5.1675471629/holistic_solution_simd_wasm_bin.wasm`)) === 200, 'wasm not served')
  })

  await check('init -> ready (avatar, 250-word library, recognizer installed, prototype flag)', async () => {
    const from = events.mark()
    await send(page, { type: 'init', reducedMotion: false })
    const { event } = await events.wait((e) => e.type === 'ready' || (e.type === 'error' && e.code !== 'bad_command'), { from, timeout: 90000, what: 'ready' })
    assert(event.type === 'ready', `error: ${event.code} ${event.message}`)
    ready = event
    assert(event.protocol === 1, 'protocol')
    assert(event.avatar === true, 'avatar did not load (WebGL?)')
    assert(event.library.words.length === 250, `${event.library.words.length} words`)
    assert(event.library.reviewed === false && event.library.approved === 0, 'library claims Deaf review; the bundled library has none approved')
    assert(event.recognizer.installed === true, 'recognizer not installed')
    assert(typeof event.engine.version === 'string' && event.engine.version.length > 0, 'engine version')
    const second = events.mark()
    await send(page, { type: 'init' })
    await events.wait((e) => e.type === 'ready', { from: second, timeout: 5000, what: 'memoized ready' })
    return `engine ${event.engine.version}, three r${event.engine.three}, ${event.library.fps} fps`
  })

  await check('heartbeat every ~2 s', async () => {
    const from = events.mark()
    const a = await events.wait((e) => e.type === 'heartbeat', { from, timeout: 3500, what: 'heartbeat' })
    const b = await events.wait((e) => e.type === 'heartbeat', { from: a.index + 1, timeout: 3500, what: 'second heartbeat' })
    const gap = b.event.t - a.event.t
    assert(gap > 1500 && gap < 3000, `gap ${gap} ms`)
    return `${Math.round(gap)} ms`
  })

  await check('bad command -> error{bad_command}, page keeps working', async () => {
    const from = events.mark()
    await page.evaluate(() => window.dfx.receive('{"type":"format-disk"}'))
    await page.evaluate(() => window.dfx.receive('not json'))
    await events.wait((e) => e.type === 'error' && e.code === 'bad_command', { from, timeout: 2000, what: 'bad_command' })
  })

  if (wants('text')) {
    await check('playText "hello thank you water" -> tokens, playing, idle', async () => {
      await send(page, { type: 'setRate', rate: 1.5 })
      const from = events.mark()
      await send(page, { type: 'playText', requestId: 't1', text: 'hello thank you water' })
      const tokens = (await events.wait((e) => e.type === 'tokens' && e.requestId === 't1', { from, what: 'tokens' })).event
      const signed = tokens.tokens.filter((t) => t.gloss)
      assert(signed.length >= 2, `only ${signed.length} signed tokens: ${JSON.stringify(tokens.tokens)}`)
      await events.wait((e) => e.type === 'playback' && e.requestId === 't1' && e.state === 'playing', { from, what: 'playing' })
      await page.waitForTimeout(700)
      await page.screenshot({ path: join(shotsDir, 'avatar-signing.png') })
      await events.wait((e) => e.type === 'playback' && e.requestId === 't1' && e.state === 'idle', { from, timeout: 30000, what: 'idle' })
      return tokens.tokens.map((t) => t.gloss ?? `(${t.text})`).join(' ')
    })

    await check('stop mid-sign -> idle', async () => {
      const from = events.mark()
      await send(page, { type: 'playText', requestId: 't2', text: 'hello water' })
      await events.wait((e) => e.type === 'playback' && e.requestId === 't2' && e.state === 'playing', { from, what: 'playing' })
      await send(page, { type: 'stop' })
      await events.wait((e) => e.type === 'playback' && e.state === 'idle', { from, timeout: 2000, what: 'idle after stop' })
    })

    await check('playText caps input at 500 chars', async () => {
      const from = events.mark()
      await send(page, { type: 'playText', requestId: 't3', text: 'water '.repeat(400) })
      const tokens = (await events.wait((e) => e.type === 'tokens' && e.requestId === 't3', { from, what: 'tokens' })).event
      assert(tokens.tokens.length <= 100, `${tokens.tokens.length} tokens from a 2400-char text`)
      await send(page, { type: 'stop' })
      return `${tokens.tokens.length} tokens`
    })
  }

  if (wants('clips')) {
    const gloss = ready?.library.words.find((w) => /hello/i.test(w.gloss))?.gloss ?? ready?.library.words[0]?.gloss
    const file = gloss ? await page.evaluate((g) => window.__dfxDebug.motionFile(g), gloss) : null
    const play = async (requestId, clips) => {
      const from = events.mark()
      await send(page, { type: 'playClips', requestId, clips })
      const { event } = await events.wait((e) => e.requestId === requestId && (e.type === 'unplayable' || (e.type === 'playback' && e.state === 'playing')), { from, timeout: 15000, what: `${requestId} outcome` })
      return { event, from }
    }
    const ref = (url, format = 'json_quat') => ({ url, format, rig: 'deafference-avatar-v1', gloss: gloss ?? 'X', fps: 30 })

    await check('release clip json_quat plays to idle', async () => {
      assert(file, 'no motion file from the debug hook')
      const bytes = jsonQuat(file)
      assert(bytes.length < 600 * 1024, `fixture is ${bytes.length} bytes`)
      const { event, from } = await play('c1', [ref(dataUrl('application/json', bytes))])
      assert(event.type === 'playback', `unplayable: ${event.code} ${event.reason}`)
      await events.wait((e) => e.type === 'playback' && e.requestId === 'c1' && e.state === 'idle', { from, timeout: 20000, what: 'idle' })
      return `${gloss}, ${(bytes.length / 1024).toFixed(0)} KB, ${file.frameCount} frames`
    })

    await check('release clip glb (sampled) plays', async () => {
      const bytes = glbOf(file)
      const { event } = await play('c2', [ref(dataUrl('model/gltf-binary', bytes), 'glb')])
      assert(event.type === 'playback', `unplayable: ${event.code} ${event.reason}`)
      await send(page, { type: 'stop' })
      return `${(bytes.length / 1024).toFixed(0)} KB`
    })

    await check('two clips join into one sequence (tokens x2)', async () => {
      const url = dataUrl('application/json', jsonQuat(file))
      const from = events.mark()
      await send(page, { type: 'playClips', requestId: 'c3', clips: [ref(url), ref(url)] })
      const tokens = (await events.wait((e) => e.type === 'tokens' && e.requestId === 'c3', { from, what: 'tokens' })).event
      assert(tokens.tokens.length === 2, `${tokens.tokens.length} tokens`)
      await send(page, { type: 'stop' })
    })

    await check('coverage 96% (2 of 47 bones renamed) still plays', async () => {
      const renamed = new Set(file.tracks.slice(0, 2).map((t) => t.bone))
      const { event } = await play('c4', [ref(dataUrl('application/json', jsonQuat(file, (b) => (renamed.has(b) ? `other_${b}` : null))))])
      assert(event.type === 'playback', `unplayable: ${event.code} ${event.reason}`)
      await send(page, { type: 'stop' })
    })

    await check('coverage < 90% (10 bones renamed) -> unplayable{coverage}', async () => {
      const renamed = new Set(file.tracks.slice(0, 10).map((t) => t.bone))
      const { event } = await play('c5', [ref(dataUrl('application/json', jsonQuat(file, (b) => (renamed.has(b) ? `other_${b}` : null))))])
      assert(event.type === 'unplayable' && event.code === 'coverage', JSON.stringify(event))
      assert(event.coverage > 0.7 && event.coverage < 0.9, `coverage ${event.coverage}`)
      return `coverage ${event.coverage.toFixed(3)}`
    })

    await check('no signing bones -> unplayable{coverage: 0}', async () => {
      const { event } = await play('c6', [ref(dataUrl('application/json', jsonQuat(file, (b) => `mixamorig:${b}`)))])
      assert(event.type === 'unplayable' && event.code === 'coverage' && event.coverage === 0, JSON.stringify(event))
    })

    await check('oversize clip -> unplayable{clip_too_large}', async () => {
      const { event } = await play('c7', [ref(dataUrl('application/json', Buffer.alloc(700 * 1024, 0x20)))])
      assert(event.type === 'unplayable' && event.code === 'clip_too_large', JSON.stringify(event))
    })

    await check('bad JSON -> unplayable{clip_invalid}', async () => {
      const { event } = await play('c8', [ref(dataUrl('application/json', Buffer.from('{"schema":')))])
      assert(event.type === 'unplayable' && event.code === 'clip_invalid', JSON.stringify(event))
    })

    await check('fbx -> unplayable{clip_format}', async () => {
      const { event } = await play('c9', [ref(dataUrl('application/octet-stream', Buffer.from('fbx')), 'fbx')])
      assert(event.type === 'unplayable' && event.code === 'clip_format', JSON.stringify(event))
    })

    await check('missing file -> unplayable{clip_http}', async () => {
      const { event } = await play('c10', [ref(`${origin}/${token}/player/asl/missing.json`)])
      assert(event.type === 'unplayable' && event.code === 'clip_http', JSON.stringify(event))
    })

    await check('empty clip list -> unplayable{no_clips}', async () => {
      const { event } = await play('c11', [])
      assert(event.type === 'unplayable' && event.code === 'no_clips', JSON.stringify(event))
    })
  }

  if (wants('camera')) {
    await check('camera: start -> ready, model ready (250 labels), tracking fps > 0, stop -> off', async () => {
      const from = events.mark()
      await send(page, { type: 'showView', view: 'camera' })
      await send(page, { type: 'camera.start' })
      const state = (await events.wait((e) => e.type === 'camera' && (e.state === 'ready' || e.state === 'error'), { from, timeout: 90000, what: 'camera ready' })).event
      assert(state.state === 'ready', `camera error ${state.errorCode}`)
      const model = (await events.wait((e) => e.type === 'model' && (e.status === 'ready' || e.status === 'error' || e.status === 'missing'), { from, timeout: 30000, what: 'model' })).event
      assert(model.status === 'ready' && model.metrics?.labels === 250, `model ${model.status} ${JSON.stringify(model.metrics)}`)
      const tracking = (await events.wait((e) => e.type === 'tracking' && e.fps > 0, { from, timeout: 60000, what: 'tracking' })).event
      await page.screenshot({ path: join(shotsDir, 'camera.png') })
      await page.waitForTimeout(500)
      await events.pull()
      const slow = events.all.slice(from).some((e) => e.type === 'camera' && e.errorCode === 'too_slow')
      const stopFrom = events.mark()
      await send(page, { type: 'camera.stop' })
      await events.wait((e) => e.type === 'camera' && e.state === 'off', { from: stopFrom, timeout: 5000, what: 'off' })
      return `tracking ${tracking.fps.toFixed(1)} fps${slow ? '; too_slow guard fired (software GL)' : ''}`
    })

    await check('camera: page hidden -> camera off', async () => {
      const from = events.mark()
      await send(page, { type: 'camera.start' })
      await events.wait((e) => e.type === 'camera' && (e.state === 'ready' || e.state === 'error'), { from, timeout: 30000, what: 'ready' })
      const hiddenFrom = events.mark()
      await page.evaluate(() => {
        Object.defineProperty(document, 'hidden', { configurable: true, get: () => true })
        Object.defineProperty(document, 'visibilityState', { configurable: true, get: () => 'hidden' })
        document.dispatchEvent(new Event('visibilitychange'))
      })
      await events.wait((e) => e.type === 'camera' && e.state === 'off', { from: hiddenFrom, timeout: 5000, what: 'off' })
      await page.evaluate(() => {
        delete document.hidden
        delete document.visibilityState
      })
      await send(page, { type: 'showView', view: 'avatar' })
    })
  }

  if (wants('parity')) {
    await check('recognizer parity with PyTorch (logits within 2e-3, same top-1)', async () => {
      assert(existsSync(parityPath), `missing ${parityPath}; run npm run sync-assets`)
      const parity = JSON.parse(gunzipSync(readFileSync(parityPath)).toString('utf8'))
      assert(parity.schema === 'deafference.recognizer-parity', 'not a parity file')
      const weights = JSON.parse(readFileSync(join(assetsDir, 'asl', 'recognizer', 'recognizer.json'), 'utf8')).weights.sha256
      assert(parity.model.weightsSha256 === weights, `fixture is for weights ${parity.model.weightsSha256.slice(0, 12)}, bundled ${weights.slice(0, 12)}`)
      let worst = 0
      let compared = 0
      const failures = []
      for (const c of parity.cases) {
        const got = await page.evaluate(async ({ raw, frames, aspect }) => {
          const values = Float64Array.from(raw, (v) => (v === null ? Number.NaN : v))
          const r = await window.__dfxDebug.recognizeRaw(values, frames, aspect, true)
          return { ok: r.ok, reason: r.reason ?? null, logits: r.logits ? Array.from(r.logits) : null }
        }, { raw: c.raw, frames: c.frames, aspect: c.aspect })
        const e = c.expect
        if (!e.ok) {
          if (got.ok || got.reason !== e.reason) failures.push(`${c.name}: ok=${got.ok} reason=${got.reason}, pipeline ${e.reason}`)
          continue
        }
        if (!e.logits) continue
        if (!got.ok || !got.logits) {
          failures.push(`${c.name}: not recognised (${got.reason})`)
          continue
        }
        let bad = 0
        e.logits.forEach((want, i) => {
          const d = Math.abs(got.logits[i] - want)
          worst = Math.max(worst, d)
          if (d > 2e-3) bad += 1
        })
        const argmax = (xs) => xs.reduce((best, x, i) => (x > xs[best] ? i : best), 0)
        const sorted = [...e.logits].sort((a, b) => b - a)
        if (bad) failures.push(`${c.name}: ${bad} logits off by > 2e-3`)
        if (sorted[0] - sorted[1] > 1e-3 && argmax(got.logits) !== argmax(e.logits)) failures.push(`${c.name}: top-1 ${argmax(got.logits)}, PyTorch ${argmax(e.logits)}`)
        compared += 1
      }
      await send(page, { type: 'conversation.clear' })
      assert(!failures.length, failures.slice(0, 5).join('; '))
      assert(compared >= 20, `only ${compared} cases compared`)
      return `${compared}/${parity.cases.length} cases, worst |logit diff| ${worst.toExponential(2)}`
    })
  }

  await check('no page errors, CSP violations, off-origin requests, missing assets or js_error events', async () => {
    await events.pull()
    assert(!failedAssets.length, `asset requests failed: ${failedAssets.slice(0, 5).join(' | ')}`)
    const jsErrors = events.all.filter((e) => e.type === 'error' && e.code !== 'bad_command')
    assert(!pageErrors.length, `page errors: ${pageErrors.slice(0, 3).join(' | ')}`)
    assert(!cspViolations.length, `CSP: ${cspViolations.slice(0, 3).join(' | ')}`)
    assert(!offOrigin.length, `off-origin requests: ${offOrigin.slice(0, 3).join(' | ')}`)
    assert(!jsErrors.length, `error events: ${JSON.stringify(jsErrors.slice(0, 3))}`)
  })

  await browser.close()
  server.close()
  const failed = results.filter((r) => !r.ok)
  console.log(`\n${results.length - failed.length}/${results.length} passed${failed.length ? `; failed: ${failed.map((r) => r.name).join(', ')}` : ''}. Screenshots: ${shotsDir}`)
  process.exit(failed.length ? 1 : 0)
}

main().catch((error) => {
  console.error(error)
  process.exit(1)
})
