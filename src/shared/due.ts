// What counts as "due this week". The dashboard builder (main process) uses it for each
// course's count and the UI uses it for the top stat, so the two always agree.

import type { DueItem, ItemKind } from './types'

const GRADED_KINDS: ReadonlySet<ItemKind> = new Set(['assignment', 'quiz', 'discussion'])

/** Still needs doing: not submitted, graded, excused or marked done. */
export const isOpen = (item: DueItem): boolean =>
  !item.status.submitted && !item.status.excused && !item.status.markedDone && !item.status.graded

/** Assignments, quizzes and discussions: work you hand in. Events, pages, peer reviews and to-dos aren't. */
export const isGradedWork = (item: DueItem): boolean => GRADED_KINDS.has(item.kind)

/** Midnight at the end of the 7th day, counting today as day 1. */
export function weekEnd(now: Date | number): number {
  const end = new Date(now)
  end.setHours(0, 0, 0, 0)
  end.setDate(end.getDate() + 7)
  return end.getTime()
}

/** Open graded work due before the end of the next 7 days (including anything past due today). */
export const isDueThisWeek = (item: DueItem, now: Date | number): boolean =>
  isOpen(item) && isGradedWork(item) && Date.parse(item.dueAt) < weekEnd(now)
