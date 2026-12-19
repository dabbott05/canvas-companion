// A fake Canvas API with made-up courses, for testing without a real account.
// It mimics the quirks the app has to handle: pagination, rate limiting, hidden grades,
// courses you can't open yet, and items that should be filtered out.

import { createServer, type IncomingMessage, type Server, type ServerResponse } from 'node:http'
import type { AddressInfo } from 'node:net'

export const MOCK_TOKEN = 'mock-token'


function at(now: Date, dayOffset: number, hour: number, minute = 0): string {
  const d = new Date(now)
  d.setHours(0, 0, 0, 0)
  // Calendar days, so an item stays on its day when the clocks change in between.
  d.setDate(d.getDate() + dayOffset)
  d.setHours(hour, minute, 0, 0)
  return d.toISOString()
}

const SYLLABUS_TEXT = `<h2>Course Syllabus</h2><p>${'Grading is based on exams, quizzes, labs and participation. '.repeat(8)}</p>`

/** Courses starred in Canvas when the mock runs with `starred: true`. */
const STARRED = new Set([101, 102, 103, 104])

function fixtures(now: Date) {
  const fall = { name: 'Fall 2026', end_at: at(now, 20, 0) }
  const courses = [
    {
      id: 101,
      name: 'BIO 201: Cell Biology',
      course_code: 'BIO 201',
      apply_assignment_group_weights: true,
      syllabus_body: SYLLABUS_TEXT,
      term: fall,
      enrollments: [{ type: 'student', computed_current_score: 88.42, computed_current_grade: 'B+' }]
    },
    {
      id: 102,
      name: 'CHEM 110: General Chemistry',
      course_code: 'CHEM 110',
      apply_assignment_group_weights: true,
      syllabus_body: '<p>See the <a href="/courses/102/files/555/download">syllabus PDF</a>.</p>',
      term: fall,
      enrollments: [{ type: 'student', computed_current_score: 81.9, computed_current_grade: 'B-' }]
    },
    {
      id: 103,
      name: 'ENGL 102: Writing & Argument',
      course_code: 'ENGL 102',
      apply_assignment_group_weights: false,
      syllabus_body: null,
      term: fall,
      enrollments: [{ type: 'student', computed_current_score: 93.1, computed_current_grade: 'A' }]
    },
    {
      id: 104,
      name: 'MATH 241: Calculus III',
      course_code: 'MATH 241',
      apply_assignment_group_weights: true,
      hide_final_grades: true,
      syllabus_body: SYLLABUS_TEXT,
      term: fall,
      enrollments: [{ type: 'student' }]
    },
    {
      id: 105,
      name: 'UNIV 100: First-Year Seminar',
      course_code: 'UNIV 100',
      apply_assignment_group_weights: false,
      syllabus_body: '<p>Pass/fail seminar.</p>',
      term: fall,
      enrollments: [{ type: 'student', computed_current_score: null, computed_current_grade: null }]
    },
    { id: 106, access_restricted_by_date: true },
    {
      // Last year's course that Canvas still lists as active.
      id: 107,
      name: 'PSYC 101: Intro to Psychology',
      course_code: 'PSYC 101',
      apply_assignment_group_weights: false,
      syllabus_body: null,
      term: { name: 'Spring 2025', end_at: at(now, -200, 0) },
      enrollments: [{ type: 'student', computed_current_score: 91.2, computed_current_grade: 'A-' }]
    }
  ]

  const groups: Record<number, unknown[]> = {
    101: [
      { id: 1, name: 'Exams', position: 1, group_weight: 45, rules: {} },
      { id: 2, name: 'Quizzes', position: 2, group_weight: 20, rules: { drop_lowest: 1 } },
      { id: 3, name: 'Labs', position: 3, group_weight: 25, rules: {} },
      { id: 4, name: 'Participation', position: 4, group_weight: 10, rules: {} }
    ],
    102: [
      { id: 5, name: 'Midterms', position: 1, group_weight: 40, rules: {} },
      { id: 6, name: 'Final Exam', position: 2, group_weight: 25, rules: {} },
      { id: 7, name: 'Homework', position: 3, group_weight: 20, rules: { drop_lowest: 2 } },
      { id: 8, name: 'Labs', position: 4, group_weight: 15, rules: {} }
    ],
    103: [
      { id: 9, name: 'Essays', position: 1, group_weight: 0, rules: {} },
      { id: 10, name: 'Reading Responses', position: 2, group_weight: 0, rules: {} }
    ],
    104: [
      { id: 11, name: 'Exams', position: 1, group_weight: 60, rules: {} },
      { id: 12, name: 'WebAssign', position: 2, group_weight: 25, rules: {} },
      { id: 13, name: 'Quizzes', position: 3, group_weight: 15, rules: { drop_lowest: 2 } }
    ],
    105: [],
    107: []
  }

  const sub = (s: Record<string, boolean>) => ({
    submitted: false,
    graded: false,
    late: false,
    missing: false,
    excused: false,
    ...s
  })

  const planner = [
    {
      plannable_id: 9001,
      plannable_type: 'assignment',
      course_id: 103,
      html_url: '/courses/103/assignments/9001',
      plannable: { title: 'Reading Response 12', due_at: at(now, 0, 9), points_possible: 10 },
      submissions: sub({ submitted: true, graded: true })
    },
    {
      plannable_id: 9002,
      plannable_type: 'quiz',
      course_id: 101,
      html_url: '/courses/101/quizzes/9002',
      plannable: { title: 'Quiz 9: Membrane Transport', due_at: at(now, 0, 23, 59), points_possible: 20 },
      submissions: sub({})
    },
    {
      plannable_id: 9003,
      plannable_type: 'assignment',
      course_id: 102,
      html_url: '/courses/102/assignments/9003',
      plannable: { title: 'Problem Set 11', due_at: at(now, 1, 23, 59), points_possible: 25 },
      submissions: sub({ submitted: true })
    },
    {
      plannable_id: 9004,
      plannable_type: 'planner_note',
      course_id: null,
      context_name: undefined,
      plannable: { title: 'Email TA about the lab 6 regrade', todo_date: at(now, 1, 12) },
      submissions: false
    },
    {
      plannable_id: 9005,
      plannable_type: 'assignment',
      course_id: 104,
      html_url: '/courses/104/assignments/9005',
      plannable: { title: 'WebAssign 14.6', due_at: at(now, 2, 23, 59), points_possible: 12 },
      submissions: sub({})
    },
    {
      plannable_id: 9006,
      plannable_type: 'assessment_request',
      course_id: 103,
      html_url: '/courses/103/assignments/9010/submissions/77',
      plannable: { title: 'Peer review: Final Portfolio draft', todo_date: at(now, 2, 17) },
      submissions: false
    },
    {
      plannable_id: 9007,
      plannable_type: 'assignment',
      course_id: 103,
      html_url: '/courses/103/assignments/9007',
      plannable: { title: 'Final Portfolio', due_at: at(now, 3, 17), points_possible: 150 },
      submissions: sub({})
    },
    {
      plannable_id: 9008,
      plannable_type: 'discussion_topic',
      course_id: 102,
      html_url: '/courses/102/discussion_topics/9008',
      plannable: { title: 'Final exam review: post one question', due_at: at(now, 4, 23, 59), points_possible: 5 },
      submissions: sub({})
    },
    {
      plannable_id: 9009,
      plannable_type: 'assignment',
      course_id: 101,
      html_url: '/courses/101/assignments/9009',
      plannable: { title: 'Lab Report 8: Enzyme Kinetics', due_at: at(now, 5, 23, 59), points_possible: 40 },
      submissions: sub({})
    },
    {
      plannable_id: 9010,
      plannable_type: 'calendar_event',
      course_id: 105,
      html_url: '/calendar?event_id=9010',
      plannable: { title: 'Advising appointment', start_at: at(now, 6, 14) },
      submissions: false
    },
    {
      plannable_id: 9011,
      plannable_type: 'assignment',
      course_id: 104,
      html_url: '/courses/104/assignments/9011',
      plannable: { title: 'Final Exam', due_at: at(now, 9, 10, 30), points_possible: 200 },
      submissions: sub({})
    },
    {
      plannable_id: 9012,
      plannable_type: 'quiz',
      course_id: 101,
      html_url: '/courses/101/quizzes/9012',
      plannable: { title: 'Final Exam', due_at: at(now, 11, 13), points_possible: 150 },
      submissions: sub({})
    },
    // Should be filtered out: announcement, a course that isn't in the list, and an item past the window.
    {
      plannable_id: 9013,
      plannable_type: 'announcement',
      course_id: 101,
      plannable: { title: 'Announcement in the planner' }
    },
    {
      plannable_id: 9014,
      plannable_type: 'assignment',
      course_id: 999,
      plannable: { title: 'Old course assignment', due_at: at(now, 2, 12) },
      submissions: sub({})
    },
    {
      plannable_id: 9015,
      plannable_type: 'assignment',
      course_id: 102,
      plannable: { title: 'Way in the future', due_at: at(now, 30, 12) },
      submissions: sub({})
    }
  ].map((item) => ({ ...item, plannable_date: item.plannable.due_at ?? item.plannable.todo_date ?? item.plannable.start_at }))

  const missing = [
    // No due date (the instructor marked it missing by hand). Listed first so the sort has to move it.
    { id: 7005, name: 'Reading journal', course_id: 103, due_at: null, points_possible: 15, html_url: '' },
    { id: 7001, name: 'Lab 9 Pre-lab', course_id: 102, due_at: at(now, -3, 8), points_possible: 10, html_url: '' },
    { id: 7002, name: 'Quiz 7: Cell Signaling', course_id: 101, due_at: at(now, -10, 23, 59), points_possible: 20, html_url: '' },
    {
      id: 7003,
      name: 'WebAssign 14.3',
      course_id: 104,
      due_at: at(now, -6, 23, 59),
      points_possible: 12,
      html_url: '',
      planner_override: { marked_complete: true }
    },
    { id: 7004, name: 'Old course essay', course_id: 999, due_at: at(now, -40, 12), points_possible: 50, html_url: '' }
  ]

  const announcements = [
    {
      id: 8001,
      title: 'Final exam review session Thursday',
      context_code: 'course_101',
      posted_at: at(now, -1, 15, 20),
      user_name: 'Prof. Rivera',
      message:
        '<p>We&rsquo;ll meet in Room 214 from 6&ndash;8pm. Bring questions on chapters 9&ndash;12; I&#39;ll go through last year&apos;s exam.</p>'
    },
    {
      id: 8002,
      title: 'Lab 10 is cancelled',
      context_code: 'course_102',
      posted_at: at(now, -3, 9, 5),
      author: { display_name: 'Dr. Okafor' },
      message: '<p>Lab 10 will not meet this week. Your lab grade will be averaged over the remaining labs.</p>'
    },
    {
      id: 8003,
      title: 'Portfolio rubric posted',
      context_code: 'course_103',
      posted_at: at(now, -5, 11),
      user_name: 'Ms. Chen',
      message: '<p>The rubric for the Final Portfolio is now under Files &gt; Rubrics.</p>'
    },
    {
      id: 8004,
      title: 'Office hours moved',
      context_code: 'course_104',
      posted_at: at(now, -20, 10),
      user_name: 'Prof. Haddad',
      message: '<p>Too old to show.</p>'
    }
  ]

  // Each course's navigation, and who teaches it. Instructors hide tabs, rename them and add links.
  const tab = (courseId: number, id: string, label: string, position: number, more: Record<string, unknown> = {}) => ({
    id,
    label,
    html_url: id === 'home' ? `/courses/${courseId}` : `/courses/${courseId}/${id}`,
    position,
    visibility: 'public',
    type: 'internal',
    ...more
  })
  const tabs: Record<number, unknown[]> = {
    101: [
      tab(101, 'home', 'Home', 1),
      tab(101, 'announcements', 'Announcements', 2),
      tab(101, 'syllabus', 'Syllabus', 3),
      tab(101, 'modules', 'Weekly Plan', 4),
      tab(101, 'assignments', 'Assignments', 5),
      tab(101, 'quizzes', 'Quizzes', 6),
      tab(101, 'grades', 'Grades', 7),
      tab(101, 'people', 'People', 8),
      tab(101, 'files', 'Files', 9, { hidden: true }),
      tab(101, 'context_external_tool_4', 'Lecture Recordings', 10, {
        type: 'external',
        html_url: '/courses/101/external_tools/4'
      })
    ],
    102: [
      tab(102, 'home', 'Home', 1),
      tab(102, 'assignments', 'Assignments', 2),
      tab(102, 'discussions', 'Discussions', 3, { html_url: '/courses/102/discussion_topics' }),
      tab(102, 'grades', 'Grades', 4),
      tab(102, 'pages', 'Pages', 5, { html_url: '/courses/102/wiki' }),
      tab(102, 'files', 'Files', 6)
    ],
    103: [tab(103, 'home', 'Home', 1), tab(103, 'assignments', 'Assignments', 2), tab(103, 'grades', 'Grades', 3)],
    104: [tab(104, 'home', 'Home', 1), tab(104, 'syllabus', 'Syllabus', 2), tab(104, 'assignments', 'Assignments', 3)],
    107: [tab(107, 'home', 'Home', 1), tab(107, 'grades', 'Grades', 2)]
    // Not 105: Canvas answers 404 for its tabs.
  }

  const person = (id: number, name: string, type: string) => ({ id, name, enrollments: [{ type }] })
  const teachers: Record<number, unknown[]> = {
    101: [
      person(23, 'Priya Nair', 'TaEnrollment'),
      person(21, 'Elena Rivera', 'TeacherEnrollment'),
      person(22, 'Marcus Bell', 'TaEnrollment')
    ],
    102: [person(24, 'Chidi Okafor', 'TeacherEnrollment')],
    103: [person(25, 'Lin Chen', 'TeacherEnrollment')],
    105: [person(26, 'Dana Whitfield', 'TeacherEnrollment')],
    107: [person(27, 'Robin Castellanos', 'TeacherEnrollment')]
    // Not 104: Canvas won't let students see who's in it.
  }

  const colors = {
    custom_colors: { course_101: '#2E7D32', course_102: '#C2410C', course_103: '#7E3FBF', course_104: '#1D5FC4' }
  }

  return { courses, groups, planner, missing, announcements, tabs, teachers, colors }
}

function send(res: ServerResponse, status: number, body: unknown, headers: Record<string, string> = {}) {
  res.writeHead(status, { 'Content-Type': 'application/json', ...headers })
  res.end(JSON.stringify(body))
}

/** Serves a list in pages of `pageSize`, with a Canvas-style Link header. */
function paginate(req: IncomingMessage, res: ServerResponse, origin: string, items: unknown[], pageSize: number) {
  const url = new URL(req.url ?? '/', origin)
  const page = Number(url.searchParams.get('page') ?? '1')
  const slice = items.slice((page - 1) * pageSize, page * pageSize)
  const links: string[] = []
  if (page * pageSize < items.length) {
    const next = new URL(url)
    next.searchParams.set('page', String(page + 1))
    links.push(`<${next}>; rel="next"`)
  }
  send(res, 200, slice, links.length ? { Link: links.join(',') } : {})
}

export interface MockOptions {
  /** Whether some courses are starred in Canvas (default true). */
  starred?: boolean
}

export function startMockCanvas(
  port = 4010,
  { starred = true }: MockOptions = {}
): Promise<{ server: Server; baseUrl: string; requests: string[] }> {
  const requests: string[] = []
  let rateLimitedOnce = false

  const server = createServer((req, res) => {
    const origin = `http://127.0.0.1:${(server.address() as AddressInfo).port}`
    const url = new URL(req.url ?? '/', origin)
    requests.push(`${req.method} ${url.pathname}${url.search}`)

    if (req.headers.authorization !== `Bearer ${MOCK_TOKEN}`) {
      // Canvas sends this header only for a bad token, not for pages you aren't allowed to see.
      return send(res, 401, { errors: [{ message: 'Invalid access token.' }] }, { 'WWW-Authenticate': 'Bearer realm="canvas-lms"' })
    }

    const data = fixtures(new Date())
    const path = url.pathname

    if (path === '/api/v1/users/self') return send(res, 200, { id: 1, name: 'Sample Student', short_name: 'Sam' })
    if (path === '/api/v1/users/self/colors') return send(res, 200, data.colors)
    // Pages of 2 regardless of per_page, so pagination always gets exercised.
    if (path === '/api/v1/courses') {
      // Like Canvas, is_favorite only comes back when the request asks for it.
      const withFavorites = url.searchParams.getAll('include[]').includes('favorites')
      const courses = withFavorites
        ? data.courses.map((c) => ({ ...c, is_favorite: starred && STARRED.has(c.id) }))
        : data.courses
      return paginate(req, res, origin, courses, 2)
    }

    const groupMatch = path.match(/^\/api\/v1\/courses\/(\d+)\/assignment_groups$/)
    if (groupMatch) {
      const id = Number(groupMatch[1])
      if (id === 102 && !rateLimitedOnce) {
        rateLimitedOnce = true
        res.writeHead(403, { 'Content-Type': 'text/plain' })
        return res.end('403 Forbidden (Rate Limit Exceeded)')
      }
      const groups = data.groups[id]
      return groups ? send(res, 200, groups) : send(res, 404, { errors: [{ message: 'not found' }] })
    }

    const tabsMatch = path.match(/^\/api\/v1\/courses\/(\d+)\/tabs$/)
    if (tabsMatch) {
      const tabs = data.tabs[Number(tabsMatch[1])]
      return tabs ? paginate(req, res, origin, tabs, 4) : send(res, 404, { errors: [{ message: 'not found' }] })
    }

    const usersMatch = path.match(/^\/api\/v1\/courses\/(\d+)\/users$/)
    if (usersMatch) {
      const teachers = data.teachers[Number(usersMatch[1])]
      return teachers
        ? paginate(req, res, origin, teachers, 2)
        : send(res, 403, { status: 'unauthorized', errors: [{ message: 'user not authorized to perform that action' }] })
    }

    if (path === '/api/v1/planner/items') {
      const start = Date.parse(url.searchParams.get('start_date') ?? '')
      const end = Date.parse(url.searchParams.get('end_date') ?? '')
      const items = data.planner.filter((i) => {
        const t = Date.parse(i.plannable_date ?? '')
        return (!Number.isFinite(start) || t >= start) && (!Number.isFinite(end) || t <= end)
      })
      return paginate(req, res, origin, items, 100)
    }

    if (path === '/api/v1/users/self/missing_submissions') {
      const items = data.missing.map((m) => ({ ...m, html_url: `${origin}/courses/${m.course_id}/assignments/${m.id}` }))
      return send(res, 200, items)
    }

    if (path === '/api/v1/announcements') {
      const codes = url.searchParams.getAll('context_codes[]')
      const start = Date.parse(url.searchParams.get('start_date') ?? '')
      const items = data.announcements
        .filter((a) => codes.includes(a.context_code))
        .filter((a) => !Number.isFinite(start) || Date.parse(a.posted_at) >= start)
        .filter((a, _, all) => {
          if (url.searchParams.get('latest_only') !== 'true') return true
          const sameCourse = all.filter((other) => other.context_code === a.context_code)
          return sameCourse.every((other) => other.posted_at <= a.posted_at)
        })
        .map((a) => ({ ...a, html_url: `${origin}/courses/${a.context_code.slice(7)}/discussion_topics/${a.id}` }))
      return send(res, 200, items)
    }

    send(res, 404, { errors: [{ message: `No mock for ${path}` }] })
  })

  return new Promise((resolve) => {
    server.listen(port, '127.0.0.1', () => {
      const { port: actual } = server.address() as AddressInfo
      resolve({ server, baseUrl: `http://127.0.0.1:${actual}`, requests })
    })
  })
}
