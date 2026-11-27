/**
 * Sign to camera, on the device: camera -> MediaPipe Holistic (WASM, bundled, nothing uploaded)
 * -> hands-free take segmentation -> 30 fps resampling -> the landmark recognizer at its
 * calibrated speeds -> sure / choose / retry -> the visitor's sentence.
 * Plain-TypeScript port of the web's use-camera-recognizer.ts hook (same engine modules).
 *
 * Added for phones (review decision E4): a speed guard. Under MIN_FPS for SLOW_FOR_MS the reader
 * pauses and reports `too_slow`, instead of quietly producing bad takes.
 */
import { combineTips, CoachTracker, framingTip, isDark, meanLuma, type CoachTip, type PoseLandmark } from '@engine/event/coach'
import {
  addRecognition,
  chooseCandidate,
  clearSentence,
  dismissResult,
  emptyConversation,
  rejectAnswer,
  removeLastWord,
  removeWord,
  type ConversationState,
} from '@engine/event/conversation'
import { answerPolicy, bestSigns, verdictOf, type AnswerPolicy } from '@engine/motion/recognizer/calibration'
import { frameValues, resampleFrames, type CapturedFrame } from '@engine/motion/recognizer/capture'
import { SessionHandedness, type HandednessMode } from '@engine/motion/recognizer/handedness'
import { loadSignRecognizer, RecognizerNotInstalledError } from '@engine/motion/recognizer/load'
import type { Recognition, SignRecognizer } from '@engine/motion/recognizer/recognize'
import { SignSegmenter, type Segment } from '@engine/motion/recognizer/segmenter'
import { glossLabel } from '@engine/motion/library/lookup'
import type { Emit } from './bridge'
import type { CameraState, ModelStatus, RecognizerMetrics, ResultDto } from './protocol'

const FPS = 30
const LUMA_EVERY_MS = 1000
const TRACKING_EVERY_MS = 250
export const MIN_FPS = 8
export const SLOW_FOR_MS = 5000

const HAND_BONES: [number, number][] = [[0, 1], [1, 2], [2, 3], [3, 4], [0, 5], [5, 6], [6, 7], [7, 8], [5, 9], [9, 10], [10, 11], [11, 12], [9, 13], [13, 14], [14, 15], [15, 16], [13, 17], [0, 17], [17, 18], [18, 19], [19, 20]]

const CAMERA_ERROR_CODES: Record<string, string> = {
  NotAllowedError: 'camera_denied',
  SecurityError: 'camera_denied',
  NotFoundError: 'camera_missing',
  OverconstrainedError: 'camera_missing',
  NotReadableError: 'camera_busy',
  AbortError: 'camera_busy',
}

interface HolisticResults {
  poseLandmarks?: PoseLandmark[]
  leftHandLandmarks?: PoseLandmark[]
  rightHandLandmarks?: PoseLandmark[]
}

interface HolisticLike {
  setOptions(options: Record<string, unknown>): void
  onResults(callback: (results: HolisticResults) => void): void
  initialize(): Promise<void>
  send(input: { image: HTMLVideoElement }): Promise<void>
  close(): Promise<void>
}

type HolisticCtor = new (config: { locateFile: (file: string) => string }) => HolisticLike

type VideoWithFrames = HTMLVideoElement & {
  requestVideoFrameCallback?: (callback: () => void) => number
  cancelVideoFrameCallback?: (handle: number) => void
}

let holisticScript: Promise<HolisticCtor> | null = null

function loadHolisticScript(base: string): Promise<HolisticCtor> {
  const existing = (window as unknown as { Holistic?: HolisticCtor }).Holistic
  if (existing) return Promise.resolve(existing)
  holisticScript ??= new Promise<HolisticCtor>((resolve, reject) => {
    const script = document.createElement('script')
    script.src = `${base}holistic.js`
    script.async = true
    script.onload = () => {
      const ctor = (window as unknown as { Holistic?: HolisticCtor }).Holistic
      if (ctor) resolve(ctor)
      else reject(new Error('Hand tracking did not load'))
    }
    script.onerror = () => reject(new Error('Hand tracking files are missing'))
    document.head.appendChild(script)
  }).catch((error: unknown) => {
    holisticScript = null
    throw error
  })
  return holisticScript
}

export interface CameraUrls {
  holisticBase: string
  recognizerUrl: string
}

export class CameraReader {
  private state: CameraState = 'off'
  private modelStatus: ModelStatus = 'idle'
  private recognizer: SignRecognizer | null = null
  private policy: AnswerPolicy = answerPolicy(undefined)
  private holistic: HolisticLike | null = null
  private stream: MediaStream | null = null
  private running = false
  private processing = false
  private frameHandle = 0
  private sendTime = 0
  private lastT = 0
  private interval = 0
  private lumaAt = 0
  private dark = false
  private lumaCanvas: HTMLCanvasElement | null = null
  private trackingAt = 0
  private slowSince: number | null = null
  private mode: HandednessMode = 'auto'
  private conversation: ConversationState = emptyConversation()
  private readonly segmenter = new SignSegmenter()
  private readonly handedness = new SessionHandedness()
  private readonly tracker = new CoachTracker()

  constructor(
    private readonly video: HTMLVideoElement,
    private readonly overlay: HTMLCanvasElement,
    private readonly urls: CameraUrls,
    private readonly emit: Emit,
  ) {}

  private setState(next: CameraState, errorCode: string | null = null) {
    if (this.state === next && errorCode === null) return
    this.state = next
    this.emit({ type: 'camera', state: next, errorCode })
  }

  private setModel(status: ModelStatus) {
    this.modelStatus = status
    this.emit({ type: 'model', status, metrics: this.metrics() })
  }

  private metrics(): RecognizerMetrics | null {
    const manifest = this.recognizer?.manifest
    if (!manifest) return null
    return {
      labels: manifest.labels.length,
      testTop1: manifest.metrics.testTop1 ?? null,
      testTop5: manifest.metrics.testTop5 ?? null,
      testTakes: manifest.metrics.testN ?? null,
      sureAt: Number.isFinite(this.policy.sureAt) ? this.policy.sureAt : null,
      reliableSigns: bestSigns(manifest.metrics.perSign).slice(0, 12).map((s) => s.gloss),
    }
  }

  private async loadModel(): Promise<SignRecognizer | null> {
    if (this.recognizer) return this.recognizer
    this.setModel('loading')
    try {
      this.recognizer = await loadSignRecognizer(this.urls.recognizerUrl)
      this.policy = answerPolicy(this.recognizer.manifest.calibration)
      this.setModel('ready')
      return this.recognizer
    } catch (error) {
      this.setModel(error instanceof RecognizerNotInstalledError ? 'missing' : 'error')
      return null
    }
  }

  private async initHolistic() {
    if (this.holistic) return
    const Holistic = await loadHolisticScript(this.urls.holisticBase)
    const holistic = new Holistic({ locateFile: (file: string) => `${this.urls.holisticBase}${file}` })
    holistic.setOptions({
      modelComplexity: 1,
      smoothLandmarks: true,
      enableSegmentation: false,
      smoothSegmentation: false,
      refineFaceLandmarks: false,
      minDetectionConfidence: 0.5,
      minTrackingConfidence: 0.5,
    })
    holistic.onResults((results) => this.onResults(results))
    await holistic.initialize()
    this.holistic = holistic
  }

  private async openCamera() {
    this.stream = await navigator.mediaDevices.getUserMedia({
      audio: false,
      video: { facingMode: 'user', width: { ideal: 1280 }, height: { ideal: 720 }, frameRate: { ideal: 30, max: 30 } },
    })
    this.video.srcObject = this.stream
    this.video.onresize = () => this.fitToVideo()
    this.video.muted = true
    this.video.playsInline = true
    await this.video.play()
    this.fitToVideo()
  }

  /**
   * Sizes the preview box to the video's own aspect ratio, as large as the area allows, so the
   * landmark overlay lines up with the picture in portrait and landscape alike (no crop).
   */
  fitToVideo() {
    const { videoWidth, videoHeight } = this.video
    const box = this.video.parentElement
    const area = box?.parentElement
    if (!videoWidth || !videoHeight || !box || !area) return
    const ratio = videoWidth / videoHeight
    const width = Math.min(area.clientWidth, area.clientHeight * ratio)
    box.style.width = `${Math.floor(width)}px`
    box.style.height = `${Math.floor(width / ratio)}px`
  }

  async start() {
    if (this.state !== 'off' && this.state !== 'error') return
    if (!navigator.mediaDevices?.getUserMedia) {
      this.setState('error', 'camera_unsupported')
      return
    }
    this.setState('starting')
    try {
      const [model] = await Promise.all([this.loadModel(), this.initHolistic(), this.openCamera()])
      if (!model) {
        this.stopCamera()
        this.setState('error', this.modelStatus === 'missing' ? 'model_missing' : 'model_failed')
        return
      }
      this.segmenter.reset()
      this.tracker.reset()
      this.slowSince = null
      this.running = true
      this.setState('ready')
      this.schedule()
    } catch (error) {
      this.stopCamera()
      const name = error instanceof Error ? error.name : ''
      const message = error instanceof Error ? error.message : ''
      const code = CAMERA_ERROR_CODES[name] ?? (/hand tracking/i.test(message) ? 'tracking_failed' : 'camera_failed')
      this.setState('error', code)
    }
  }

  private schedule() {
    if (!this.running) return
    const v = this.video as VideoWithFrames
    if (typeof v.requestVideoFrameCallback === 'function') this.frameHandle = v.requestVideoFrameCallback(() => void this.step())
    else this.frameHandle = requestAnimationFrame(() => void this.step())
  }

  private async step() {
    if (!this.running || !this.holistic) return
    if (!this.processing && this.video.readyState >= 2) {
      this.processing = true
      this.sendTime = performance.now()
      try {
        await this.holistic.send({ image: this.video })
      } catch {
        this.emit({ type: 'error', code: 'tracking_failed', message: 'Hand tracking stopped on a frame' })
      }
      this.processing = false
    }
    this.schedule()
  }

  private onResults(res: HolisticResults) {
    const t = this.sendTime
    if (this.lastT) {
      const dt = Math.max(1, t - this.lastT)
      this.interval = this.interval ? this.interval * 0.85 + dt * 0.15 : dt
    }
    this.lastT = t
    const fps = this.interval ? 1000 / this.interval : 0
    const handsVisible = Boolean(res.leftHandLandmarks?.length || res.rightHandLandmarks?.length)
    this.draw(res)
    this.sampleLuma(t)
    let coach: CoachTip | null = this.tracker.current
    if (this.state === 'ready') coach = this.tracker.push(combineTips(this.dark, framingTip(res.poseLandmarks)), t)
    if (t - this.trackingAt >= TRACKING_EVERY_MS) {
      this.trackingAt = t
      this.emit({ type: 'tracking', fps: Math.round(fps * 10) / 10, handsVisible, coach })
    }
    if (this.guardSpeed(fps, t)) return
    if (!this.running || this.state === 'paused') return
    const frame: CapturedFrame = { t, values: frameValues(res.poseLandmarks, res.leftHandLandmarks, res.rightHandLandmarks) }
    const segment = this.segmenter.push(frame)
    if (this.state !== 'reading') this.setState(this.segmenter.state === 'signing' ? 'signing' : 'ready')
    if (segment) this.read(segment)
  }

  /** True when the reader just paused for being too slow. */
  private guardSpeed(fps: number, t: number): boolean {
    if (!this.running || this.state === 'paused' || !this.interval) return false
    if (fps >= MIN_FPS) {
      this.slowSince = null
      return false
    }
    this.slowSince ??= t
    if (t - this.slowSince < SLOW_FOR_MS) return false
    this.slowSince = null
    this.segmenter.reset()
    this.setState('paused', 'too_slow')
    return true
  }

  private recognizeTake(values: ArrayLike<number>, frames: number, aspect: number): Recognition {
    const model = this.recognizer!
    const speeds = this.policy.speeds
    let rec = model.recognize(values, frames, aspect, this.mode === 'auto' ? null : this.mode, 5, speeds)
    if (this.mode === 'auto' && rec.ok) {
      const force = this.handedness.forceFor('auto', rec.take)
      if (force) rec = model.recognize(values, frames, aspect, force, 5, speeds)
      this.handedness.record(rec.take.decisive, rec.take.dominantOwn)
    }
    return rec
  }

  private read(segment: Segment) {
    if (!this.recognizer) return
    this.setState('reading')
    const aspect = this.video.videoHeight / this.video.videoWidth
    const frames = segment.frames
    const captureFps = frames.length > 1 ? ((frames.length - 1) * 1000) / (frames[frames.length - 1].t - frames[0].t) : 0
    // Let the "reading" state reach the app before the model work (a few hundred ms).
    window.setTimeout(() => {
      const take = resampleFrames(frames, FPS)
      const recognition = this.recognizeTake(take.values, take.frames, aspect)
      const verdict = recognition.ok ? verdictOf(recognition.candidates[0].p, this.policy) : 'miss'
      this.update(addRecognition(this.conversation, recognition, verdict, { at: Date.now(), truncated: segment.truncated, captureFps }))
      if (this.state === 'reading') this.setState(this.running ? 'ready' : 'off')
    }, 30)
  }

  private draw(res: HolisticResults) {
    const overlay = this.overlay
    const ctx = overlay.getContext('2d')
    if (!ctx) return
    const dpr = Math.min(window.devicePixelRatio || 1, 2)
    const w = Math.round(overlay.clientWidth * dpr)
    const h = Math.round(overlay.clientHeight * dpr)
    if (overlay.width !== w || overlay.height !== h) {
      overlay.width = w
      overlay.height = h
    }
    ctx.clearRect(0, 0, w, h)
    const pose = res.poseLandmarks
    if (pose?.length) {
      ctx.strokeStyle = 'rgba(244, 242, 237, 0.8)'
      ctx.lineWidth = 3 * dpr
      ctx.lineCap = 'round'
      for (const [a, b] of [[11, 12], [11, 13], [13, 15], [12, 14], [14, 16]]) {
        ctx.beginPath()
        ctx.moveTo(pose[a].x * w, pose[a].y * h)
        ctx.lineTo(pose[b].x * w, pose[b].y * h)
        ctx.stroke()
      }
    }
    for (const hand of [res.leftHandLandmarks, res.rightHandLandmarks]) {
      if (!hand?.length) continue
      ctx.strokeStyle = 'rgba(232, 163, 61, 0.85)'
      ctx.lineWidth = 2.5 * dpr
      for (const [a, b] of HAND_BONES) {
        ctx.beginPath()
        ctx.moveTo(hand[a].x * w, hand[a].y * h)
        ctx.lineTo(hand[b].x * w, hand[b].y * h)
        ctx.stroke()
      }
      ctx.fillStyle = '#E8A33D'
      for (const point of hand) {
        ctx.beginPath()
        ctx.arc(point.x * w, point.y * h, 3.2 * dpr, 0, Math.PI * 2)
        ctx.fill()
      }
    }
  }

  private sampleLuma(t: number) {
    if (t - this.lumaAt < LUMA_EVERY_MS || !this.video.videoWidth) return
    this.lumaAt = t
    this.lumaCanvas ??= document.createElement('canvas')
    this.lumaCanvas.width = 32
    this.lumaCanvas.height = 18
    const ctx = this.lumaCanvas.getContext('2d', { willReadFrequently: true })
    if (!ctx) return
    try {
      ctx.drawImage(this.video, 0, 0, 32, 18)
      this.dark = isDark(meanLuma(ctx.getImageData(0, 0, 32, 18).data), this.dark)
    } catch {
      // A frame that is not decoded yet: keep the last decision.
    }
  }

  private stopCamera() {
    this.running = false
    const v = this.video as VideoWithFrames
    if (typeof v.cancelVideoFrameCallback === 'function') v.cancelVideoFrameCallback(this.frameHandle)
    else cancelAnimationFrame(this.frameHandle)
    v.srcObject = null
    this.stream?.getTracks().forEach((track) => track.stop())
    this.stream = null
    this.overlay.getContext('2d')?.clearRect(0, 0, this.overlay.width, this.overlay.height)
    this.tracker.reset()
    this.dark = false
    this.lastT = 0
    this.interval = 0
    this.slowSince = null
  }

  async stop() {
    this.stopCamera()
    this.setState('off')
    const holistic = this.holistic
    this.holistic = null
    if (holistic) {
      try {
        await holistic.close()
      } catch {
        // Releasing the WASM graph is best effort.
      }
    }
  }

  pause() {
    if (this.state === 'ready' || this.state === 'signing') {
      this.segmenter.reset()
      this.setState('paused')
    }
  }

  resume() {
    if (this.state === 'paused') {
      this.segmenter.reset()
      this.tracker.reset()
      this.slowSince = null
      this.setState('ready')
    }
  }

  setHandedness(mode: HandednessMode) {
    this.mode = mode
    this.handedness.reset()
  }

  private update(next: ConversationState) {
    this.conversation = next
    this.emit({ type: 'conversation', results: next.results.map(toResultDto), sentence: next.sentence.map((w) => ({ id: w.id, gloss: w.gloss, label: glossLabel(w.gloss), resultId: w.resultId })) })
  }

  choose(resultId: number, index: number) {
    this.update(chooseCandidate(this.conversation, resultId, index))
  }

  reject(resultId: number) {
    this.update(rejectAnswer(this.conversation, resultId))
  }

  dismiss(resultId: number) {
    this.update(dismissResult(this.conversation, resultId))
  }

  deleteWord(wordId: number) {
    this.update(removeWord(this.conversation, wordId))
  }

  deleteLastWord() {
    this.update(removeLastWord(this.conversation))
  }

  clear() {
    this.update(clearSentence(this.conversation))
  }

  /**
   * Test hook (debug pages only): run a prepared 30 fps take. `perTake` = the pipeline's single
   * per-take reading (parity with PyTorch); otherwise the live path with session handedness.
   */
  async recognizeRaw(values: ArrayLike<number>, frames: number, aspect: number, perTake = false) {
    const model = await this.loadModel()
    if (!model) throw new Error('Recognizer not available')
    const recognition = perTake ? model.recognize(values, frames, aspect, null, 5, this.policy.speeds) : this.recognizeTake(values, frames, aspect)
    const verdict = recognition.ok ? verdictOf(recognition.candidates[0].p, this.policy) : 'miss'
    this.update(addRecognition(this.conversation, recognition, verdict, { at: Date.now(), truncated: false, captureFps: FPS }))
    return recognition
  }
}

function toResultDto(r: ConversationState['results'][number]): ResultDto {
  const rec = r.recognition
  return {
    id: r.id,
    verdict: r.verdict,
    status: r.status,
    chosen: r.chosen,
    rejected: r.rejected,
    truncated: r.truncated,
    reason: rec.ok ? null : rec.reason ?? 'unreadable',
    candidates: rec.ok ? rec.candidates.slice(0, 5).map((c) => ({ gloss: c.gloss, label: glossLabel(c.gloss), p: Math.round(c.p * 1000) / 1000 })) : [],
  }
}
