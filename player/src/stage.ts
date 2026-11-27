/**
 * The signing avatar: one WebGL renderer drawing straight into the page's canvas (one view, so
 * no shared-context copy as on the web), the engine's scene, lights and framing, and two ways to
 * get motion onto the avatar:
 *
 *   prototype words ── lookupText ─▶ sequenceMotionFile (engine transitions, conformed) ─┐
 *   release clips  ── loadClip ─▶ coverage check ─▶ sequenceClips ────────────────────────┤
 *                                                                                         ▼
 *                                          MotionClip + PlaybackClock ─▶ pose every frame
 *
 * Without WebGL the clock and segments still run, so captions keep working (captions-only mode).
 */
import { Object3D, PerspectiveCamera, REVISION, Scene, Texture, WebGLRenderer } from 'three'
import { GLTFLoader } from 'three/examples/jsm/loaders/GLTFLoader.js'
import { EVENT_FRAMING, createEventCamera, createEventScene, frameSigner, stageBackground, type StageColors } from '@engine/event/eventScene'
import { MotionClip, type MotionBinding } from '@engine/motion/clip/MotionClip'
import { PlaybackClock } from '@engine/motion/clip/PlaybackClock'
import { segmentAt, sequenceMotionFile, type SequenceOptions, type SequenceSegment } from '@engine/motion/library/clips'
import type { SignLibraryWord } from '@engine/motion/library/format'
import { AvatarLife, calmAt, calmWeights } from '@engine/motion/library/life'
import { loadSignLibrary, type LoadedSignLibrary } from '@engine/motion/library/load'
import { buildLookup, glossLabel, lookupText, type PhraseLookup } from '@engine/motion/library/lookup'
import { transitionConformerFromNodes } from '@engine/motion/library/transitionConformer'
import { configureRenderer, prepareAvatar } from '@engine/three/studioScene'
import type { Emit } from './bridge'
import { boneCoverage, ClipError, loadClip, MIN_COVERAGE, sequenceClips, type LoadedClip } from './clips'
import type { ClipRef, WordInfo } from './protocol'

/** The library's conformed variant (anatomical joint limits applied), as on the web. */
const VARIANT = 'conformed' as const
const MIN_RATE = 0.5
const MAX_RATE = 1.5

export const DEFAULT_STAGE: StageColors = { base: '#F4F2ED', glowA: 'rgba(232, 163, 61, 0.22)', glowB: 'rgba(14, 17, 22, 0.06)' }

export interface StageInfo {
  avatar: boolean
  words: WordInfo[]
  fps: number
  reviewed: boolean
  approved: number
}

export class AvatarStage {
  private renderer: WebGLRenderer | null = null
  private scene: Scene | null = null
  private camera: PerspectiveCamera | null = null
  private avatar: Object3D | null = null
  private readonly nodes = new Map<string, Object3D>()
  private life: AvatarLife | null = null
  private library: LoadedSignLibrary | null = null
  private lookup: PhraseLookup | null = null
  private byGloss = new Map<string, SignLibraryWord>()
  private conform: SequenceOptions['conform'] = undefined
  private clip: MotionClip | null = null
  private binding: MotionBinding | null = null
  private calm: Float32Array | null = null
  private segments: SequenceSegment[] = []
  private requestId: string | null = null
  private readonly clock = new PlaybackClock()
  private lastIndex = -1
  private wasPlaying = false
  private frame = 0
  private reducedMotion = false
  /** Bumped by every play/stop so a slow clip load never starts after a newer request. */
  private generation = 0
  private contextLost = false

  constructor(private readonly canvas: HTMLCanvasElement, private readonly emit: Emit) {
    this.clock.loop = false
  }

  get ready() {
    return this.library !== null
  }

  async init(options: { avatarUrl: string; libraryUrl: string; stage: StageColors; reducedMotion: boolean }): Promise<StageInfo> {
    this.reducedMotion = options.reducedMotion
    const rendering = this.setupRenderer(options.stage)
    const [avatar, library] = await Promise.allSettled([rendering ? this.loadAvatar(options.avatarUrl) : Promise.resolve(false), this.loadLibrary(options.libraryUrl)])
    if (library.status === 'rejected') throw library.reason
    const avatarOk = avatar.status === 'fulfilled' && avatar.value === true
    if (avatar.status === 'rejected') {
      this.emit({ type: 'error', code: 'avatar_failed', message: avatar.reason instanceof Error ? avatar.reason.message : 'The avatar did not load' })
      this.emit({ type: 'stage', state: 'unavailable' })
    }
    this.startLoop()
    const lib = this.library!
    return {
      avatar: avatarOk,
      words: lib.index.words.map((w) => ({ gloss: w.gloss, label: glossLabel(w.gloss) })).sort((a, b) => a.label.localeCompare(b.label)),
      fps: lib.index.fps,
      reviewed: lib.index.counts.approved === lib.index.counts.words,
      approved: lib.index.counts.approved,
    }
  }

  private setupRenderer(stage: StageColors): boolean {
    try {
      const renderer = new WebGLRenderer({ canvas: this.canvas, antialias: true, alpha: false, powerPreference: 'high-performance' })
      configureRenderer(renderer)
      renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2))
      this.renderer = renderer
    } catch {
      this.renderer = null
      this.emit({ type: 'stage', state: 'unavailable' })
      return false
    }
    this.scene = createEventScene(stage)
    this.camera = createEventCamera()
    this.canvas.addEventListener('webglcontextlost', (event) => {
      event.preventDefault()
      this.contextLost = true
      this.emit({ type: 'stage', state: 'lost' })
    })
    this.canvas.addEventListener('webglcontextrestored', () => {
      this.contextLost = false
      this.emit({ type: 'stage', state: 'ok' })
    })
    window.addEventListener('resize', () => this.resize())
    this.resize()
    return true
  }

  setStage(stage: StageColors) {
    if (!this.scene) return
    const old = this.scene.background
    this.scene.background = stageBackground(stage)
    if (old instanceof Texture) old.dispose()
  }

  setReducedMotion(value: boolean) {
    this.reducedMotion = value
    if (this.life) this.life.enabled = !value
  }

  private async loadAvatar(url: string): Promise<boolean> {
    const gltf = await new GLTFLoader().loadAsync(url)
    const avatar = gltf.scene
    prepareAvatar(avatar)
    avatar.traverse((node) => {
      if (node.name && !this.nodes.has(node.name)) this.nodes.set(node.name, node)
    })
    this.scene!.add(avatar)
    this.avatar = avatar
    this.life = new AvatarLife(avatar)
    this.life.enabled = !this.reducedMotion
    this.reframe()
    return true
  }

  private async loadLibrary(url: string) {
    const library = await loadSignLibrary(url, undefined, 'asl')
    this.conform = transitionConformerFromNodes(library.rig, library.index.bones)
    this.lookup = buildLookup(library.index.words.map((w) => w.gloss))
    this.byGloss = new Map(library.index.words.map((w) => [w.gloss, w]))
    this.library = library
  }

  private resize() {
    const width = Math.max(1, this.canvas.clientWidth)
    const height = Math.max(1, this.canvas.clientHeight)
    this.renderer?.setSize(width, height, false)
    if (this.camera) {
      this.camera.aspect = width / height
      this.camera.updateProjectionMatrix()
    }
    this.reframe()
  }

  /** Waist-up framing; a narrow (portrait) stage steps back so both hands stay in the picture. */
  private reframe() {
    if (!this.avatar || !this.camera) return
    const aspect = this.camera.aspect || 1
    const distance = aspect < 0.9 ? EVENT_FRAMING.distance * (0.9 / aspect) : EVENT_FRAMING.distance
    frameSigner(this.avatar, this.camera, { focus: EVENT_FRAMING.focus, distance })
  }

  private startLoop() {
    cancelAnimationFrame(this.frame)
    const loop = () => {
      this.frame = requestAnimationFrame(loop)
      if (document.hidden) return
      this.tick()
      if (this.renderer && this.scene && this.camera && !this.contextLost) this.renderer.render(this.scene, this.camera)
    }
    this.frame = requestAnimationFrame(loop)
  }

  private applyIdle() {
    const pose = this.library?.index.idlePose
    if (!pose) return
    for (const [bone, q] of Object.entries(pose)) this.nodes.get(bone)?.quaternion.set(q[0], q[1], q[2], q[3])
  }

  private tick() {
    const now = performance.now() / 1000
    const clip = this.clip
    if (!clip) {
      if (this.avatar && this.library) {
        this.applyIdle()
        this.life?.apply(now, 1)
      }
      return
    }
    const t = this.clock.time()
    if (this.binding) {
      clip.applyTo(this.binding, t)
      this.life?.apply(now, this.calm ? calmAt(this.calm, t, clip.file.fps) : 1)
    }
    const playing = this.clock.playing
    if (playing) {
      const index = segmentAt(this.segments, t * clip.file.fps)
      if (index !== this.lastIndex) {
        this.lastIndex = index
        const gloss = this.segments[index]?.gloss ?? null
        this.emit({ type: 'playback', requestId: this.requestId, state: 'playing', index, total: this.segments.length, gloss, label: gloss ? glossLabel(gloss) : null })
      }
    } else if (this.wasPlaying) {
      this.lastIndex = -1
      this.emit({ type: 'playback', requestId: this.requestId, state: 'idle', index: -1, total: this.segments.length, gloss: null, label: null })
    }
    this.wasPlaying = playing
  }

  private setClip(clip: MotionClip | null, segments: SequenceSegment[], requestId: string | null) {
    this.binding?.reset()
    this.binding = null
    this.clip = clip
    this.segments = segments
    this.requestId = requestId
    this.lastIndex = -1
    this.calm = clip ? calmWeights(clip.file) : null
    if (clip && this.avatar) {
      try {
        this.binding = clip.bind(this.avatar)
      } catch (error) {
        this.emit({ type: 'error', code: 'bind_failed', message: error instanceof Error ? error.message : 'The motion does not fit the avatar' })
      }
    }
    if (!clip) {
      this.clock.pause()
      this.applyIdle()
      return
    }
    this.clock.load(clip.duration)
    this.clock.play()
  }

  playText(text: string, requestId: string) {
    const lookup = this.lookup
    if (!lookup) throw new Error('The sign library is not loaded yet')
    const tokens = lookupText(text.slice(0, 500), lookup)
    this.emit({ type: 'tokens', requestId, tokens: tokens.map((t) => ({ text: t.text, gloss: t.gloss, label: t.gloss ? glossLabel(t.gloss) : null })) })
    const words = tokens.flatMap((t) => (t.gloss ? [this.byGloss.get(t.gloss)!] : []))
    this.playWords(words, requestId)
  }

  playGlosses(glosses: string[], requestId: string) {
    const words = glosses.flatMap((g) => {
      const word = this.byGloss.get(g)
      return word ? [word] : []
    })
    this.emit({ type: 'tokens', requestId, tokens: glosses.map((g) => ({ text: glossLabel(g), gloss: this.byGloss.has(g) ? g : null, label: this.byGloss.has(g) ? glossLabel(g) : null })) })
    this.playWords(words, requestId)
  }

  private playWords(words: SignLibraryWord[], requestId: string) {
    this.generation += 1
    const library = this.library
    if (!library || !words.length) {
      this.setClip(null, [], requestId)
      this.emit({ type: 'playback', requestId, state: 'idle', index: -1, total: 0, gloss: null, label: null })
      return
    }
    const sequence = sequenceMotionFile(library.index, library.data, VARIANT, words, { conform: this.conform })
    this.setClip(new MotionClip(sequence.file), sequence.segments, requestId)
  }

  async playClips(refs: ClipRef[], requestId: string) {
    const library = this.library
    if (!library) throw new Error('The sign library is not loaded yet')
    const generation = ++this.generation
    if (!refs.length) {
      this.emit({ type: 'unplayable', requestId, code: 'no_clips', reason: 'This phrase has no clips.', coverage: null })
      return
    }
    let clips: LoadedClip[]
    try {
      const boneNames = [...this.nodes.keys()]
      clips = await Promise.all(refs.map((ref) => loadClip(ref, boneNames)))
    } catch (error) {
      if (generation !== this.generation) return
      const known = error instanceof ClipError
      this.emit({ type: 'unplayable', requestId, code: known ? error.code : 'clip_failed', reason: known ? error.message : 'A clip could not be loaded.', coverage: null })
      return
    }
    if (generation !== this.generation) return
    const avatarBones = new Set(this.nodes.keys())
    for (const clip of clips) {
      const coverage = this.avatar ? boneCoverage(clip, avatarBones, library.index.bones) : 1
      if (coverage < MIN_COVERAGE) {
        const percent = Math.round(coverage * 100)
        this.emit({ type: 'unplayable', requestId, code: 'coverage', reason: `The sign "${clip.gloss}" was made for a different avatar (${percent}% of its bones match).`, coverage })
        return
      }
    }
    const sequence = sequenceClips(clips, { bones: library.index.bones, idle: library.index.idlePose, fps: library.index.fps })
    this.emit({ type: 'tokens', requestId, tokens: clips.map((c) => ({ text: c.gloss, gloss: c.gloss, label: c.gloss })) })
    this.setClip(new MotionClip(sequence.file), sequence.segments, requestId)
  }

  replay() {
    if (!this.clip) return
    this.lastIndex = -1
    this.clock.seek(0)
    this.clock.play()
  }

  stop() {
    this.generation += 1
    const wasPlaying = this.clock.playing
    this.setClip(null, [], this.requestId)
    if (wasPlaying) this.emit({ type: 'playback', requestId: this.requestId, state: 'idle', index: -1, total: 0, gloss: null, label: null })
    this.wasPlaying = false
  }

  setRate(rate: number) {
    if (!Number.isFinite(rate)) return
    this.clock.setRate(Math.min(MAX_RATE, Math.max(MIN_RATE, rate)))
  }

  /** Test hook (debug pages only): one library word as a release-style json_quat motion file. */
  debugMotionFile(gloss: string) {
    const library = this.library
    const word = this.byGloss.get(gloss)
    if (!library || !word) return null
    return sequenceMotionFile(library.index, library.data, VARIANT, [word], { conform: this.conform }).file
  }

  static get threeRevision() {
    return REVISION
  }
}
