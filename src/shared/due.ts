// What counts as "due this week". The dashboard builder (main process) uses it for each
// course's count and the UI uses it for the top stat, so the two always agree.

import type { DueItem, ItemKind } from './types'

const GRADED_KINDS: ReadonlySet<ItemKind> = new Set(['assignment', 'quiz', 'discussion'])

/** Still needs doing: not submitted, graded, excused or marked done. */
export const isOpen = (item: DueItem): boolean =>
  !item.status.submitted && !item.status.excused && !item.status.markedDone && !item.status.graded

/** Assignments, quizzes and discussions: work you hand in. Events, pages, peer reviews and to-dos aren't. */
export const isGradedWork = (item: DueItem): boolean => GRADED_KINDS.has(item.kind)

/** Midnight at the start of today. */
export function dayStart(now: Date | number): number {
  const start = new Date(now)
  start.setHours(0, 0, 0, 0)
  return start.getTime()
}

/** Midnight at the end of the 7th day, counting today as day 1. */
export function weekEnd(now: Date | number): number {
  const end = new Date(dayStart(now))
  end.setDate(end.getDate() + 7)
  return end.getTime()
}

/**
 * Open graded work due from the start of today to the end of day 7, so anything past due earlier
 * today counts, but not work from before today (for example, with the app left open overnight).
 */
export function isDueThisWeek(item: DueItem, now: Date | number): boolean {
  const due = Date.parse(item.dueAt)
  return isOpen(item) && isGradedWork(item) && due >= dayStart(now) && due < weekEnd(now)
}

/**
 * Whether an item belongs in "Coming up": anything due from the start of today, plus open graded
 * work from earlier days. A fresh sync starts at today, but with the app left open overnight the
 * list still has earlier days. Finished work from then is left out, and so is anything that isn't
 * graded work (events, to-dos, peer reviews). Work still to hand in stays, marked Past due, because
 * the Missing list is from before it was due.
 */
export function isComingUp(item: DueItem, now: Date | number): boolean {
  return Date.parse(item.dueAt) >= dayStart(now) || (isOpen(item) && isGradedWork(item))
}
