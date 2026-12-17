// Runs the real Canvas client and dashboard builder against the mock Canvas server
// and checks the results.
//   npm run check:mock
// With --write-sample (npm run sample:update) it also saves the result, once every check
// has passed, as the sample data the browser preview uses.

import assert from 'node:assert/strict'
import { mkdirSync, writeFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { isComingUp, isDueThisWeek } from '../src/shared/due'
import type { DashboardData, DueItem } from '../src/shared/types'
import { CanvasClient, CanvasError, normalizeBaseUrl } from '../src/main/canvas'
import { buildDashboard, newestFirst } from '../src/main/dashboard'
import { MOCK_TOKEN, startMockCanvas } from './mock-canvas-server'

const SAMPLE_PATH = join(__dirname, '../src/renderer/src/dev/sample-dashboard.json')

/** Runs `work` with the local time zone set to `timeZone`, so date checks mean the same on any machine. */
async function inTimeZone<T>(timeZone: string, work: () => Promise<T> | T): Promise<T> {
  const saved = process.env.TZ
  process.env.TZ = timeZone
  try {
    return await work()
  } finally {
    if (saved === undefined) delete process.env.TZ
    else process.env.TZ = saved
  }
}

async function main() {
  const writeSample = process.argv.includes('--write-sample')

  // Address handling
  assert.equal(normalizeBaseUrl('school.instructure.com'), 'https://school.instructure.com')
  assert.equal(normalizeBaseUrl(' https://school.instructure.com/courses/12 '), 'https://school.instructure.com')
  assert.equal(normalizeBaseUrl('http://localhost:4010/'), 'http://localhost:4010')
  assert.throws(() => normalizeBaseUrl('http://school.instructure.com'), /https/)
  assert.throws(() => normalizeBaseUrl(''), CanvasError)

  // Sorting by date: newest first, then anything without a usable date, in its original order.
  assert.deepEqual(
    [
      { id: 'a', date: null },
      { id: 'b', date: '2026-01-01T00:00:00Z' },
      { id: 'c', date: 'not a date' },
      { id: 'd', date: '2026-03-01T00:00:00Z' },
      { id: 'e', date: null }
    ]
      .sort(newestFirst((x) => x.date))
      .map((x) => x.id),
    ['d', 'b', 'a', 'c', 'e']
  )

  // "Due this week" runs to midnight at the end of day 7, counting today as day 1, in local
  // time. Checked in Chicago the week the clocks go back (November 1, 2026), so a week of
  // 6 or 8 days, or of 7 × 24 hours, fails here.
  await inTimeZone('America/Chicago', () => {
    const now = new Date('2026-10-29T10:00:00-05:00') // Thursday morning: day 1
    const assignmentDue = (dueAt: string): DueItem => ({
      id: 'assignment-1',
      kind: 'assignment',
      title: 'Problem set',
      courseId: 101,
      courseName: 'BIO 201',
      dueAt,
      points: 10,
      url: null,
      status: { submitted: false, graded: false, late: false, missing: false, excused: false, markedDone: false }
    })
    assert.equal(isDueThisWeek(assignmentDue('2026-10-29T08:00:00-05:00'), now), true, 'past due earlier today')
    assert.equal(isDueThisWeek(assignmentDue('2026-11-03T23:59:00-06:00'), now), true, '11:59pm on day 6')
    assert.equal(isDueThisWeek(assignmentDue('2026-11-04T23:59:00-06:00'), now), true, '11:59pm on day 7')
    assert.equal(isDueThisWeek(assignmentDue('2026-11-05T00:00:00-06:00'), now), false, 'midnight starting day 8')
  })

  let sample: DashboardData
  const { server, baseUrl, requests } = await startMockCanvas(0)
  try {
    // A wrong token gives a clear 401 error.
    await assert.rejects(
      new CanvasClient(baseUrl, 'wrong-token').get('/api/v1/users/self'),
      (err: unknown) => err instanceof CanvasError && err.status === 401 && /rejected the access token/.test(err.message)
    )

    const data = await buildDashboard(new CanvasClient(baseUrl, MOCK_TOKEN))

    assert.deepEqual(data.warnings, [], 'no section should fail')
    assert.equal(data.userName, 'Sam')

    // Pagination: 7 courses served 2 per page, minus the one you can't open yet.
    assert.equal(requests.filter((r) => r.startsWith('GET /api/v1/courses?')).length, 4)
    assert.deepEqual(
      data.courses.map((c) => c.id),
      [101, 102, 103, 104, 107, 105]
    )

    // Starred courses are shown by default; the rest are there for "Show all".
    assert.equal(data.courseSelection, 'starred')
    assert.deepEqual(
      data.courses.filter((c) => c.shownByDefault).map((c) => c.id),
      [101, 102, 103, 104]
    )
    assert.equal(data.courses.find((c) => c.id === 107)?.ended, true)
    assert.equal(data.courses.find((c) => c.id === 105)?.ended, false)

    const course = (id: number) => data.courses.find((c) => c.id === id)!
    assert.equal(course(101).score, 88.42)
    assert.equal(course(101).grade, 'B+')
    assert.equal(course(101).weighted, true)
    assert.deepEqual(
      course(101).groups.map((g) => [g.name, g.weight, g.dropLowest]),
      [
        ['Exams', 45, 0],
        ['Quizzes', 20, 1],
        ['Labs', 25, 0],
        ['Participation', 10, 0]
      ]
    )
    assert.equal(course(101).syllabus, 'text')
    // CHEM's groups were rate-limited once, then retried successfully.
    assert.equal(course(102).groups.length, 4)
    assert.equal(requests.filter((r) => r.includes('/courses/102/assignment_groups')).length, 2)
    assert.equal(course(102).syllabus, 'file')
    assert.equal(course(103).weighted, false)
    assert.equal(course(103).syllabus, 'none')
    assert.equal(course(104).gradesHidden, true)
    assert.equal(course(104).score, null)
    assert.equal(course(101).color, '#2E7D32')
    assert.equal(course(105).color, null)

    // Upcoming: no announcements, no unknown courses, nothing past the 14-day window, sorted by time.
    const titles = data.due.map((d) => d.title)
    assert.ok(!titles.includes('Announcement in the planner'))
    assert.ok(!titles.includes('Old course assignment'))
    assert.ok(!titles.includes('Way in the future'))
    assert.equal(data.due.length, 12)
    for (let i = 1; i < data.due.length; i++) {
      assert.ok(Date.parse(data.due[i - 1].dueAt) <= Date.parse(data.due[i].dueAt), 'due items sorted')
    }
    const note = data.due.find((d) => d.kind === 'note')!
    assert.equal(note.courseName, 'Personal')
    assert.equal(note.url, null)
    const quiz = data.due.find((d) => d.title.startsWith('Quiz 9'))!
    assert.equal(quiz.url, `${baseUrl}/courses/101/quizzes/9002`)
    assert.equal(data.due.find((d) => d.kind === 'peer_review')?.courseId, 103)

    // Due this week counts open graded work only: ENGL's peer review and UNIV's advising
    // appointment are in the week but aren't counted. The course cards add up to the top stat.
    assert.deepEqual(
      data.courses.map((c) => [c.id, c.dueThisWeek]),
      [
        [101, 2],
        [102, 1],
        [103, 1],
        [104, 1],
        [107, 0],
        [105, 0]
      ]
    )
    const topStat = data.due.filter((d) => isDueThisWeek(d, new Date(data.fetchedAt))).length
    assert.equal(
      data.courses.reduce((sum, c) => sum + c.dueThisWeek, 0),
      topStat,
      'course cards add up to the top stat'
    )
    // Work due before today doesn't count, even while it's still open (with the app left open
    // overnight, yesterday's items are still in the list).
    const fetchedAt = new Date(data.fetchedAt)
    const yesterday = new Date(fetchedAt)
    yesterday.setDate(yesterday.getDate() - 1)
    const openWork = data.due.find((d) => isDueThisWeek(d, fetchedAt))!
    assert.equal(isDueThisWeek({ ...openWork, dueAt: yesterday.toISOString() }, fetchedAt), false, 'open work due yesterday')

    // "Coming up" with the app left open for 3 days: everything from that day on, plus work still
    // to hand in from earlier days. Finished work, the to-do and the peer review from then are gone.
    const later = new Date(fetchedAt)
    later.setDate(later.getDate() + 3)
    assert.deepEqual(
      data.due.filter((d) => isComingUp(d, later)).map((d) => d.title),
      [
        'Quiz 9: Membrane Transport',
        'WebAssign 14.6',
        'Final Portfolio',
        'Final exam review: post one question',
        'Lab Report 8: Enzyme Kinetics',
        'Advising appointment',
        'Final Exam',
        'Final Exam'
      ],
      'coming up, 3 days later'
    )

    // Missing: skips the one marked done and the one from an old course. The one with no
    // due date goes last, even though the mock lists it first.
    assert.deepEqual(
      data.missing.map((m) => m.title),
      ['Lab 9 Pre-lab', 'Quiz 7: Cell Signaling', 'Reading journal']
    )
    assert.equal(data.missing[2].dueAt, null)
    assert.equal(course(102).missingCount, 1)
    assert.equal(course(103).missingCount, 1)

    // Announcements: last 14 days only, newest first, HTML turned into text.
    assert.deepEqual(
      data.announcements.map((a) => a.title),
      ['Final exam review session Thursday', 'Lab 10 is cancelled', 'Portfolio rubric posted']
    )
    assert.equal(
      data.announcements[0].snippet,
      'We’ll meet in Room 214 from 6–8pm. Bring questions on chapters 9–12; I\'ll go through last year\'s exam.'
    )
    assert.equal(data.announcements[1].author, 'Dr. Okafor')
    assert.equal(data.announcements[2].snippet, 'The rubric for the Final Portfolio is now under Files > Rubrics.')

    // The preview's copy points at a believable Canvas address instead of the mock's.
    sample = JSON.parse(JSON.stringify(data).replaceAll(baseUrl, 'https://canvas.example.edu')) as DashboardData

    console.log(`All checks passed (${requests.length} requests to the mock).`)
    console.log(
      `Courses: ${data.courses.length}, upcoming: ${data.due.length}, missing: ${data.missing.length}, announcements: ${data.announcements.length}`
    )
  } finally {
    server.close()
  }

  // With nothing starred, show courses that haven't ended instead.
  const unstarred = await startMockCanvas(0, { starred: false })
  try {
    const data = await buildDashboard(new CanvasClient(unstarred.baseUrl, MOCK_TOKEN))
    assert.equal(data.courseSelection, 'current')
    assert.deepEqual(
      data.courses.filter((c) => c.shownByDefault).map((c) => c.id),
      [101, 102, 103, 104, 105]
    )
    console.log('Nothing-starred fallback checks passed.')
  } finally {
    unstarred.server.close()
  }

  // "Coming up" ends at midnight 14 calendar days out, even when the clocks go back in between
  // (US daylight saving time ends on November 1, 2026). Run in Chicago time so this means the
  // same thing on any machine.
  await inTimeZone('America/Chicago', async () => {
    const dst = await startMockCanvas(0)
    try {
      await buildDashboard(new CanvasClient(dst.baseUrl, MOCK_TOKEN), { now: new Date('2026-10-25T15:00:00-05:00') })
      const request = dst.requests.find((r) => r.startsWith('GET /api/v1/planner/items?'))!
      const query = new URL(request.slice('GET '.length), dst.baseUrl).searchParams
      assert.equal(query.get('start_date'), '2026-10-25T05:00:00.000Z', 'midnight on Oct 25, Chicago time')
      assert.equal(query.get('end_date'), '2026-11-08T06:00:00.000Z', 'midnight on Nov 8, Chicago time')
      console.log('Daylight saving check passed.')
    } finally {
      dst.server.close()
    }
  })

  if (writeSample) {
    mkdirSync(dirname(SAMPLE_PATH), { recursive: true })
    writeFileSync(SAMPLE_PATH, `${JSON.stringify(sample, null, 2)}\n`)
    console.log('Saved the browser preview sample: src/renderer/src/dev/sample-dashboard.json')
  }
}

main().catch((err) => {
  console.error(err)
  process.exit(1)
})
