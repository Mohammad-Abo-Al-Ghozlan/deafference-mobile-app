/**
 * Transport for protocol v1. Flutter registers a JavaScript channel named
 * `DfxBridge`; outside the app (headless tests) events collect on
 * `window.__dfxEvents` instead, so the same page runs everywhere.
 */
import { parseCommand, type Command, type PlayerEvent } from './protocol'

interface Channel {
  postMessage(message: string): void
}

declare global {
  interface Window {
    DfxBridge?: Channel
    __dfxEvents?: PlayerEvent[]
    dfx?: { protocol: number; receive(json: string): void }
  }
}

export type Emit = (event: PlayerEvent) => void

export function emit(event: PlayerEvent) {
  const channel = window.DfxBridge
  if (channel && typeof channel.postMessage === 'function') {
    channel.postMessage(JSON.stringify(event))
    return
  }
  ;(window.__dfxEvents ??= []).push(event)
}

/** Installs `window.dfx.receive`, the single entry point for commands. */
export function listen(protocol: number, handle: (command: Command) => void | Promise<void>) {
  window.dfx = {
    protocol,
    receive(json: string) {
      let command: Command
      try {
        command = parseCommand(json)
      } catch (error) {
        emit({ type: 'error', code: 'bad_command', message: error instanceof Error ? error.message : 'Bad command' })
        return
      }
      Promise.resolve()
        .then(() => handle(command))
        .catch((error: unknown) => {
          emit({ type: 'error', code: 'command_failed', message: `${command.type}: ${error instanceof Error ? error.message : String(error)}` })
        })
    },
  }
}
