/**
 * Release clips (manifest `deafference.library.v1`) -> one motion file the engine plays.
 *
 *   ClipRef[] ──fetch──▶ bytes ──json_quat──▶ rotations per bone ─┐
 *                              └─glb──▶ GLTF animation, sampled ──┤
 *                                                                 ▼
 *   idle hold │ ease in │ clip 1 │ ease │ clip 2 │ … │ ease out │ idle hold
 *                                                                 ▼
 *                                        AvatarMotionFile + segments (captions)
 *
 * Coverage rule (review decision E1): a clip plays only when at least 90% of the bones it
 * animates exist on the avatar and it animates at least one signing bone. Otherwise the app
 * shows captions only and says why. Bones a clip does not animate hold the idle pose.
 *
 * TODO(engine): move into the shared engine so web and mobile join clips the same way, with the
 * engine's velocity-matched transitions instead of the short slerp eases used here.
 */
import { PropertyBinding, Quaternion, QuaternionKeyframeTrack, type Interpolant } from 'three'
import { GLTFLoader } from 'three/examples/jsm/loaders/GLTFLoader.js'
import { HAND_STATE_LEGEND, validateMotionFile, type AvatarMotionFile, type MotionTrack } from '@engine/motion/clip/format'
import type { SequenceSegment } from '@engine/motion/library/clips'
import type { ClipRef } from './protocol'

/** The server validator caps clips at 200 KB; this leaves room for json_quat, which is larger. */
export const MAX_CLIP_BYTES = 600 * 1024
export const MIN_COVERAGE = 0.9
export const EASE_FRAMES = 8
export const HOLD_FRAMES = 6

export type Quat = [number, number, number, number]

export interface LoadedClip {
  gloss: string
  fps: number
  frameCount: number
  /** Bone -> frameCount x 4 local quaternions [x, y, z, w]. */
  rotations: Map<string, Float32Array>
}

export class ClipError extends Error {
  constructor(readonly code: string, message: string) {
    super(message)
    this.name = 'ClipError'
  }
}

async function fetchBytes(url: string): Promise<ArrayBuffer> {
  let response: Response
  try {
    response = await fetch(url)
  } catch {
    throw new ClipError('clip_unreachable', 'A clip file could not be read from the device')
  }
  if (!response.ok) throw new ClipError('clip_http', `A clip request failed (${response.status})`)
  const buffer = await response.arrayBuffer()
  if (buffer.byteLength > MAX_CLIP_BYTES) throw new ClipError('clip_too_large', `A clip is ${buffer.byteLength} bytes; the limit is ${MAX_CLIP_BYTES}`)
  if (buffer.byteLength === 0) throw new ClipError('clip_empty', 'A clip file is empty')
  return buffer
}

function normalizeInto(target: Float32Array, offset: number, x: number, y: number, z: number, w: number) {
  const n = Math.hypot(x, y, z, w)
  if (!(n > 1e-8)) {
    target[offset] = 0
    target[offset + 1] = 0
    target[offset + 2] = 0
    target[offset + 3] = 1
    return
  }
  target[offset] = x / n
  target[offset + 1] = y / n
  target[offset + 2] = z / n
  target[offset + 3] = w / n
}

export function fromMotionFile(gloss: string, value: unknown): LoadedClip {
  try {
    validateMotionFile(value)
  } catch (error) {
    throw new ClipError('clip_invalid', error instanceof Error ? error.message : 'Invalid motion file')
  }
  const file = value as AvatarMotionFile
  const rotations = new Map<string, Float32Array>()
  for (const track of file.tracks) {
    if (track.path !== 'rotation') continue
    const values = new Float32Array(file.frameCount * 4)
    for (let k = 0; k < file.frameCount; k += 1) {
      const o = k * 4
      normalizeInto(values, o, track.values[o], track.values[o + 1], track.values[o + 2], track.values[o + 3])
    }
    rotations.set(track.bone, values)
  }
  if (!rotations.size) throw new ClipError('clip_empty', 'The motion file has no rotation tracks')
  return { gloss, fps: file.fps, frameCount: file.frameCount, rotations }
}

/**
 * GLTFLoader names nodes with PropertyBinding.sanitizeNodeName (drops `[].:/`, spaces -> `_`), so a
 * track for "mixamorig:Hand" arrives as "mixamorigHand". Map such names back to the avatar's own.
 */
function boneResolver(boneNames: readonly string[]) {
  const exact = new Set(boneNames)
  const bySanitized = new Map<string, string>()
  for (const name of boneNames) bySanitized.set(PropertyBinding.sanitizeNodeName(name), name)
  return (node: string) => (exact.has(node) ? node : bySanitized.get(node) ?? node)
}

async function fromGlb(ref: ClipRef, buffer: ArrayBuffer, boneNames: readonly string[]): Promise<LoadedClip> {
  const resolve = boneResolver(boneNames)
  let animations
  try {
    animations = (await new GLTFLoader().parseAsync(buffer, '')).animations
  } catch {
    throw new ClipError('clip_invalid', 'The GLB could not be parsed')
  }
  const animation = animations[0]
  if (!animation || !(animation.duration > 0)) throw new ClipError('clip_empty', 'The GLB has no animation')
  const fps = ref.fps > 0 ? ref.fps : 30
  const frameCount = Math.max(2, Math.round(animation.duration * fps) + 1)
  const rotations = new Map<string, Float32Array>()
  for (const track of animation.tracks) {
    if (!(track instanceof QuaternionKeyframeTrack)) continue
    const parsed = PropertyBinding.parseTrackName(track.name)
    if (parsed.propertyName !== 'quaternion' || !parsed.nodeName) continue
    // createInterpolant is assigned at runtime by setInterpolation (and by GLTFLoader for
    // CUBICSPLINE tracks), so it honours the clip's own interpolation; the types omit it.
    const interpolant = (track as unknown as { createInterpolant(): Interpolant }).createInterpolant()
    const values = new Float32Array(frameCount * 4)
    for (let k = 0; k < frameCount; k += 1) {
      const q = interpolant.evaluate(Math.min(k / fps, animation.duration)) as ArrayLike<number>
      normalizeInto(values, k * 4, q[0], q[1], q[2], q[3])
    }
    rotations.set(resolve(parsed.nodeName), values)
  }
  if (!rotations.size) throw new ClipError('clip_empty', 'The GLB animation has no rotation tracks')
  return { gloss: ref.gloss, fps, frameCount, rotations }
}

/** `boneNames`: the avatar's node names, to undo GLTFLoader's name sanitising for GLB clips. */
export async function loadClip(ref: ClipRef, boneNames: readonly string[] = []): Promise<LoadedClip> {
  if (ref.format !== 'json_quat' && ref.format !== 'glb') throw new ClipError('clip_format', `Clip format "${ref.format}" is not supported`)
  const buffer = await fetchBytes(ref.url)
  if (ref.format === 'glb') return fromGlb(ref, buffer, boneNames)
  let json: unknown
  try {
    json = JSON.parse(new TextDecoder().decode(buffer))
  } catch {
    throw new ClipError('clip_invalid', 'The motion file is not valid JSON')
  }
  return fromMotionFile(ref.gloss, json)
}

/** Share of the clip's animated bones that exist on the avatar (0 when it animates none of the signing bones). */
export function boneCoverage(clip: LoadedClip, avatarBones: ReadonlySet<string>, signingBones: readonly string[]): number {
  const bones = [...clip.rotations.keys()]
  if (!bones.length) return 0
  if (!signingBones.some((bone) => clip.rotations.has(bone))) return 0
  return bones.filter((bone) => avatarBones.has(bone)).length / bones.length
}

const qa = new Quaternion()
const qb = new Quaternion()

function slerpQuat(a: Quat, b: Quat, t: number): Quat {
  qa.set(a[0], a[1], a[2], a[3])
  qb.set(b[0], b[1], b[2], b[3])
  qa.slerp(qb, t)
  return [qa.x, qa.y, qa.z, qa.w]
}

const smoothstep = (t: number) => t * t * (3 - 2 * t)

function clipPose(clip: LoadedClip, bones: readonly string[], idle: readonly Quat[], frame: number): Quat[] {
  const k = Math.min(Math.max(frame, 0), clip.frameCount - 1)
  const k0 = Math.floor(k)
  const k1 = Math.min(k0 + 1, clip.frameCount - 1)
  const a = k - k0
  return bones.map((bone, b) => {
    const values = clip.rotations.get(bone)
    if (!values) return idle[b]
    const q0: Quat = [values[k0 * 4], values[k0 * 4 + 1], values[k0 * 4 + 2], values[k0 * 4 + 3]]
    if (a <= 0 || k1 === k0) return q0
    const q1: Quat = [values[k1 * 4], values[k1 * 4 + 1], values[k1 * 4 + 2], values[k1 * 4 + 3]]
    return slerpQuat(q0, q1, a)
  })
}

export interface ClipSequence {
  file: AvatarMotionFile
  segments: SequenceSegment[]
}

/**
 * Joins clips into one motion file at `fps` over `bones` (the avatar's signing skeleton).
 * Segment n starts with the ease into clip n (frame 0 for the first) and ends before the ease
 * into clip n + 1, the same convention the engine uses for library words.
 */
export function sequenceClips(clips: readonly LoadedClip[], options: { bones: readonly string[]; idle: Record<string, readonly number[]>; fps: number }): ClipSequence {
  if (!clips.length) throw new ClipError('clip_none', 'No clips to play')
  const { bones, fps } = options
  const idle: Quat[] = bones.map((bone) => {
    const q = options.idle[bone]
    return q && q.length === 4 ? [q[0], q[1], q[2], q[3]] : [0, 0, 0, 1]
  })
  const poses: Quat[][] = []
  let left = ''
  let right = ''
  const push = (pose: Quat[], state: 'A' | 'T') => {
    poses.push(pose)
    left += state
    right += state
  }
  const ease = (from: Quat[], to: Quat[]) => {
    for (let j = 1; j <= EASE_FRAMES; j += 1) {
      const t = smoothstep(j / (EASE_FRAMES + 1))
      push(from.map((q, b) => slerpQuat(q, to[b], t)), 'A')
    }
  }

  for (let h = 0; h < HOLD_FRAMES; h += 1) push(idle, 'A')
  const segments: SequenceSegment[] = []
  let previous = idle
  clips.forEach((clip, n) => {
    const step = clip.fps / fps
    const count = Math.max(1, Math.round((clip.frameCount - 1) / step) + 1)
    const first = clipPose(clip, bones, idle, 0)
    const segmentStart = n === 0 ? 0 : poses.length
    ease(previous, first)
    const strokeStart = poses.length
    for (let k = 0; k < count; k += 1) push(clipPose(clip, bones, idle, k * step), 'T')
    segments.push({ gloss: clip.gloss, startFrame: segmentStart, frameCount: 0, strokeStart, strokeEnd: poses.length })
    previous = clipPose(clip, bones, idle, clip.frameCount - 1)
  })
  ease(previous, idle)
  for (let h = 0; h < HOLD_FRAMES; h += 1) push(idle, 'A')

  const total = poses.length
  segments.forEach((segment, n) => {
    segment.frameCount = (n + 1 < segments.length ? segments[n + 1].startFrame : total) - segment.startFrame
  })
  const tracks: MotionTrack[] = bones.map((bone, b) => {
    const values = new Array<number>(total * 4)
    for (let k = 0; k < total; k += 1) {
      const q = poses[k][b]
      values[k * 4] = q[0]
      values[k * 4 + 1] = q[1]
      values[k * 4 + 2] = q[2]
      values[k * 4 + 3] = q[3]
    }
    return { bone, path: 'rotation', values }
  })
  const file: AvatarMotionFile = {
    schema: 'deafference.avatar-motion',
    schemaVersion: 1,
    clipId: `release:${clips.map((c) => c.gloss).join('+')}`,
    generator: 'deafference-mobile-player',
    rig: { file: '', sha256: '', profile: '', joints: bones.length },
    source: { video: '', sha256: '' },
    fps,
    frameCount: total,
    durationSec: (total - 1) / fps,
    space: 'local',
    timeline: { sourceFrame: [], sourceTime: [] },
    tracks,
    quality: { handState: { left, right }, legend: HAND_STATE_LEGEND, uncertainIntervals: [] },
    notes: ['Deaf-reviewed release clips joined by short slerp eases in the mobile player.'],
  }
  validateMotionFile(file)
  return { file, segments }
}
