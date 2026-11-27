/**
 * Player protocol v1: the only contract between the Flutter app and this page.
 *
 *   Flutter ──runJavaScript("window.dfx.receive(<json>)")──▶ page   (Command)
 *   page ──DfxBridge.postMessage(<json>)──▶ Flutter               (PlayerEvent)
 *
 * Mirrored in Dart by lib/player/player_protocol.dart. Change both together and
 * bump PROTOCOL_VERSION on any breaking change. Events never carry user content
 * except the tokens/sentence the app itself asked for.
 */
import type { CoachTip } from '@engine/event/coach'
import type { HandednessMode } from '@engine/motion/recognizer/handedness'

export const PROTOCOL_VERSION = 1

export interface StageColors {
  base: string
  glowA: string
  glowB: string
}

export interface ClipRef {
  /** Absolute URL served by the app's loopback server (or a data: URL in tests). */
  url: string
  format: string
  rig: string
  gloss: string
  fps: number
}

export type Command =
  | { type: 'init'; stage?: StageColors; reducedMotion?: boolean }
  | { type: 'setStage'; stage: StageColors }
  | { type: 'setReducedMotion'; value: boolean }
  | { type: 'playText'; requestId: string; text: string }
  | { type: 'playGlosses'; requestId: string; glosses: string[] }
  | { type: 'playClips'; requestId: string; clips: ClipRef[] }
  | { type: 'replay' }
  | { type: 'stop' }
  | { type: 'setRate'; rate: number }
  | { type: 'showView'; view: 'avatar' | 'camera' }
  | { type: 'camera.start' }
  | { type: 'camera.stop' }
  | { type: 'camera.pause' }
  | { type: 'camera.resume' }
  | { type: 'camera.setHandedness'; mode: HandednessMode }
  | { type: 'conversation.choose'; resultId: number; index: number }
  | { type: 'conversation.reject'; resultId: number }
  | { type: 'conversation.dismiss'; resultId: number }
  | { type: 'conversation.deleteWord'; wordId: number }
  | { type: 'conversation.deleteLastWord' }
  | { type: 'conversation.clear' }

export type CameraState = 'off' | 'starting' | 'ready' | 'signing' | 'reading' | 'paused' | 'error'
export type ModelStatus = 'idle' | 'loading' | 'ready' | 'missing' | 'error'

export interface WordInfo {
  gloss: string
  label: string
}

export interface RecognizerMetrics {
  labels: number
  testTop1: number | null
  testTop5: number | null
  testTakes: number | null
  sureAt: number | null
  reliableSigns: string[]
}

export interface CandidateDto {
  gloss: string
  label: string
  p: number
}

export interface ResultDto {
  id: number
  verdict: 'sure' | 'choose' | 'retry' | 'miss'
  status: 'added' | 'open' | 'closed'
  chosen: number | null
  rejected: number[]
  truncated: boolean
  reason: string | null
  candidates: CandidateDto[]
}

export interface SentenceWordDto {
  id: number
  gloss: string
  label: string
  resultId: number | null
}

export type PlayerEvent =
  | { type: 'loaded'; protocol: number }
  | {
      type: 'ready'
      protocol: number
      engine: { version: string; three: string }
      avatar: boolean
      library: { language: string; fps: number; reviewed: boolean; approved: number; words: WordInfo[] }
      recognizer: { installed: boolean }
    }
  | { type: 'heartbeat'; t: number }
  | { type: 'stage'; state: 'ok' | 'lost' | 'unavailable' }
  | { type: 'tokens'; requestId: string; tokens: { text: string; gloss: string | null; label: string | null }[] }
  | { type: 'playback'; requestId: string | null; state: 'playing' | 'idle'; index: number; total: number; gloss: string | null; label: string | null }
  /**
   * `code` is stable for the app to localise: no_clips | coverage | clip_format | clip_unreachable |
   * clip_http | clip_too_large | clip_empty | clip_invalid | clip_failed. `reason` is English, for diagnostics.
   */
  | { type: 'unplayable'; requestId: string; code: string; reason: string; coverage: number | null }
  | { type: 'camera'; state: CameraState; errorCode: string | null }
  | { type: 'model'; status: ModelStatus; metrics: RecognizerMetrics | null }
  | { type: 'tracking'; fps: number; handsVisible: boolean; coach: CoachTip | null }
  | { type: 'conversation'; results: ResultDto[]; sentence: SentenceWordDto[] }
  | { type: 'error'; code: string; message: string }

const COMMAND_TYPES = new Set<Command['type']>([
  'init',
  'setStage',
  'setReducedMotion',
  'playText',
  'playGlosses',
  'playClips',
  'replay',
  'stop',
  'setRate',
  'showView',
  'camera.start',
  'camera.stop',
  'camera.pause',
  'camera.resume',
  'camera.setHandedness',
  'conversation.choose',
  'conversation.reject',
  'conversation.dismiss',
  'conversation.deleteWord',
  'conversation.deleteLastWord',
  'conversation.clear',
])

/** Parses one command, or throws with a message that names what was wrong (never echoes the payload). */
export function parseCommand(json: string): Command {
  let value: unknown
  try {
    value = JSON.parse(json)
  } catch {
    throw new Error('Command is not valid JSON')
  }
  if (!value || typeof value !== 'object') throw new Error('Command must be an object')
  const type = (value as { type?: unknown }).type
  if (typeof type !== 'string' || !COMMAND_TYPES.has(type as Command['type'])) throw new Error('Unknown command type')
  return value as Command
}
