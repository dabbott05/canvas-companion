import type { CanvasBridge } from '../../shared/types'

let bridgePromise: Promise<CanvasBridge> | null = null

/** The desktop app's bridge, or sample data when the UI runs in a plain browser during development. */
export function getBridge(): Promise<CanvasBridge> {
  if (!bridgePromise) {
    if (window.canvas) bridgePromise = Promise.resolve(window.canvas)
    else if (import.meta.env.DEV) bridgePromise = import('./dev/sampleBridge').then((m) => m.sampleBridge)
    else bridgePromise = Promise.reject(new Error('Canvas Companion must run inside the desktop app.'))
  }
  return bridgePromise
}

export function openLink(url: string | null | undefined): void {
  if (!url) return
  void getBridge().then((bridge) => bridge.openExternal(url))
}
