// Runs the real Canvas client and dashboard builder against the mock Canvas server
// and checks the results. Also writes the sample data the browser preview uses.
//   npm run check:mock

import assert from 'node:assert/strict'
import { mkdirSync, writeFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { CanvasClient, CanvasError, normalizeBaseUrl } from '../src/main/canvas'
import { buildDashboard } from '../src/main/dashboard'
import { MOCK_TOKEN, startMockCanvas } from './mock-canvas-server'

async function main() {
  // Address handling
  assert.equal(normalizeBaseUrl('school.instructure.com'), 'https://school.instructure.com')
  assert.equal(normalizeBaseUrl(' https://school.instructure.com/courses/12 '), 'https://school.instructure.com')
  assert.equal(normalizeBaseUrl('http://localhost:4010/'), 'http://localhost:4010')
  assert.throws(() => normalizeBaseUrl('http://school.instructure.com'), /https/)
  assert.throws(() => normalizeBaseUrl(''), CanvasError)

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

    // Missing: skips the one marked done and the one from an old course.
    assert.deepEqual(
      data.missing.map((m) => m.title),
      ['Lab 9 Pre-lab', 'Quiz 7: Cell Signaling']
    )
    assert.equal(course(102).missingCount, 1)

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

    // Save a copy for the browser preview, pointed at a believable Canvas address.
    const sample = JSON.parse(
      JSON.stringify(data).replaceAll(baseUrl, 'https://canvas.example.edu')
    ) as typeof data
    const out = join(__dirname, '../src/renderer/src/dev/sample-dashboard.json')
    mkdirSync(dirname(out), { recursive: true })
    writeFileSync(out, `${JSON.stringify(sample, null, 2)}\n`)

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
}

main().catch((err) => {
  console.error(err)
  process.exit(1)
})
