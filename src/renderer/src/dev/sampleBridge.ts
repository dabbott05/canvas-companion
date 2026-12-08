// Stand-in for the desktop bridge when the UI runs in a plain browser (npm run web:preview).
// Add ?setup to the URL to see the connect screen.

import type { CanvasBridge, DashboardData } from '../../../shared/types'
import sample from './sample-dashboard.json'

const data = sample as DashboardData
const params = new URLSearchParams(window.location.search)
const delay = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms))

export const sampleBridge: CanvasBridge = {
  async getConfig() {
    return params.has('setup') ? { configured: false, baseUrl: null } : { configured: true, baseUrl: data.baseUrl }
  },
  async saveConfig() {
    await delay(500)
    return { ok: false, error: 'This is the browser preview. Run the desktop app to connect to Canvas.' }
  },
  async clearConfig() {},
  async loadDashboard() {
    await delay(300)
    // Shift the sample's dates by whole days so "today" in the sample is today.
    const midnight = (ms: number) => new Date(ms).setHours(0, 0, 0, 0)
    const shift = Math.round((midnight(Date.now()) - midnight(Date.parse(data.fetchedAt))) / 86_400_000) * 86_400_000
    const move = (iso: string | null) => (iso ? new Date(Date.parse(iso) + shift).toISOString() : iso)
    return {
      ok: true,
      data: {
        ...data,
        fetchedAt: new Date().toISOString(),
        due: data.due.map((d) => ({ ...d, dueAt: move(d.dueAt)! })),
        missing: data.missing.map((m) => ({ ...m, dueAt: move(m.dueAt) })),
        announcements: data.announcements.map((a) => ({ ...a, postedAt: move(a.postedAt) }))
      }
    }
  },
  async openExternal(url) {
    window.open(url, '_blank', 'noopener')
  }
}
