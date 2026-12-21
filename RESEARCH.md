# Research: how Microsoft Project handles task input

Notes gathered December 2026 to guide improvements to Planner's task entry.
Items marked *(unconfirmed)* come from general knowledge of Project and were
not confirmed by the sources listed at the end.

## 1. The task sheet is a grid of cells

- Data is entered in a spreadsheet-style grid. You select a **cell**, not a
  text box, and move between cells with the arrow keys.
- Typing replaces what's in the selected cell. **F2** edits the cell in place.
- **Enter** saves and moves down a row, **Tab** moves one cell right, and
  **Esc** cancels an edit. *(unconfirmed)*
- There is always a blank row at the bottom, and typing a name into it
  creates a task. *(unconfirmed)*
- **Insert** adds a new task above the selected row. To insert between two
  tasks, you select the row *below* where the new task should go.

## 2. Outline: indenting and outdenting

- **Alt+Shift+→** indents the selected task and **Alt+Shift+←** outdents it.
- Tab does **not** indent in Project; it is kept for moving between cells.
- Summary tasks (groups) are formed by indenting the tasks below them.

## 3. Duration is typed with units

- You type the duration with a unit: `m` (minutes), `h` (hours), `d` (days),
  `w` (weeks), `mo` (months). For example `3d`, `2w`, `4h`, `1mo`.
- A duration of `0` makes the task a **milestone**.
- New auto-scheduled tasks get `1d?`. The `?` marks an **estimate**, and it
  only disappears when you type a duration yourself. A duration that Project
  calculates does not clear it.
- The `?` marks can be hidden in Project Options, and you can filter the view
  to show only tasks with estimated durations.

## 4. Predecessors have a short syntax

- A plain task number, such as `3`, means "starts when task 3 finishes",
  with no gap (a finish-to-start link).
- There are four link types:
  - `FS` (finish-to-start): starts when the other task finishes.
  - `SS` (start-to-start): starts when the other task starts.
  - `FF` (finish-to-finish): finishes when the other task finishes.
  - `SF` (start-to-finish): finishes when the other task starts.
- **Lag** (a gap) is a positive amount and **lead** (an overlap) is a negative
  one, for example `3FS+2d` or `4FF-1d`.
- Lag can also be a percentage of the other task's duration (`+20%`) or
  elapsed time that ignores the working calendar (`2ed`).
- Several predecessors are separated with commas (or the list separator for
  your region).
- **Ctrl+F2** links the selected tasks in a chain (finish-to-start, no gap).
  **Ctrl+Shift+F2** unlinks them.
- Double-clicking a link line on the chart opens a dialog to change or remove
  that link.

## 5. Dates are typed, and typing one pins the task

- Start and Finish dates are typed as text. There are no stepper controls.
- Typing a Start date on an auto-scheduled task pins it to "start no earlier
  than" that date. An icon in the **Indicators** column shows that the task
  is pinned. *(unconfirmed)*
- The Indicators column also shows icons for notes, completed tasks and
  similar states. *(unconfirmed)*

## 6. Task details and progress

- Double-clicking a row, or pressing **Shift+F2**, opens the **Task
  Information** dialog. It has tabs for General, Predecessors, Resources,
  Advanced (constraints) and Notes.
- With View ▸ Details turned on, a **Task Form** appears below the chart for
  editing the selected task.
- Progress is a **% Complete** value from 0 to 100. The Task tab has quick
  buttons for 0%, 25%, 50%, 75% and 100%.
- A summary task's % Complete is calculated from its subtasks, weighted by
  their duration.
- On the chart, progress is drawn as a thin dark line through the middle of
  the task's bar.

## 7. Using the mouse on the chart *(unconfirmed)*

- Drag a bar to move the task. This pins its start date.
- Drag a bar's right edge to change its duration.
- Drag from one bar to another to link the two tasks.
- Drag inside a bar from its left end to set % Complete.

## Decision: keyboard mapping

Planner follows Microsoft Project: **Tab / Shift-Tab move between fields in
every column, including Task name**, and never indent. Indenting a task into a
group is a deliberate act that justifies a modifier key. Planner uses the Mac
outliner convention, **⌘] to indent and ⌘[ to outdent**, rather than Project's
Windows keys (Alt+Shift+→/←). The literal Mac translation, ⌥⇧→/⌥⇧←, would clash
with selecting text by word while a field is being edited.

## Where Planner falls short (as of this research)

- **No cell grid.** The table is a set of separate text boxes and date
  steppers. You have to click into each one, and the arrow keys only work in
  the name column.
- **No units on durations.** Effort is a bare number of days, with no `w`,
  `h` or `?` estimate.
- **Only plain predecessors.** Planner accepts row numbers but has no SS, FF
  or SF links and no lag.
- **No blank row** for typing new tasks, no Insert key, and no Task
  Information panel (notes are stored but there is nowhere to edit them).
- **Pinned start dates aren't shown.** A typed start acts as "start no earlier
  than", but nothing on screen says the task is pinned.

## Proposed improvements, in priority order

1. **Cell grid:** arrow keys between cells, type to replace, F2 or
   double-click to edit, Enter saves and moves down, Tab moves right in
   every column, Esc cancels, and a blank row at the
   bottom for new tasks.
2. **Dates typed as text:** accept entries like `23/12`, `23 Dec`, `mon`
   and `+3d`. Show an indicator when a start is pinned, and unpin it when the
   cell is cleared.
3. **Duration with units:** `3d`, `2w`, `4h`, `0` for a milestone and `?`
   for an estimate.
4. **Project-style predecessors:** `3`, `3FS+2d`, `5SS`, `4FF-1d`, plus ⌘L to
   link the selected tasks in a chain.
5. **Task Information panel** on double-click or ⇧F2, with notes,
   predecessors, a pinned start and % Complete.
6. **Chart mouse actions:** drag from one bar to another to link them, and
   drag inside a bar to set % Complete.

## Sources

- [Keyboard shortcuts for Project](https://support.microsoft.com/en-us/topic/7a4dc22b-ceb8-4a97-ac6f-6f9eaf36414a)
- [Project shortcuts (Microsoft Project blog)](https://learn.microsoft.com/en-us/archive/blogs/project/project-shortcuts)
- [Add new tasks](https://support.microsoft.com/en-us/project/add-new-tasks)
- [Change a task duration](https://support.microsoft.com/en-us/project/change-a-task-duration)
- [Duration (task field)](https://support.microsoft.com/en-us/project/duration-task-field)
- [Estimated (task field)](https://support.microsoft.com/en-us/project/estimated-task-field)
- [Milestone (task field)](https://support.microsoft.com/en-us/project/milestone-task-field)
- [Predecessors (task field)](https://support.microsoft.com/en-us/project/predecessors-task-field)
- [Link tasks in a project](https://support.microsoft.com/en-us/project/link-tasks-in-a-project)
- [Track percent complete for tasks](https://support.microsoft.com/en-us/project/track-percent-complete-for-tasks)
