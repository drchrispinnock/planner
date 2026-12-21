import Foundation

// MARK: - Day

/// A calendar day with no time-zone baggage: days since 1970-01-01.
struct Day: Hashable, Comparable, Codable {
    var ordinal: Int

    private static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    init(ordinal: Int) { self.ordinal = ordinal }

    init(year: Int, month: Int, day: Int) {
        let d = Day.utc.date(from: DateComponents(year: year, month: month, day: day))!
        ordinal = Int((d.timeIntervalSince1970 / 86400).rounded(.down))
    }

    /// From a local date (as returned by a DatePicker).
    init(date: Date) {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year!, month: c.month!, day: c.day!)
    }

    static var today: Day { Day(date: Date()) }

    var components: DateComponents {
        Day.utc.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(ordinal) * 86400))
    }

    /// Local midnight, for display and DatePickers.
    var date: Date { Calendar.current.date(from: components)! }

    var dayOfMonth: Int { components.day ?? 1 }

    /// Monday = 0 … Sunday = 6.
    var weekdayIndex: Int { ((ordinal + 3) % 7 + 7) % 7 }
    var isWeekend: Bool { weekdayIndex >= 5 }
    var mondayOnOrBefore: Day { adding(-weekdayIndex) }

    func adding(_ n: Int) -> Day { Day(ordinal: ordinal + n) }

    static func < (a: Day, b: Day) -> Bool { a.ordinal < b.ordinal }

    init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        let parts = s.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date \(s)"))
        }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    func encode(to encoder: Encoder) throws {
        let c = components
        var container = encoder.singleValueContainer()
        try container.encode(String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!))
    }

    static let shortFormatter: DateFormatter = {
        let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("d MMM"); return f
    }()
    static let mediumFormatter: DateFormatter = {
        let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("d MMM yyyy"); return f
    }()
    var short: String { Day.shortFormatter.string(from: date) }
    var medium: String { Day.mediumFormatter.string(from: date) }
}

// MARK: - Task & Plan

struct PlanTask: Identifiable, Hashable, Codable {
    var id: UUID = UUID()
    var name: String = ""
    /// Outline depth. A task is a group when the next task is deeper.
    var level: Int = 0
    /// Start for a task with no predecessors. For a task with predecessors it
    /// only counts when `pinned` ("start no earlier than", as in Microsoft Project).
    var start: Day = .today
    /// The user chose this start date (typed it or dragged the bar).
    var pinned: Bool = false
    /// Effort in working days. 0 = milestone.
    var effort: Double = 1
    var dependencies: [UUID] = []
    var collapsed: Bool = false
    var notes: String = ""
    /// 0…100, like Microsoft Project's % Complete.
    var percentComplete: Double = 0
    /// Who is doing the task (free text).
    var owner: String = ""
}

extension PlanTask {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        level = try c.decodeIfPresent(Int.self, forKey: .level) ?? 0
        start = try c.decodeIfPresent(Day.self, forKey: .start) ?? .today
        effort = try c.decodeIfPresent(Double.self, forKey: .effort) ?? 1
        dependencies = try c.decodeIfPresent([UUID].self, forKey: .dependencies) ?? []
        collapsed = try c.decodeIfPresent(Bool.self, forKey: .collapsed) ?? false
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        percentComplete = min(100, max(0, try c.decodeIfPresent(Double.self, forKey: .percentComplete) ?? 0))
        owner = try c.decodeIfPresent(String.self, forKey: .owner) ?? ""
    }
}

/// Optional table columns. "#" and the task name are always shown.
enum Column: String, CaseIterable, Identifiable, Codable {
    case start, end, effort, percentComplete, dependencies, owner

    var id: Self { self }

    var title: String {
        switch self {
        case .start: "Start"
        case .end: "End"
        case .effort: "Effort"
        case .percentComplete: "% Done"
        case .dependencies: "Depends on"
        case .owner: "Owner"
        }
    }

    static let defaults: [Column] = [.start, .end, .effort, .percentComplete, .dependencies]
}

/// A moment in working time: a day plus how much of that working day has passed (0…1).
struct WorkPoint: Hashable, Comparable {
    var day: Day
    var frac: Double

    static func < (a: WorkPoint, b: WorkPoint) -> Bool {
        a.day != b.day ? a.day < b.day : a.frac < b.frac - 1e-9
    }
}

struct TaskSchedule: Hashable {
    var start: Day
    var end: Day          // inclusive: the day the task finishes on
    /// Share of the start day already used before this task begins (0…1).
    var startFrac: Double = 0
    /// Share of the end day used by the time this task finishes (0…1].
    var endFrac: Double = 1
    var effort: Double
    var isGroup: Bool
    var isMilestone: Bool
    var pushedByDependency: Bool
    /// Has predecessors but is held to a chosen start date.
    var pinned: Bool = false
    /// When this task's predecessors (and its groups' predecessors) let it start.
    var dependencyFinish: WorkPoint? = nil
    /// 0…1. Leaves: % complete. Groups: effort-weighted roll-up of their children.
    var progress: Double = 0

    var startPoint: WorkPoint { WorkPoint(day: start, frac: startFrac) }
    var endPoint: WorkPoint { WorkPoint(day: end, frac: endFrac) }
}

struct ScheduleResult {
    var items: [UUID: TaskSchedule] = [:]
    var cycles: Set<UUID> = []
    subscript(id: UUID) -> TaskSchedule? { items[id] }
}

/// A dated override of the weekly pattern: a day off, or an extra working day. Inclusive range.
struct CalendarException: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String = ""
    var start: Day
    var end: Day
    var working: Bool = false
}

extension CalendarException {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        start = try c.decode(Day.self, forKey: .start)
        end = try c.decodeIfPresent(Day.self, forKey: .end) ?? start
        working = try c.decodeIfPresent(Bool.self, forKey: .working) ?? false
    }
}

/// Resolved working calendar: which days count as working time.
struct WorkCalendar {
    let weekdays: Set<Int>            // Mon = 0 … Sun = 6
    let overrides: [Int: Bool]        // ordinal -> working?
    let names: [Int: String]

    static let weekdayNames = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    init(weekdays: [Int], exceptions: [CalendarException]) {
        self.weekdays = Set(weekdays)
        var o: [Int: Bool] = [:], n: [Int: String] = [:]
        for e in exceptions {
            let a = min(e.start, e.end), b = max(e.start, e.end)
            guard b.ordinal - a.ordinal < 3660 else { continue }
            for x in a.ordinal...b.ordinal {
                o[x] = e.working
                n[x] = e.name
            }
        }
        overrides = o
        names = n
    }

    func isRegularWorkday(_ d: Day) -> Bool { weekdays.isEmpty || weekdays.contains(d.weekdayIndex) }

    func isWorkday(_ d: Day) -> Bool { overrides[d.ordinal] ?? isRegularWorkday(d) }

    /// nil if the day follows the weekly pattern.
    func exception(on d: Day) -> (working: Bool, name: String)? {
        overrides[d.ordinal].map { ($0, names[d.ordinal] ?? "") }
    }

    func nextWorkday(onOrAfter d: Day) -> Day {
        var x = d, n = 0
        while !isWorkday(x) && n < 3660 { x = x.adding(1); n += 1 }
        return x
    }

    /// Moves forward `n` working days from a working day.
    func addWorkdays(_ d: Day, _ n: Int) -> Day {
        var x = d, left = n, guardCount = 0
        while left > 0 && guardCount < 36600 {
            x = x.adding(1)
            guardCount += 1
            if isWorkday(x) { left -= 1 }
        }
        return x
    }

    /// The earliest working moment at or after p (end of a day rolls to the next working morning).
    func normalize(_ p: WorkPoint) -> WorkPoint {
        var d = p.day, f = p.frac
        if f >= 1 - 1e-9 { d = d.adding(1); f = 0 }
        if !isWorkday(d) { d = nextWorkday(onOrAfter: d); f = 0 }
        return WorkPoint(day: d, frac: f)
    }

    /// Where work of `effort` working days, starting at p, finishes. frac is in (0, 1].
    func finish(from p: WorkPoint, effort: Double) -> WorkPoint {
        guard effort > 0 else { return p }
        var d = p.day, f = p.frac, remaining = effort, n = 0
        while f + remaining > 1 + 1e-9 && n < 36600 {
            remaining -= 1 - f
            d = addWorkdays(d, 1)
            f = 0
            n += 1
        }
        return WorkPoint(day: d, frac: f + remaining)
    }

    /// Working days from a through b, inclusive.
    func workdays(from a: Day, through b: Day) -> Int {
        guard b >= a else { return 0 }
        var n = 0
        for o in a.ordinal...b.ordinal where isWorkday(Day(ordinal: o)) { n += 1 }
        return n
    }

    var weekdaySummary: String {
        let w = weekdays.sorted()
        if w.isEmpty || w == Array(0...6) { return "Every day" }
        if w == Array(0...4) { return "Mon–Fri" }
        if w == Array(0...5) { return "Mon–Sat" }
        return w.map { WorkCalendar.weekdayNames[$0] }.joined(separator: ", ")
    }
}

struct Plan: Codable {
    /// 3: tasks have `pinned`. Older files are migrated on open.
    var version: Int = 3
    var tasks: [PlanTask] = []
    /// Mon = 0 … Sun = 6.
    var workingWeekdays: [Int] = [0, 1, 2, 3, 4]
    var exceptions: [CalendarException] = []
    /// Columns shown in the table and printout, in display order.
    var columns: [Column] = Column.defaults

    private enum CodingKeys: String, CodingKey {
        case version, tasks, workingWeekdays, exceptions, skipWeekends, columns
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let fileVersion = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        version = 3
        tasks = try c.decodeIfPresent([PlanTask].self, forKey: .tasks) ?? []
        if let w = try c.decodeIfPresent([Int].self, forKey: .workingWeekdays) {
            workingWeekdays = w
        } else {
            // Version 1 files had a single "skip weekends" switch.
            let skip = try c.decodeIfPresent(Bool.self, forKey: .skipWeekends) ?? true
            workingWeekdays = skip ? [0, 1, 2, 3, 4] : Array(0...6)
        }
        exceptions = try c.decodeIfPresent([CalendarException].self, forKey: .exceptions) ?? []
        if let names = try c.decodeIfPresent([String].self, forKey: .columns) {
            columns = names.compactMap(Column.init(rawValue:))   // ignore columns this version doesn't know
        }
        if fileVersion < 3 { pinStartDatesThatHoldTasks() }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version)
        try c.encode(tasks, forKey: .tasks)
        try c.encode(workingWeekdays.sorted(), forKey: .workingWeekdays)
        try c.encode(exceptions, forKey: .exceptions)
        try c.encode(columns, forKey: .columns)
    }

    func shows(_ column: Column) -> Bool { columns.contains(column) }

    /// Show or hide a column, keeping the standard order.
    mutating func setColumn(_ column: Column, visible: Bool) {
        var set = Set(columns)
        if visible { set.insert(column) } else { set.remove(column) }
        columns = Column.allCases.filter(set.contains)
    }

    mutating func setOwner(_ id: UUID, text: String) {
        guard let i = index(of: id) else { return }
        tasks[i].owner = text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Text beside a task's bar: its name, plus the owner when the Owner column is shown
    /// (as Microsoft Project shows resource names next to bars).
    func barLabel(_ t: PlanTask) -> String {
        guard shows(.owner), !t.owner.isEmpty else { return t.name }
        return t.name.isEmpty ? t.owner : "\(t.name)  ·  \(t.owner)"
    }

    /// Everyone named as an owner, for suggestions.
    var owners: [String] {
        Array(Set(tasks.map(\.owner).filter { !$0.isEmpty })).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// Older files always treated a task's start date as "start no earlier than".
    /// Keep their schedule unchanged: pin exactly the tasks whose start date
    /// holds them later than their predecessors would.
    private mutating func pinStartDatesThatHoldTasks() {
        for k in tasks.indices { tasks[k].pinned = true }
        let sched = computeSchedule()
        for k in tasks.indices {
            guard let s = sched[tasks[k].id], let df = s.dependencyFinish else {
                tasks[k].pinned = false
                continue
            }
            let cal = calendar
            tasks[k].pinned = cal.normalize(df) < cal.normalize(WorkPoint(day: tasks[k].start, frac: 0))
        }
    }

    var calendar: WorkCalendar { WorkCalendar(weekdays: workingWeekdays, exceptions: exceptions) }

    // MARK: Calendar editing

    mutating func toggleWeekday(_ i: Int) {
        if let k = workingWeekdays.firstIndex(of: i) {
            guard workingWeekdays.count > 1 else { return }   // keep at least one working weekday
            workingWeekdays.remove(at: k)
        } else {
            workingWeekdays.append(i)
            workingWeekdays.sort()
        }
    }

    mutating func addException(working: Bool, on day: Day) -> UUID {
        let e = CalendarException(name: "", start: day, end: day, working: working)
        exceptions.append(e)
        return e.id
    }

    /// Marks a single day as working (true), off (false), or back to the weekly pattern (nil).
    mutating func setDay(_ day: Day, working: Bool?) {
        exceptions.removeAll { $0.start == day && $0.end == day }
        guard let working else { return }
        let cal = calendar
        if cal.isWorkday(day) != working {
            exceptions.append(CalendarException(name: "", start: day, end: day, working: working))
        }
    }


    // MARK: Outline structure

    func index(of id: UUID) -> Int? { tasks.firstIndex { $0.id == id } }

    func isGroup(_ i: Int) -> Bool { i + 1 < tasks.count && tasks[i + 1].level > tasks[i].level }

    /// Exclusive end index of task i's subtree.
    func subtreeEnd(_ i: Int) -> Int {
        var j = i + 1
        while j < tasks.count && tasks[j].level > tasks[i].level { j += 1 }
        return j
    }

    func parentIndex(_ i: Int) -> Int? {
        var j = i - 1
        while j >= 0 {
            if tasks[j].level < tasks[i].level { return j }
            j -= 1
        }
        return nil
    }

    func visibleIndices() -> [Int] {
        var out: [Int] = []
        var i = 0
        while i < tasks.count {
            out.append(i)
            i = (tasks[i].collapsed && isGroup(i)) ? subtreeEnd(i) : i + 1
        }
        return out
    }

    func dependencyText(for task: PlanTask) -> String {
        task.dependencies.compactMap { index(of: $0).map { String($0 + 1) } }.joined(separator: ", ")
    }

    // MARK: Scheduling

    func computeSchedule() -> ScheduleResult {
        var s = Scheduler(plan: self)
        for i in tasks.indices { _ = s.schedule(i) }
        return ScheduleResult(items: s.result, cycles: s.cycles)
    }

    // MARK: Editing

    mutating func addTask(after id: UUID?, schedule: ScheduleResult) -> UUID {
        var t = PlanTask(name: "", level: 0, start: calendar.nextWorkday(onOrAfter: .today), effort: 1)
        var at = tasks.count
        if let id, let i = index(of: id) {
            if isGroup(i) && !tasks[i].collapsed {
                at = i + 1
                t.level = tasks[i].level + 1
            } else {
                // Next line at the same indent, assumed to follow on from this task.
                at = subtreeEnd(i)
                t.level = tasks[i].level
                t.dependencies = [id]
                t.owner = tasks[i].owner
            }
            if let s = schedule[id] { t.start = s.start }
        } else if let last = tasks.last, let s = schedule[last.id] {
            t.start = s.start
        }
        tasks.insert(t, at: at)
        return t.id
    }

    /// Moves a task (with its subtree) before or after a target row.
    /// "After" an expanded group means: first task inside it.
    mutating func move(_ id: UUID, to target: UUID, after: Bool) {
        guard id != target, let i = index(of: id), let t = index(of: target) else { return }
        let end = subtreeEnd(i)
        if t > i && t < end { return }   // can't drop into its own subtree
        var block = Array(tasks[i..<end])
        tasks.removeSubrange(i..<end)
        guard let t2 = index(of: target) else { tasks.insert(contentsOf: block, at: i); return }
        let insertAt: Int, level: Int
        if after {
            if isGroup(t2) && !tasks[t2].collapsed {
                insertAt = t2 + 1; level = tasks[t2].level + 1
            } else {
                insertAt = subtreeEnd(t2); level = tasks[t2].level
            }
        } else {
            insertAt = t2; level = tasks[t2].level
        }
        let delta = level - block[0].level
        for k in block.indices { block[k].level += delta }
        tasks.insert(contentsOf: block, at: insertAt)
    }

    mutating func moveToEnd(_ id: UUID) {
        guard let i = index(of: id) else { return }
        let end = subtreeEnd(i)
        var block = Array(tasks[i..<end])
        tasks.removeSubrange(i..<end)
        let delta = -block[0].level
        for k in block.indices { block[k].level += delta }
        tasks.append(contentsOf: block)
    }

    /// Inserts a new, unlinked task directly above a row, at that row's indent
    /// (like Microsoft Project's Insert key). With no row, inserts at the top.
    mutating func insertTask(before id: UUID?, schedule: ScheduleResult) -> UUID {
        var t = PlanTask(name: "", level: 0, start: calendar.nextWorkday(onOrAfter: .today), effort: 1)
        var at = 0
        if let id, let i = index(of: id) {
            at = i
            t.level = tasks[i].level
            if let s = schedule[id] { t.start = s.start }
        }
        tasks.insert(t, at: at)
        return t.id
    }

    /// Deletes a task and its subtree. Returns the id that should be selected next.
    mutating func delete(_ id: UUID) -> UUID? {
        guard let i = index(of: id) else { return nil }
        let end = subtreeEnd(i)
        let removed = Set(tasks[i..<end].map(\.id))
        tasks.removeSubrange(i..<end)
        for k in tasks.indices { tasks[k].dependencies.removeAll { removed.contains($0) } }
        if i < tasks.count { return tasks[i].id }
        return tasks.last?.id
    }

    mutating func indent(_ id: UUID) {
        guard let i = index(of: id), i > 0, tasks[i - 1].level >= tasks[i].level else { return }
        let end = subtreeEnd(i)
        for k in i..<end { tasks[k].level += 1 }
        if let p = parentIndex(i) { tasks[p].collapsed = false }
    }

    /// Outdents a task (with its subtree) so it becomes the next sibling of its parent.
    mutating func outdent(_ id: UUID) {
        guard let i = index(of: id), tasks[i].level > 0, let p = parentIndex(i) else { return }
        let end = subtreeEnd(i)
        let parentEnd = subtreeEnd(p)
        var block = Array(tasks[i..<end])
        for k in block.indices { block[k].level -= 1 }
        tasks.removeSubrange(i..<end)
        tasks.insert(contentsOf: block, at: parentEnd - block.count)
    }

    mutating func moveUp(_ id: UUID) {
        guard let i = index(of: id) else { return }
        let level = tasks[i].level
        var j = i - 1
        while j >= 0 && tasks[j].level > level { j -= 1 }
        guard j >= 0, tasks[j].level == level else { return }
        let end = subtreeEnd(i)
        let block = Array(tasks[i..<end])
        tasks.removeSubrange(i..<end)
        tasks.insert(contentsOf: block, at: j)
    }

    mutating func moveDown(_ id: UUID) {
        guard let i = index(of: id) else { return }
        let next = subtreeEnd(i)
        guard next < tasks.count, tasks[next].level == tasks[i].level else { return }
        let nextEnd = subtreeEnd(next)
        let block = Array(tasks[next..<nextEnd])
        tasks.removeSubrange(next..<nextEnd)
        tasks.insert(contentsOf: block, at: i)
    }

    /// Sets % complete (0…100). For a group, sets every task inside it.
    mutating func setPercentComplete(_ id: UUID, _ pct: Double) {
        guard let i = index(of: id) else { return }
        let v = min(100, max(0, pct))
        for k in i..<subtreeEnd(i) { tasks[k].percentComplete = v }
    }

    mutating func setPercentComplete(_ id: UUID, text: String) {
        let cleaned = text.filter { "0123456789.".contains($0) }
        guard let v = Double(cleaned) else { return }
        setPercentComplete(id, v)
    }

    mutating func toggleCollapsed(_ id: UUID) {
        guard let i = index(of: id) else { return }
        tasks[i].collapsed.toggle()
    }

    mutating func setAllCollapsed(_ collapsed: Bool) {
        for i in tasks.indices where isGroup(i) { tasks[i].collapsed = collapsed }
    }

    mutating func setStart(_ id: UUID, _ day: Day) {
        guard let i = index(of: id), !isGroup(i) else { return }
        tasks[i].start = day
        tasks[i].pinned = true
    }

    mutating func unpin(_ id: UUID) {
        guard let i = index(of: id) else { return }
        tasks[i].pinned = false
    }

    mutating func setEnd(_ id: UUID, _ end: Day, schedule: ScheduleResult) {
        guard let i = index(of: id), !isGroup(i), let s = schedule[id] else { return }
        let v = Double(calendar.workdays(from: s.start, through: end)) - s.startFrac
        tasks[i].effort = v > 0 ? v : 1 - s.startFrac
    }

    mutating func setEffort(_ id: UUID, text: String) {
        guard let i = index(of: id), !isGroup(i) else { return }
        let cleaned = text.filter { "0123456789.".contains($0) }
        guard let v = Double(cleaned), v >= 0 else { return }
        tasks[i].effort = v
    }

    mutating func setDependencies(_ id: UUID, text: String) {
        guard let i = index(of: id) else { return }
        let rows = text.split { !$0.isNumber }.compactMap { Int($0) }
        var ids: [UUID] = []
        for r in rows where r >= 1 && r <= tasks.count {
            let d = tasks[r - 1].id
            if d != id && !ids.contains(d) { ids.append(d) }
        }
        tasks[i].dependencies = ids
    }
}

// MARK: - Scheduler

private struct Scheduler {
    let plan: Plan
    let cal: WorkCalendar
    let indexByID: [UUID: Int]
    var result: [UUID: TaskSchedule] = [:]
    var cycles: Set<UUID> = []
    private var visiting: Set<UUID> = []

    init(plan: Plan) {
        self.plan = plan
        self.cal = plan.calendar
        var m: [UUID: Int] = [:]
        for (i, t) in plan.tasks.enumerated() { m[t.id] = i }
        indexByID = m
    }

    mutating func schedule(_ i: Int) -> TaskSchedule? {
        let t = plan.tasks[i]
        if let r = result[t.id] { return r }
        if visiting.contains(t.id) { cycles.insert(t.id); return nil }
        visiting.insert(t.id)
        defer { visiting.remove(t.id) }

        let r: TaskSchedule
        if plan.isGroup(i) {
            var start: WorkPoint?, end: WorkPoint?, effort = 0.0
            var doneEffort = 0.0, count = 0.0, doneCount = 0.0
            let end_ = plan.subtreeEnd(i)
            for j in (i + 1)..<end_ where plan.tasks[j].level == t.level + 1 {
                guard let c = schedule(j) else { continue }
                start = min(start ?? c.startPoint, c.startPoint)
                end = max(end ?? c.endPoint, c.endPoint)
                effort += c.effort
                doneEffort += c.effort * c.progress
                count += 1
                doneCount += c.progress
            }
            let s = start ?? WorkPoint(day: t.start, frac: 0)
            let e = end ?? s
            let progress = effort > 0 ? doneEffort / effort : (count > 0 ? doneCount / count : 0)
            r = TaskSchedule(start: s.day, end: e.day, startFrac: s.frac, endFrac: e.frac,
                             effort: effort, isGroup: true, isMilestone: false,
                             pushedByDependency: false, progress: progress)
        } else {
            // Work is tracked in parts of a day, so short tasks share a day
            // (two ½-day tasks fit in one day, as in Microsoft Project).
            // With predecessors, a task follows them; its own start date only
            // counts when pinned (and then as "start no earlier than").
            var earliest = WorkPoint(day: t.start, frac: 0)
            var pushed = false
            let df = dependencyFinish(i)
            if let df {
                if !t.pinned { earliest = df } else if earliest < df { earliest = df; pushed = true }
            }
            let s = cal.normalize(earliest)
            let milestone = t.effort <= 0
            let e = cal.finish(from: s, effort: max(0, t.effort))
            r = TaskSchedule(start: s.day, end: e.day, startFrac: s.frac, endFrac: milestone ? s.frac : e.frac,
                             effort: max(0, t.effort), isGroup: false, isMilestone: milestone,
                             pushedByDependency: pushed, pinned: t.pinned && df != nil,
                             dependencyFinish: df,
                             progress: t.percentComplete / 100)
        }
        result[t.id] = r
        return r
    }

    /// The earliest moment task i may start given its own and its ancestors' dependencies.
    mutating func dependencyFinish(_ i: Int) -> WorkPoint? {
        var latest: WorkPoint?
        var k: Int? = i
        while let idx = k {
            for d in plan.tasks[idx].dependencies {
                guard let j = indexByID[d], let s = schedule(j) else { continue }
                let after = s.isMilestone ? s.startPoint : s.endPoint
                latest = max(latest ?? after, after)
            }
            k = plan.parentIndex(idx)
        }
        return latest
    }
}
