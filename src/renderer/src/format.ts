const DAY_MS = 86_400_000

const startOfDay = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime()

export function dayKey(iso: string): string {
  const d = new Date(iso)
  return `${d.getFullYear()}-${d.getMonth()}-${d.getDate()}`
}

export function dayLabel(iso: string, now = new Date()): string {
  const d = new Date(iso)
  const diff = Math.round((startOfDay(d) - startOfDay(now)) / DAY_MS)
  if (diff === 0) return 'Today'
  if (diff === 1) return 'Tomorrow'
  if (diff === -1) return 'Yesterday'
  return d.toLocaleDateString(undefined, { weekday: 'long', month: 'short', day: 'numeric' })
}

export function timeLabel(iso: string): string {
  return new Date(iso).toLocaleTimeString(undefined, { hour: 'numeric', minute: '2-digit' })
}

export function shortDate(iso: string | null): string {
  if (!iso) return 'No due date'
  return new Date(iso).toLocaleDateString(undefined, { month: 'short', day: 'numeric' })
}

export function relativeTime(iso: string | null, now = new Date()): string {
  if (!iso) return ''
  const diffMs = now.getTime() - new Date(iso).getTime()
  const minutes = Math.round(diffMs / 60_000)
  if (minutes < 1) return 'just now'
  if (minutes < 60) return `${minutes} min ago`
  const hours = Math.round(minutes / 60)
  if (hours < 24) return `${hours} h ago`
  const days = Math.round(hours / 24)
  if (days < 7) return `${days} d ago`
  return shortDate(iso)
}

export function formatScore(score: number): string {
  return `${score.toFixed(1)}%`
}

export function formatPoints(points: number | null): string | null {
  if (points == null) return null
  return `${Number.isInteger(points) ? points : points.toFixed(1)} pts`
}

export const NEUTRAL_COLOR = '#8a8f98'

/** Fallback course colors when you haven't picked one in Canvas. */
const PALETTE = ['#3b6fd8', '#c2410c', '#0f8a6a', '#9333ea', '#b4235a', '#0e7490', '#a16207', '#4f46e5']

function hue(hex: string): number | null {
  const m = hex.match(/^#?([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$/i)
  if (!m) return null
  const [r, g, b] = m.slice(1).map((h) => parseInt(h, 16) / 255)
  const max = Math.max(r, g, b)
  const d = max - Math.min(r, g, b)
  if (d === 0) return null
  const h = max === r ? ((g - b) / d) % 6 : max === g ? (b - r) / d + 2 : (r - g) / d + 4
  return (h * 60 + 360) % 360
}

/** Uses your Canvas course colors, and gives the rest palette colors that look different from those. */
export function assignCourseColors(courses: Array<{ id: number; color: string | null }>): Map<number, string> {
  const takenHues = courses.map((c) => (c.color ? hue(c.color) : null)).filter((h): h is number => h !== null)
  const farEnough = (p: string) => {
    const h = hue(p)!
    return takenHues.every((t) => Math.min(Math.abs(h - t), 360 - Math.abs(h - t)) > 20)
  }
  const free = PALETTE.filter(farEnough)
  const colors = new Map<number, string>()
  let next = 0
  for (const course of courses) {
    colors.set(course.id, course.color ?? free[next++ % Math.max(free.length, 1)] ?? PALETTE[course.id % PALETTE.length])
  }
  return colors
}
