// Pulls everything the dashboard needs from Canvas and shapes it for the UI.

import type {
  Announcement,
  CourseSummary,
  DashboardData,
  DueItem,
  GradeGroup,
  ItemKind,
  MissingItem,
  SyllabusKind
} from '../shared/types'
import { isDueThisWeek } from '../shared/due'
import type { CanvasClient } from './canvas'
import { stripHtml, truncate } from './html'

// Raw Canvas shapes: only the fields we read.
interface RawUser {
  id: number
  name?: string
  short_name?: string
}
interface RawEnrollment {
  type?: string
  computed_current_score?: number | null
  computed_current_grade?: string | null
}
interface RawCourse {
  id: number
  name?: string
  course_code?: string
  access_restricted_by_date?: boolean
  hide_final_grades?: boolean
  apply_assignment_group_weights?: boolean
  syllabus_body?: string | null
  term?: { name?: string; end_at?: string | null } | null
  end_at?: string | null
  restrict_enrollments_to_course_dates?: boolean
  /** Present when the request includes "favorites": the course is starred in Canvas. */
  is_favorite?: boolean
  enrollments?: RawEnrollment[]
}
interface RawGroup {
  id: number
  name: string
  position?: number
  group_weight?: number | null
  rules?: { drop_lowest?: number; drop_highest?: number } | null
}
interface RawPlannerItem {
  plannable_id: number | string
  plannable_type: string
  plannable_date?: string
  course_id?: number | null
  context_name?: string
  html_url?: string
  plannable?: {
    title?: string
    name?: string
    due_at?: string | null
    todo_date?: string | null
    start_at?: string | null
    points_possible?: number | null
  }
  submissions?:
    | false
    | { submitted?: boolean; graded?: boolean; late?: boolean; missing?: boolean; excused?: boolean }
  planner_override?: { marked_complete?: boolean } | null
}
interface RawMissing {
  id: number
  name: string
  course_id: number
  due_at?: string | null
  points_possible?: number | null
  html_url: string
  planner_override?: { marked_complete?: boolean } | null
}
interface RawAnnouncement {
  id: number
  title: string
  context_code?: string
  posted_at?: string | null
  html_url: string
  message?: string | null
  user_name?: string
  author?: { display_name?: string } | null
}
interface RawColors {
  custom_colors?: Record<string, string>
}

export interface BuildOptions {
  now?: Date
  /** How far ahead "Coming up" looks. */
  dueWindowDays?: number
  /** How far back announcements go. */
  announcementDays?: number
}

const DAY_MS = 86_400_000

const KIND_BY_TYPE: Record<string, ItemKind> = {
  assignment: 'assignment',
  quiz: 'quiz',
  discussion_topic: 'discussion',
  wiki_page: 'page',
  calendar_event: 'event',
  planner_note: 'note',
  assessment_request: 'peer_review'
}

export async function buildDashboard(client: CanvasClient, opts: BuildOptions = {}): Promise<DashboardData> {
  const now = opts.now ?? new Date()
  const dueWindowDays = opts.dueWindowDays ?? 14
  const announcementDays = opts.announcementDays ?? 14
  const warnings: string[] = []

  // Optional sections degrade to empty with a warning instead of failing the whole dashboard.
  async function soft<T>(label: string, fallback: T, work: () => Promise<T>): Promise<T> {
    try {
      return await work()
    } catch (err) {
      warnings.push(`${label}: ${err instanceof Error ? err.message : String(err)}`)
      return fallback
    }
  }

  const [user, rawCourses, colors] = await Promise.all([
    client.get<RawUser>('/api/v1/users/self'),
    client.getAll<RawCourse>('/api/v1/courses', {
      enrollment_state: 'active',
      enrollment_type: 'student',
      'include[]': ['total_scores', 'term', 'syllabus_body', 'favorites']
    }),
    soft<RawColors>('Course colors', {}, () => client.get<RawColors>('/api/v1/users/self/colors'))
  ])

  const courses = rawCourses.filter((c) => !c.access_restricted_by_date && c.name)
  const courseIds = new Set(courses.map((c) => c.id))
  const courseName = new Map(courses.map((c) => [c.id, c.name ?? c.course_code ?? `Course ${c.id}`]))

  const startOfToday = new Date(now)
  startOfToday.setHours(0, 0, 0, 0)
  // Calendar days, not 24-hour steps, so the window still ends at midnight across a
  // daylight saving change (the same way weekEnd counts the 7 days).
  const dueEnd = new Date(startOfToday)
  dueEnd.setDate(dueEnd.getDate() + dueWindowDays)
  const annStart = new Date(now.getTime() - announcementDays * DAY_MS)
  const annEnd = new Date(now.getTime() + DAY_MS)

  const [planner, rawMissing, rawAnnouncements, groupLists] = await Promise.all([
    soft<RawPlannerItem[]>('Upcoming work', [], () =>
      client.getAll<RawPlannerItem>('/api/v1/planner/items', {
        start_date: startOfToday.toISOString(),
        end_date: dueEnd.toISOString()
      })
    ),
    soft<RawMissing[]>('Missing work', [], () =>
      client.getAll<RawMissing>('/api/v1/users/self/missing_submissions', {
        'filter[]': ['submittable'],
        'include[]': ['planner_overrides']
      })
    ),
    courses.length === 0
      ? Promise.resolve([] as RawAnnouncement[])
      : soft<RawAnnouncement[]>('Announcements', [], () =>
          client.getAll<RawAnnouncement>('/api/v1/announcements', {
            'context_codes[]': courses.map((c) => `course_${c.id}`),
            start_date: annStart.toISOString().slice(0, 10),
            end_date: annEnd.toISOString().slice(0, 10)
          })
        ),
    mapLimit(courses, 4, (c) =>
      soft<RawGroup[]>(`Grade categories for ${courseName.get(c.id)}`, [], () =>
        client.getAll<RawGroup>(`/api/v1/courses/${c.id}/assignment_groups`)
      )
    )
  ])

  const absolute = (href: string | undefined): string | null => {
    if (!href) return null
    try {
      const url = new URL(href, client.baseUrl)
      return url.protocol === 'https:' || url.protocol === 'http:' ? url.toString() : null
    } catch {
      return null
    }
  }

  const due: DueItem[] = planner
    .filter((item) => item.plannable_type !== 'announcement')
    .filter((item) => item.course_id == null || courseIds.has(item.course_id))
    .map((item): DueItem | null => {
      const p = item.plannable ?? {}
      const dueAt = p.due_at ?? p.todo_date ?? p.start_at ?? item.plannable_date
      if (!dueAt) return null
      const subs = item.submissions || {}
      const courseId = item.course_id ?? null
      return {
        id: `${item.plannable_type}-${item.plannable_id}`,
        kind: KIND_BY_TYPE[item.plannable_type] ?? 'other',
        title: p.title ?? p.name ?? 'Untitled',
        courseId,
        courseName: (courseId != null ? courseName.get(courseId) : undefined) ?? item.context_name ?? 'Personal',
        dueAt,
        points: p.points_possible ?? null,
        url: absolute(item.html_url),
        status: {
          submitted: !!subs.submitted,
          graded: !!subs.graded,
          late: !!subs.late,
          missing: !!subs.missing,
          excused: !!subs.excused,
          markedDone: !!item.planner_override?.marked_complete
        }
      }
    })
    .filter((item): item is DueItem => item !== null)
    .sort((a, b) => Date.parse(a.dueAt) - Date.parse(b.dueAt))

  const missing: MissingItem[] = rawMissing
    .filter((a) => courseIds.has(a.course_id) && !a.planner_override?.marked_complete)
    .map((a) => ({
      id: a.id,
      title: a.name,
      courseId: a.course_id,
      courseName: courseName.get(a.course_id) ?? `Course ${a.course_id}`,
      dueAt: a.due_at ?? null,
      points: a.points_possible ?? null,
      url: absolute(a.html_url) ?? `${client.baseUrl}/courses/${a.course_id}`
    }))
    .sort(newestFirst((m) => m.dueAt))

  const announcements: Announcement[] = rawAnnouncements
    .map((a) => {
      const match = a.context_code?.match(/^course_(\d+)$/)
      const courseId = match ? Number(match[1]) : null
      return {
        id: a.id,
        title: a.title,
        courseId,
        courseName: (courseId != null ? courseName.get(courseId) : undefined) ?? '',
        postedAt: a.posted_at ?? null,
        author: a.author?.display_name ?? a.user_name ?? null,
        snippet: truncate(stripHtml(a.message), 220),
        url: absolute(a.html_url) ?? client.baseUrl
      }
    })
    .sort(newestFirst((a) => a.postedAt))
    .slice(0, 20)

  // Which courses to show by default: the ones starred in Canvas (what the Canvas dashboard
  // shows). With no stars, or every course starred, fall back to courses that haven't ended,
  // since Canvas often leaves old courses "active".
  const starredCount = courses.filter((c) => c.is_favorite).length
  const courseSelection = starredCount > 0 && starredCount < courses.length ? 'starred' : 'current'
  const hasEnded = (course: RawCourse) => {
    const end = course.restrict_enrollments_to_course_dates
      ? course.end_at
      : (course.term?.end_at ?? course.end_at)
    return !!end && Date.parse(end) < now.getTime()
  }

  const summaries: CourseSummary[] = courses
    .map((course, index): CourseSummary => {
      const ended = hasEnded(course)
      const enrollment = course.enrollments?.find((e) => e.type === 'student') ?? course.enrollments?.[0]
      const groups: GradeGroup[] = [...groupLists[index]]
        .sort((a, b) => (a.position ?? 0) - (b.position ?? 0))
        .map((g) => ({
          name: g.name,
          weight: g.group_weight ?? null,
          dropLowest: g.rules?.drop_lowest ?? 0,
          dropHighest: g.rules?.drop_highest ?? 0
        }))
      return {
        id: course.id,
        name: course.name ?? `Course ${course.id}`,
        code: course.course_code ?? '',
        term: course.term?.name ?? null,
        color: colors.custom_colors?.[`course_${course.id}`] ?? null,
        url: `${client.baseUrl}/courses/${course.id}`,
        score: enrollment?.computed_current_score ?? null,
        grade: enrollment?.computed_current_grade ?? null,
        gradesHidden: !!course.hide_final_grades,
        weighted: !!course.apply_assignment_group_weights,
        groups,
        syllabus: classifySyllabus(course.syllabus_body),
        dueThisWeek: due.filter((d) => d.courseId === course.id && isDueThisWeek(d, now)).length,
        missingCount: missing.filter((m) => m.courseId === course.id).length,
        starred: !!course.is_favorite,
        ended,
        shownByDefault: courseSelection === 'starred' ? !!course.is_favorite : !ended
      }
    })
    .sort((a, b) => a.name.localeCompare(b.name))

  return {
    userName: user.short_name || user.name || 'there',
    baseUrl: client.baseUrl,
    fetchedAt: now.toISOString(),
    courses: summaries,
    courseSelection,
    due,
    missing,
    announcements,
    warnings
  }
}

function classifySyllabus(html: string | null | undefined): SyllabusKind {
  if (!html) return 'none'
  const text = stripHtml(html)
  const linksToFile = /\/files\/\d+|\.(pdf|docx?)\b/i.test(html)
  if (text.length >= 300) return 'text'
  if (linksToFile) return 'file'
  return text.length > 0 ? 'text' : 'none'
}

/**
 * A sort comparator: newest date first, then everything without a usable date, in the order
 * it came in. (Subtracting Date.parse results gives NaN for a missing date, which makes the
 * order depend on the JS engine.)
 */
export function newestFirst<T>(dateOf: (item: T) => string | null): (a: T, b: T) => number {
  const time = (item: T) => {
    const date = dateOf(item)
    const ms = date ? Date.parse(date) : NaN
    return Number.isNaN(ms) ? null : ms
  }
  return (a, b) => {
    const ta = time(a)
    const tb = time(b)
    if (ta === null || tb === null) return (ta === null ? 1 : 0) - (tb === null ? 1 : 0)
    return tb - ta
  }
}

/** Like Promise.all(items.map(fn)) but with at most `limit` requests in flight. */
async function mapLimit<T, R>(items: T[], limit: number, fn: (item: T) => Promise<R>): Promise<R[]> {
  const results = new Array<R>(items.length)
  let next = 0
  const worker = async () => {
    while (next < items.length) {
      const i = next++
      results[i] = await fn(items[i])
    }
  }
  await Promise.all(Array.from({ length: Math.min(limit, items.length) }, worker))
  return results
}
