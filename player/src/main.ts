/**
 * Player page entry: wires protocol v1 to the avatar stage and the camera reader.
 *
 * Startup:  page loads ─▶ emits `loaded` ─▶ app sends `init` ─▶ stage loads ─▶ emits `ready`
 * Liveness: `heartbeat` every 2 s; the app recreates the WebView when they stop (decision E4).
 * Assets are resolved relative to this page, so the page runs from any origin path
 * (the app's loopback server serves it at /<token>/player/index.html).
 */
import { REVISION } from 'three'
import { CameraReader } from './camera'
import { emit, listen } from './bridge'
import { PROTOCOL_VERSION, type Command, type PlayerEvent } from './protocol'
import { AvatarStage, DEFAULT_STAGE } from './stage'

declare const __ENGINE_VERSION__: string

const HEARTBEAT_MS = 2000
const here = (path: string) => new URL(path, window.location.href).toString()

const URLS = {
  avatar: here('asl/models/deafference-avatar-web.glb'),
  library: here('asl/sign-library/sign-library.json'),
  recognizer: here('asl/recognizer/recognizer.json'),
  holisticBase: here('asl/mediapipe/0.5.1675471629/'),
}

function element<T extends HTMLElement>(id: string): T {
  const el = document.getElementById(id)
  if (!el) throw new Error(`Player page is missing #${id}`)
  return el as T
}

const stageCanvas = element<HTMLCanvasElement>('stage')
const cameraBox = element<HTMLElement>('camera')
const stage = new AvatarStage(stageCanvas, emit)
const camera = new CameraReader(element<HTMLVideoElement>('video'), element<HTMLCanvasElement>('overlay'), { holisticBase: URLS.holisticBase, recognizerUrl: URLS.recognizer }, emit)

type ReadyEvent = Extract<PlayerEvent, { type: 'ready' }>

/** Loads once; every `init` (first or repeated, e.g. after the app re-attaches) gets `ready`. */
let initialised: Promise<ReadyEvent> | null = null

async function recognizerInstalled() {
  try {
    const response = await fetch(URLS.recognizer, { method: 'GET' })
    return response.ok
  } catch {
    return false
  }
}

function showView(view: 'avatar' | 'camera') {
  stageCanvas.hidden = view !== 'avatar'
  cameraBox.hidden = view !== 'camera'
  if (view === 'avatar') window.dispatchEvent(new Event('resize'))
  else camera.fitToVideo()
}

window.addEventListener('resize', () => camera.fitToVideo())

async function handle(command: Command) {
  switch (command.type) {
    case 'init': {
      const first = !initialised
      initialised ??= (async (): Promise<ReadyEvent> => {
        const info = await stage.init({ avatarUrl: URLS.avatar, libraryUrl: URLS.library, stage: command.stage ?? DEFAULT_STAGE, reducedMotion: command.reducedMotion ?? false })
        return {
          type: 'ready',
          protocol: PROTOCOL_VERSION,
          engine: { version: __ENGINE_VERSION__, three: REVISION },
          avatar: info.avatar,
          library: { language: 'asl', fps: info.fps, reviewed: info.reviewed, approved: info.approved, words: info.words },
          recognizer: { installed: await recognizerInstalled() },
        }
      })()
      try {
        const ready = await initialised
        if (!first) {
          if (command.stage) stage.setStage(command.stage)
          if (command.reducedMotion !== undefined) stage.setReducedMotion(command.reducedMotion)
        }
        emit(ready)
      } catch (error) {
        initialised = null
        emit({ type: 'error', code: 'init_failed', message: error instanceof Error ? error.message : 'The player could not start' })
      }
      return
    }
    case 'setStage':
      stage.setStage(command.stage)
      return
    case 'setReducedMotion':
      stage.setReducedMotion(command.value)
      return
    case 'playText':
      stage.playText(command.text, command.requestId)
      return
    case 'playGlosses':
      stage.playGlosses(command.glosses, command.requestId)
      return
    case 'playClips':
      return stage.playClips(command.clips, command.requestId)
    case 'replay':
      stage.replay()
      return
    case 'stop':
      stage.stop()
      return
    case 'setRate':
      stage.setRate(command.rate)
      return
    case 'showView':
      showView(command.view)
      return
    case 'camera.start':
      return camera.start()
    case 'camera.stop':
      return camera.stop()
    case 'camera.pause':
      camera.pause()
      return
    case 'camera.resume':
      camera.resume()
      return
    case 'camera.setHandedness':
      camera.setHandedness(command.mode)
      return
    case 'conversation.choose':
      camera.choose(command.resultId, command.index)
      return
    case 'conversation.reject':
      camera.reject(command.resultId)
      return
    case 'conversation.dismiss':
      camera.dismiss(command.resultId)
      return
    case 'conversation.deleteWord':
      camera.deleteWord(command.wordId)
      return
    case 'conversation.deleteLastWord':
      camera.deleteLastWord()
      return
    case 'conversation.clear':
      camera.clear()
      return
  }
}

listen(PROTOCOL_VERSION, handle)

window.addEventListener('error', (event) => {
  emit({ type: 'error', code: 'js_error', message: event.message || 'Script error' })
})
window.addEventListener('unhandledrejection', (event) => {
  const reason = event.reason instanceof Error ? event.reason.message : 'Unhandled promise rejection'
  emit({ type: 'error', code: 'js_error', message: reason })
})

// Hidden pages (app in the background) stop the camera; the app also sends camera.stop.
document.addEventListener('visibilitychange', () => {
  if (document.hidden) void camera.stop()
})

window.setInterval(() => emit({ type: 'heartbeat', t: Date.now() }), HEARTBEAT_MS)

// Test hooks only on debug pages (?debug=1); the app never loads the page with it.
if (new URLSearchParams(window.location.search).has('debug')) {
  ;(window as unknown as { __dfxDebug: unknown }).__dfxDebug = {
    motionFile: (gloss: string) => stage.debugMotionFile(gloss),
    recognizeRaw: (values: number[], frames: number, aspect: number, perTake: boolean) => camera.recognizeRaw(values, frames, aspect, perTake),
  }
}

showView('avatar')
emit({ type: 'loaded', protocol: PROTOCOL_VERSION })
