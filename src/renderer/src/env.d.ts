import type { CanvasBridge } from '../../shared/types'

declare global {
  interface Window {
    /** Set by the preload script in the desktop app; missing in the browser preview. */
    canvas?: CanvasBridge
  }
}

export {}
