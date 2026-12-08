// Types shared by the main process (Node), the preload bridge, and the UI.

export interface AppConfigStatus {
  configured: boolean
  baseUrl: string | null
}

export type SaveConfigResult = { ok: true; userName: string } | { ok: false; error: string }

export interface GradeGroup {
  name: string
  /** Percent of the course grade. Only meaningful when the course is weighted. */
  weight: number | null
  dropLowest: number
  dropHighest: number
}

/** How the syllabus shows up in Canvas: written on the Syllabus page, a link to a file, or missing. */
export type SyllabusKind = 'text' | 'file' | 'none'

export interface CourseSummary {
  id: number
  name: string
  code: string
  term: string | null
  color: string | null
  url: string
  /** Current score in percent, over graded work only. */
  score: number | null
  /** Letter grade, if the course has a grading scheme. */
  grade: string | null
  gradesHidden: boolean
  /** True when the course uses weighted assignment groups (categories). */
  weighted: boolean
  groups: GradeGroup[]
  syllabus: SyllabusKind
  dueThisWeek: number
  missingCount: number
  /** Starred (favorited) in Canvas. */
  starred: boolean
  /** The course's (or its term's) end date has passed. */
  ended: boolean
  /** Shown unless you choose to see all courses. */
  shownByDefault: boolean
}

/**
 * How the default course list was picked: courses starred in Canvas, or, when nothing
 * (or everything) is starred, courses that haven't ended.
 */
export type CourseSelection = 'starred' | 'current'

export type ItemKind =
  | 'assignment'
  | 'quiz'
  | 'discussion'
  | 'page'
  | 'event'
  | 'note'
  | 'peer_review'
  | 'other'

export interface ItemStatus {
  submitted: boolean
  graded: boolean
  late: boolean
  missing: boolean
  excused: boolean
  markedDone: boolean
}

export interface DueItem {
  id: string
  kind: ItemKind
  title: string
  courseId: number | null
  courseName: string
  dueAt: string
  points: number | null
  url: string | null
  status: ItemStatus
}

export interface MissingItem {
  id: number
  title: string
  courseId: number
  courseName: string
  dueAt: string | null
  points: number | null
  url: string
}

export interface Announcement {
  id: number
  title: string
  courseId: number | null
  courseName: string
  postedAt: string | null
  author: string | null
  snippet: string
  url: string
}

export interface DashboardData {
  userName: string
  baseUrl: string
  fetchedAt: string
  courses: CourseSummary[]
  courseSelection: CourseSelection
  due: DueItem[]
  missing: MissingItem[]
  announcements: Announcement[]
  /** Parts of the dashboard that failed to load; the rest still shows. */
  warnings: string[]
}

export type DashboardResult =
  | { ok: true; data: DashboardData }
  | { ok: false; error: string; needsSetup?: boolean }

/** What the preload script exposes to the UI as `window.canvas`. */
export interface CanvasBridge {
  getConfig(): Promise<AppConfigStatus>
  saveConfig(baseUrl: string, token: string): Promise<SaveConfigResult>
  clearConfig(): Promise<void>
  loadDashboard(): Promise<DashboardResult>
  openExternal(url: string): Promise<void>
}
