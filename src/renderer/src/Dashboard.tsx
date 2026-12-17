import { useEffect, useMemo, useState, type CSSProperties, type ReactNode } from 'react'
import type { Announcement, CourseSummary, DashboardData, DueItem, ItemKind, MissingItem } from '../../shared/types'
import { isComingUp, isDueThisWeek, isGradedWork, isOpen } from '../../shared/due'
import { openLink } from './bridge'
import {
  assignCourseColors,
  NEUTRAL_COLOR,
  dayKey, dayLabel, formatPoints, formatScore, relativeTime, shortDate, timeLabel } from './format'

interface Props {
  data: DashboardData
  refreshing: boolean
  refreshError: string | null
  onRefresh(): void
  onSettings(): void
}

const SHOW_ALL_KEY = 'showAllCourses'

export function Dashboard({ data, refreshing, refreshError, onRefresh, onSettings }: Props) {
  const [selectedCourse, setCourseFilter] = useState<number | null>(null)
  const [showAll, setShowAll] = useState(() => localStorage.getItem(SHOW_ALL_KEY) === 'true')
  const now = useNow(30_000)

  const toggleShowAll = () => {
    localStorage.setItem(SHOW_ALL_KEY, String(!showAll))
    setShowAll(!showAll)
  }

  const colorFor = useMemo(() => {
    const map = assignCourseColors(data.courses)
    return (id: number | null) => (id != null ? map.get(id) : undefined) ?? NEUTRAL_COLOR
  }, [data.courses])

  // Starred courses by default (or current ones when nothing is starred); everything when showAll.
  // Each card's "due this week" is counted again as of now, like the top stat: with the app left
  // open overnight, the counts from the sync would disagree with it.
  const courses = (
    showAll
      ? [...data.courses].sort((a, b) => Number(b.shownByDefault) - Number(a.shownByDefault))
      : data.courses.filter((c) => c.shownByDefault)
  ).map((c) => ({
    ...c,
    dueThisWeek: data.due.filter((d) => d.courseId === c.id && isDueThisWeek(d, now)).length
  }))
  const hideableCount = data.courses.filter((c) => !c.shownByDefault).length
  const visibleIds = new Set(courses.map((c) => c.id))
  const courseFilter = selectedCourse !== null && visibleIds.has(selectedCourse) ? selectedCourse : null

  // Items with no course (your own to-dos) always show.
  const inView = (id: number | null) =>
    courseFilter === null ? id === null || visibleIds.has(id) : id === courseFilter
  const due = data.due.filter((d) => inView(d.courseId) && isComingUp(d, now))
  const missing = data.missing.filter((m) => inView(m.courseId))
  const announcements = data.announcements.filter((a) => inView(a.courseId))
  const filteredCourse = courses.find((c) => c.id === courseFilter) ?? null
  const selectionLabel = data.courseSelection === 'starred' ? 'Starred in Canvas' : 'Current courses'

  // Same rule as each course card's count, so the cards add up to this number.
  const dueThisWeek = due.filter((d) => isDueThisWeek(d, now)).length

  return (
    <div className="app">
      <header className="app-header">
        <div className="title-block">
          <h1>Hi, {data.userName}</h1>
          <span className="muted small">
            {refreshing ? 'Syncing with Canvas…' : `Synced ${relativeTime(data.fetchedAt, new Date(now))}`}
          </span>
        </div>
        <div className="row gap no-drag">
          <button className="btn" onClick={onRefresh} disabled={refreshing}>
            {refreshing ? 'Refreshing…' : 'Refresh'}
          </button>
          <button className="btn ghost" onClick={onSettings}>
            Settings
          </button>
        </div>
      </header>

      <main className="content">
        {refreshError && <div className="banner error">Couldn't refresh: {refreshError}</div>}
        {data.warnings.length > 0 && (
          <div className="banner warn">
            Some things didn't load:
            <ul>
              {data.warnings.map((w) => (
                <li key={w}>{w}</li>
              ))}
            </ul>
          </div>
        )}

        <section className="stats">
          <Stat value={dueThisWeek} label="due in the next 7 days" tone={dueThisWeek > 0 ? 'accent' : undefined} />
          <Stat value={missing.length} label="missing" tone={missing.length > 0 ? 'danger' : undefined} />
          <Stat value={announcements.length} label="announcements, last 2 weeks" />
          {filteredCourse && (
            <button className="filter-pill" onClick={() => setCourseFilter(null)}>
              <span className="dot" style={{ background: colorFor(filteredCourse.id) }} />
              Showing {filteredCourse.code || filteredCourse.name}
              <span className="x" aria-hidden>
                ×
              </span>
            </button>
          )}
        </section>

        <section>
          <div className="section-head">
            <div className="title-block">
              <h2>Courses</h2>
              <span className="muted small">{showAll ? 'All active courses' : selectionLabel}</span>
            </div>
            <div className="row gap">
              <span className="muted small">Click a course to filter everything below</span>
              {hideableCount > 0 && (
                <button className="btn small-btn" onClick={toggleShowAll}>
                  {showAll
                    ? data.courseSelection === 'starred'
                      ? 'Show starred only'
                      : 'Show current only'
                    : `Show all ${data.courses.length}`}
                </button>
              )}
            </div>
          </div>
          {data.courses.length === 0 ? (
            <p className="empty">No active courses found for this account.</p>
          ) : courses.length === 0 ? (
            <p className="empty">No courses to show. Star the ones you're taking in Canvas, or show all courses.</p>
          ) : (
            <div className="course-grid">
              {courses.map((course) => (
                <CourseCard
                  key={course.id}
                  course={course}
                  color={colorFor(course.id)}
                  selected={courseFilter === course.id}
                  dimmed={courseFilter !== null && courseFilter !== course.id}
                  note={
                    course.shownByDefault
                      ? null
                      : course.ended
                        ? 'Ended'
                        : data.courseSelection === 'starred'
                          ? 'Not starred'
                          : null
                  }
                  onSelect={() => setCourseFilter(courseFilter === course.id ? null : course.id)}
                />
              ))}
            </div>
          )}
        </section>

        <div className="columns">
          <section className="panel">
            <div className="section-head">
              <h2>Coming up</h2>
              <span className="muted small">Next 14 days</span>
            </div>
            <DueList items={due} colorFor={colorFor} now={now} showCourse={courseFilter === null} />
          </section>

          <div className="stack">
            <section className="panel">
              <div className="section-head">
                <h2>Missing</h2>
              </div>
              <MissingList items={missing} colorFor={colorFor} showCourse={courseFilter === null} />
            </section>
            <section className="panel">
              <div className="section-head">
                <h2>Announcements</h2>
              </div>
              <AnnouncementList items={announcements} colorFor={colorFor} now={now} showCourse={courseFilter === null} />
            </section>
          </div>
        </div>
      </main>
    </div>
  )
}

function useNow(intervalMs: number): number {
  const [now, setNow] = useState(() => Date.now())
  useEffect(() => {
    const id = setInterval(() => setNow(Date.now()), intervalMs)
    return () => clearInterval(id)
  }, [intervalMs])
  return now
}

function Stat({ value, label, tone }: { value: number; label: string; tone?: 'accent' | 'danger' }) {
  return (
    <div className={`stat ${tone ?? ''}`}>
      <span className="stat-value">{value}</span>
      <span className="stat-label">{label}</span>
    </div>
  )
}

function CourseCard(props: {
  course: CourseSummary
  color: string
  selected: boolean
  dimmed: boolean
  /** Why the course is normally hidden, shown when you're viewing all courses. */
  note: string | null
  onSelect(): void
}) {
  const { course, color, selected, dimmed, note, onSelect } = props
  const weightedGroups = course.groups.filter((g) => (g.weight ?? 0) > 0)

  return (
    <div
      className={`course-card ${selected ? 'selected' : ''} ${dimmed ? 'dimmed' : ''}`}
      style={{ '--course': color } as CSSProperties}
      role="button"
      tabIndex={0}
      onClick={onSelect}
      onKeyDown={(e) => (e.key === 'Enter' || e.key === ' ') && (e.preventDefault(), onSelect())}
      aria-pressed={selected}
    >
      <div className="course-top">
        <div className="course-titles">
          <span className="course-code">
            {course.code && !course.name.includes(course.code) ? course.code : (course.term ?? course.code)}
            {note && <span className="course-note"> · {note}</span>}
          </span>
          <h3 title={course.name}>{course.name}</h3>
        </div>
        <button
          className="icon-btn"
          title="Open in Canvas"
          aria-label={`Open ${course.name} in Canvas`}
          onClick={(e) => {
            e.stopPropagation()
            openLink(course.url)
          }}
        >
          ↗
        </button>
      </div>

      <div className="grade-row">
        {course.score != null ? (
          <>
            <span className="grade-score">{formatScore(course.score)}</span>
            {course.grade && <span className="grade-letter">{course.grade}</span>}
          </>
        ) : (
          <span className="grade-none">{course.gradesHidden ? 'Grade hidden by instructor' : 'No grades yet'}</span>
        )}
      </div>

      <div className="weights">
        {course.weighted && weightedGroups.length > 0 ? (
          <>
            <div className="weight-bar" aria-hidden>
              {weightedGroups.map((g) => (
                <span key={g.name} style={{ flexGrow: g.weight ?? 0 }} title={`${g.name}: ${g.weight}%`} />
              ))}
            </div>
            <ul className="weight-list">
              {weightedGroups.map((g) => (
                <li key={g.name}>
                  <span className="weight-name">{g.name}</span>
                  <span className="weight-pct">
                    {g.weight}%{g.dropLowest > 0 && <em> · drops {g.dropLowest} lowest</em>}
                  </span>
                </li>
              ))}
            </ul>
          </>
        ) : (
          <p className="muted small">
            {course.groups.length > 0
              ? 'Points-based: no category weights in Canvas'
              : 'No grade categories set up in Canvas'}
          </p>
        )}
      </div>

      <div className="course-foot">
        <Chip tone={course.syllabus === 'none' ? 'muted' : 'ok'}>
          {course.syllabus === 'text' ? 'Syllabus page' : course.syllabus === 'file' ? 'Syllabus file' : 'No syllabus page'}
        </Chip>
        <span className="spacer" />
        <span className="foot-counts small">
          {course.dueThisWeek > 0 && <span title="Due in the next 7 days" aria-label={`${course.dueThisWeek} due in the next 7 days`}>
              {course.dueThisWeek} due
            </span>}
          {course.missingCount > 0 && <span className="danger-text">{course.missingCount} missing</span>}
        </span>
      </div>
    </div>
  )
}

type Tone = 'ok' | 'warn' | 'danger' | 'muted' | 'accent'

function Chip({ tone, children }: { tone: Tone; children: ReactNode }) {
  return <span className={`chip ${tone}`}>{children}</span>
}

const KIND_LABEL: Record<ItemKind, string> = {
  assignment: 'Assignment',
  quiz: 'Quiz',
  discussion: 'Discussion',
  page: 'Page',
  event: 'Event',
  note: 'To-do',
  peer_review: 'Peer review',
  other: 'Item'
}

function statusChip(item: DueItem, now: number): { label: string; tone: Tone } | null {
  const s = item.status
  if (s.excused) return { label: 'Excused', tone: 'muted' }
  if (s.graded) return { label: 'Graded', tone: 'ok' }
  if (s.submitted) return { label: s.late ? 'Submitted late' : 'Submitted', tone: 'ok' }
  if (s.markedDone) return { label: 'Done', tone: 'muted' }
  if (s.missing) return { label: 'Missing', tone: 'danger' }
  if (!isGradedWork(item)) return null
  const hoursLeft = (Date.parse(item.dueAt) - now) / 3_600_000
  if (hoursLeft < 0) return { label: 'Past due', tone: 'danger' }
  if (hoursLeft < 24) return { label: 'Due soon', tone: 'warn' }
  return null
}

function DueList(props: { items: DueItem[]; colorFor(id: number | null): string; now: number; showCourse: boolean }) {
  const { items, colorFor, now, showCourse } = props
  if (items.length === 0) return <p className="empty">Nothing due in the next two weeks.</p>

  const groups: Array<{ key: string; label: string; items: DueItem[] }> = []
  for (const item of items) {
    const key = dayKey(item.dueAt)
    const last = groups[groups.length - 1]
    if (last && last.key === key) last.items.push(item)
    else groups.push({ key, label: dayLabel(item.dueAt, new Date(now)), items: [item] })
  }

  return (
    <div className="due-list">
      {groups.map((group) => (
        <div key={group.key} className="day-group">
          <h4 className="day-label">{group.label}</h4>
          <ul>
            {group.items.map((item) => {
              const chip = statusChip(item, now)
              const points = formatPoints(item.points)
              return (
                <li key={item.id}>
                  <button
                    className={`row-item ${isOpen(item) ? '' : 'is-done'}`}
                    onClick={() => openLink(item.url)}
                    disabled={!item.url}
                  >
                    <span className="course-dot" style={{ background: colorFor(item.courseId) }} />
                    <span className="row-main">
                      <span className="row-title">{item.title}</span>
                      <span className="row-meta">
                        {KIND_LABEL[item.kind]}
                        {showCourse && <> · {item.courseName}</>}
                        {points && <> · {points}</>}
                      </span>
                    </span>
                    <span className="row-side">
                      {chip && <Chip tone={chip.tone}>{chip.label}</Chip>}
                      <span className="row-time">{timeLabel(item.dueAt)}</span>
                    </span>
                  </button>
                </li>
              )
            })}
          </ul>
        </div>
      ))}
    </div>
  )
}

function MissingList(props: { items: MissingItem[]; colorFor(id: number | null): string; showCourse: boolean }) {
  const { items, colorFor, showCourse } = props
  if (items.length === 0) return <p className="empty">Nothing missing. Nice.</p>
  return (
    <ul className="plain-list">
      {items.map((item) => {
        const points = formatPoints(item.points)
        return (
          <li key={item.id}>
            <button className="row-item" onClick={() => openLink(item.url)}>
              <span className="course-dot" style={{ background: colorFor(item.courseId) }} />
              <span className="row-main">
                <span className="row-title">{item.title}</span>
                <span className="row-meta">
                  {showCourse && <>{item.courseName} · </>}was due {shortDate(item.dueAt)}
                  {points && <> · {points}</>}
                </span>
              </span>
            </button>
          </li>
        )
      })}
    </ul>
  )
}

function AnnouncementList(props: {
  items: Announcement[]
  colorFor(id: number | null): string
  now: number
  showCourse: boolean
}) {
  const { items, colorFor, now, showCourse } = props
  if (items.length === 0) return <p className="empty">No announcements in the last two weeks.</p>
  return (
    <ul className="plain-list">
      {items.map((a) => (
        <li key={a.id}>
          <button className="row-item tall" onClick={() => openLink(a.url)}>
            <span className="course-dot" style={{ background: colorFor(a.courseId) }} />
            <span className="row-main">
              <span className="row-title">{a.title}</span>
              <span className="row-meta">
                {showCourse && a.courseName && <>{a.courseName} · </>}
                {a.author && <>{a.author} · </>}
                {relativeTime(a.postedAt, new Date(now))}
              </span>
              {a.snippet && <span className="row-snippet">{a.snippet}</span>}
            </span>
          </button>
        </li>
      ))}
    </ul>
  )
}
