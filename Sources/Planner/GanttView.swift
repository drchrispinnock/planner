import SwiftUI
import AppKit

struct GanttMetrics {
    let origin: Day            // first day drawn (a Monday)
    let days: Int
    let dayWidth: CGFloat
    let projectWeekStart: Day  // Monday of the earliest task: week 1

    init(origin: Day, days: Int, dayWidth: CGFloat, projectWeekStart: Day) {
        self.origin = origin
        self.days = days
        self.dayWidth = dayWidth
        self.projectWeekStart = projectWeekStart
    }

    init(schedule: ScheduleResult, dayWidth: CGFloat) {
        let today = Day.today
        let first = schedule.items.values.map(\.start).min() ?? today
        let last = schedule.items.values.map(\.end).max() ?? today
        projectWeekStart = first.mondayOnOrBefore
        origin = projectWeekStart.adding(-7)
        let end = max(last, projectWeekStart.adding(12 * 7)).adding(14)
        days = Int((Double(end.ordinal - origin.ordinal) / 7).rounded(.up)) * 7
        self.dayWidth = dayWidth
    }

    var width: CGFloat { CGFloat(days) * dayWidth }
    func x(_ d: Day) -> CGFloat { CGFloat(d.ordinal - origin.ordinal) * dayWidth }
    /// Where a task starts / finishes, including part days.
    func startX(_ s: TaskSchedule) -> CGFloat { x(s.start) + CGFloat(s.startFrac) * dayWidth }
    func endX(_ s: TaskSchedule) -> CGFloat { x(s.end) + CGFloat(s.endFrac) * dayWidth }
}

// MARK: - Grid: frozen table on the left, chart on the right

struct PlanGridView: View {
    let plan: Plan
    let schedule: ScheduleResult
    let dayWidth: CGFloat
    let selection: UUID?
    let focusRequest: UUID?
    let actions: RowActions

    @State private var pinned: CGPoint = .zero
    @State private var dragging: UUID?
    @State private var drop: DropSpot?
    @State private var viewport: CGSize = .zero

    var body: some View {
        let rows = plan.visibleIndices().map { RowInfo(index: $0, task: plan.tasks[$0], isGroup: plan.isGroup($0)) }
        let metrics = GanttMetrics(schedule: schedule, dayWidth: dayWidth)
        let tableW = Dim.tableWidth(plan.columns)
        let owners = plan.shows(.owner) ? plan.owners : []
        let contentW = max(tableW + metrics.width, viewport.width)
        let bodyH = max(CGFloat(rows.count + 4) * Dim.rowHeight, viewport.height - Dim.headerHeight)
        let background = Color(nsColor: .textBackgroundColor)
        let headerBackground = Color(nsColor: .windowBackgroundColor)

        ScrollView([.horizontal, .vertical]) {
            ZStack(alignment: .topLeading) {
                GanttBody(rows: rows, plan: plan, schedule: schedule, metrics: metrics,
                          selection: selection, actions: actions)
                    .frame(width: metrics.width, height: bodyH, alignment: .topLeading)
                    .offset(x: tableW, y: Dim.headerHeight)

                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        TaskTableRow(
                            row: row,
                            sched: schedule[row.id],
                            depsText: plan.dependencyText(for: row.task),
                            columns: plan.columns,
                            ownerSuggestions: owners,
                            isSelected: selection == row.id,
                            wantsFocus: focusRequest == row.id,
                            actions: actions,
                            dragging: $dragging,
                            drop: $drop
                        )
                    }
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { NSApp.keyWindow?.makeFirstResponder(nil) }
                        .overlay(alignment: .top) {
                            if let d = drop, d.id == nil { DropLine(level: 0) }
                        }
                        .onDrop(of: [.text], delegate: RowDropDelegate(target: nil, dragging: $dragging, drop: $drop) { moved, _ in
                            actions.plan.wrappedValue.moveToEnd(moved)
                            actions.select(moved)
                        })
                }
                .frame(width: tableW, height: bodyH, alignment: .top)
                .background(background)
                .overlay(alignment: .trailing) { Rectangle().fill(.separator).frame(width: 1) }
                .offset(x: pinned.x, y: Dim.headerHeight)

                GanttHeader(metrics: metrics, plan: plan, actions: actions)
                    .frame(width: metrics.width, height: Dim.headerHeight)
                    .background(headerBackground)
                    .offset(x: tableW, y: pinned.y)

                TableHeader(columns: plan.columns,
                            setColumn: { actions.plan.wrappedValue.setColumn($0, visible: $1) },
                            openSettings: actions.openColumns)
                    .background(headerBackground)
                    .overlay(alignment: .trailing) { Rectangle().fill(.separator).frame(width: 1) }
                    .offset(x: pinned.x, y: pinned.y)

                Rectangle().fill(.separator)
                    .frame(width: contentW, height: 1)
                    .offset(x: 0, y: pinned.y + Dim.headerHeight - 1)
            }
            .frame(width: contentW, height: Dim.headerHeight + bodyH, alignment: .topLeading)
        }
        .background(background)
        .onScrollGeometryChange(for: ScrollGeometry.self, of: { $0 }) { _, g in
            pinned = CGPoint(x: g.contentOffset.x + g.contentInsets.leading,
                             y: g.contentOffset.y + g.contentInsets.top)
            viewport = g.containerSize
        }
    }
}

// MARK: - Header

struct GanttHeader: View {
    let metrics: GanttMetrics
    let plan: Plan
    let actions: RowActions

    @State private var hoverDay: Day?

    var body: some View {
        let cal = plan.calendar
        canvas(cal)
            .onContinuousHover { phase in
                if case .active(let p) = phase {
                    hoverDay = metrics.origin.adding(Int((p.x / metrics.dayWidth).rounded(.down)))
                }
            }
            .contextMenu { menu(cal) }
            .help(hoverDay.flatMap { cal.exception(on: $0) }.map { ex in
                (ex.name.isEmpty ? "" : ex.name + " — ") + (ex.working ? "extra working day" : "day off")
            } ?? "Right-click a day to mark it as a day off or working day")
    }

    @ViewBuilder
    private func menu(_ cal: WorkCalendar) -> some View {
        if let d = hoverDay {
            let title = Day.mediumFormatter.string(from: d.date)
            if let ex = cal.exception(on: d) {
                Text("\(title): \(ex.name.isEmpty ? "" : ex.name + " — ")\(ex.working ? "extra working day" : "day off")")
            } else {
                Text("\(title): \(cal.isWorkday(d) ? "working day" : "not a working day")")
            }
            Divider()
            if cal.isWorkday(d) {
                Button("Mark as Day Off") { actions.plan.wrappedValue.setDay(d, working: false) }
            } else {
                Button("Mark as Working Day") { actions.plan.wrappedValue.setDay(d, working: true) }
            }
            if plan.exceptions.contains(where: { $0.start == d && $0.end == d }) {
                Button("Reset to Normal Pattern") { actions.plan.wrappedValue.setDay(d, working: nil) }
            }
            Divider()
        }
        Button("Edit Calendar…") { actions.openCalendar() }
    }

    private func canvas(_ cal: WorkCalendar) -> some View {
        Canvas { ctx, size in
            let dw = metrics.dayWidth
            let mid = size.height / 2
            let today = Day.today

            var d = 0
            while d < metrics.days {
                let day = metrics.origin.adding(d)
                let x = CGFloat(d) * dw
                ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(.primary.opacity(0.15)))
                let weekOffset = day.ordinal - metrics.projectWeekStart.ordinal
                let n = Int((Double(weekOffset) / 7).rounded(.down)) + 1
                var label = day.short
                if n >= 1 { label = dw * 7 >= 80 ? "Week \(n) · \(label)" : (dw * 7 >= 40 ? "W\(n)" : "\(n)") }
                ctx.draw(Text(label).font(.system(size: 11, weight: n >= 1 ? .semibold : .regular)).foregroundStyle(.secondary),
                         at: CGPoint(x: x + 5, y: mid / 2 + 2), anchor: .leading)
                d += 7
            }

            for i in 0..<metrics.days {
                let day = metrics.origin.adding(i)
                let x = CGFloat(i) * dw
                if let shade = dayShade(day, cal) {
                    ctx.fill(Path(CGRect(x: x, y: mid, width: dw, height: mid)), with: .color(shade))
                }
                if day == today {
                    ctx.fill(Path(roundedRect: CGRect(x: x + 1, y: mid + 3, width: max(dw - 2, 2), height: mid - 6), cornerRadius: 4),
                             with: .color(.red))
                }
                if dw >= 15 {
                    let color: Color = day == today ? .white : (cal.isWorkday(day) ? .secondary : .secondary.opacity(0.55))
                    ctx.draw(Text("\(day.dayOfMonth)").font(.system(size: 10).monospacedDigit()).foregroundStyle(color),
                             at: CGPoint(x: x + dw / 2, y: mid + mid / 2), anchor: .center)
                } else if day.weekdayIndex == 0 {
                    ctx.draw(Text("\(day.dayOfMonth)").font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary),
                             at: CGPoint(x: x + 3, y: mid + mid / 2), anchor: .leading)
                }
            }
            ctx.fill(Path(CGRect(x: 0, y: mid, width: size.width, height: 0.5)), with: .color(.primary.opacity(0.1)))
        }
    }
}

// MARK: - Body

struct GanttBody: View {
    let rows: [RowInfo]
    let plan: Plan
    let schedule: ScheduleResult
    let metrics: GanttMetrics
    let selection: UUID?
    let actions: RowActions

    var body: some View {
        ZStack(alignment: .topLeading) {
            GanttBackground(metrics: metrics, calendar: plan.calendar)
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    GanttRow(row: row, sched: schedule[row.id], metrics: metrics,
                             isSelected: selection == row.id, actions: actions, plan: plan)
                }
            }
            DependencyArrows(rows: rows, plan: plan, schedule: schedule, metrics: metrics)
                .allowsHitTesting(false)
        }
    }
}

/// Shading for a day in the chart: regular non-working, day off (exception), or extra working day.
func dayShade(_ day: Day, _ cal: WorkCalendar) -> Color? {
    if let ex = cal.exception(on: day) {
        return ex.working ? (cal.isRegularWorkday(day) ? nil : Color.green.opacity(0.08)) : Color.orange.opacity(0.16)
    }
    return cal.isRegularWorkday(day) ? nil : Color.primary.opacity(0.045)
}

struct GanttBackground: View {
    let metrics: GanttMetrics
    let calendar: WorkCalendar

    var body: some View {
        Canvas { ctx, size in
            let dw = metrics.dayWidth
            let today = Day.today
            for i in 0..<metrics.days {
                let day = metrics.origin.adding(i)
                let x = CGFloat(i) * dw
                if let shade = dayShade(day, calendar) {
                    ctx.fill(Path(CGRect(x: x, y: 0, width: dw, height: size.height)), with: .color(shade))
                }
                if day.weekdayIndex == 0 {
                    ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(.primary.opacity(0.1)))
                }
                if day == today {
                    ctx.fill(Path(CGRect(x: x + dw / 2 - 0.75, y: 0, width: 1.5, height: size.height)), with: .color(.red.opacity(0.7)))
                }
            }
        }
    }
}

struct GanttRow: View {
    let row: RowInfo
    let sched: TaskSchedule?
    let metrics: GanttMetrics
    let isSelected: Bool
    let actions: RowActions
    let plan: Plan

    @State private var dragDX: CGFloat = 0
    @State private var resizeDX: CGFloat = 0

    private let barHeight: CGFloat = 14

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
                .overlay(alignment: .bottom) { Rectangle().fill(.separator.opacity(0.35)).frame(height: 0.5) }
                .frame(width: metrics.width, height: Dim.rowHeight)
                .contentShape(Rectangle())
                .onTapGesture { actions.select(row.id) }

            if let s = sched {
                let x = metrics.startX(s)
                let w = max(metrics.endX(s) - x, 3)
                if s.isGroup {
                    Rectangle()
                        .fill(Color.primary.opacity(0.75))
                        .overlay(alignment: .leading) {
                            Rectangle().fill(Color.accentColor).frame(width: w * s.progress)
                        }
                        .mask(GroupBarShape())
                        .frame(width: w, height: 12)
                        .offset(x: x, y: (Dim.rowHeight - 12) / 2)
                    label(x: x + w + 6, bold: true)
                } else if s.isMilestone {
                    Diamond()
                        .fill(s.progress < 1 && s.end < Day.today ? Color.red : Color.orange)
                        .overlay {
                            if s.progress >= 1 {
                                Image(systemName: "checkmark").font(.system(size: 7, weight: .black)).foregroundStyle(.white)
                            }
                        }
                        .frame(width: 13, height: 13)
                        .offset(x: x - 6.5 + dragDX, y: (Dim.rowHeight - 13) / 2)
                        .gesture(moveGesture(s))
                        .onTapGesture { actions.select(row.id) }
                    label(x: x + 10 + dragDX, bold: false)
                } else {
                    taskBar(width: max(w + resizeDX, metrics.dayWidth * 0.5), color: barColor(s), progress: s.progress)
                        .gesture(moveGesture(s))
                        .offset(x: x + dragDX, y: (Dim.rowHeight - barHeight) / 2)
                    label(x: x + w + resizeDX + dragDX + 6, bold: false)
                }
            }
        }
        .frame(width: metrics.width, height: Dim.rowHeight, alignment: .topLeading)
    }

    /// Past its end date and not 100%: red. Otherwise the accent colour.
    private func barColor(_ s: TaskSchedule) -> Color {
        if s.progress < 1 && s.end < Day.today { return .red }
        return .accentColor
    }

    private func taskBar(width: CGFloat, color: Color, progress: Double) -> some View {
        ZStack(alignment: .trailing) {
            RoundedRectangle(cornerRadius: 4)
                .fill(color.gradient)
                .overlay(alignment: .leading) {
                    // Progress line through the middle of the bar, as in Microsoft Project.
                    Rectangle()
                        .fill(Color.black.opacity(0.55))
                        .frame(width: width * progress, height: 4)
                }
                .clipShape(RoundedRectangle(cornerRadius: 4))
            Rectangle()
                .fill(Color.white.opacity(0.001))
                .frame(width: 8)
                .onHover { inside in inside ? NSCursor.resizeLeftRight.push() : NSCursor.pop() }
                .gesture(resizeGesture)
        }
        .frame(width: width, height: barHeight)
        .help("\(row.task.name) — drag to move, drag right edge to change effort")
        .onTapGesture { actions.select(row.id) }
    }

    private func label(x: CGFloat, bold: Bool) -> some View {
        Text(plan.barLabel(row.task))
            .font(.caption.weight(bold ? .semibold : .regular))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
            .offset(x: x, y: (Dim.rowHeight - 15) / 2)
            .allowsHitTesting(false)
    }

    private func moveGesture(_ s: TaskSchedule) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { v in dragDX = v.translation.width }
            .onEnded { v in
                let days = Int((v.translation.width / metrics.dayWidth).rounded())
                dragDX = 0
                actions.select(row.id)
                guard days != 0 else { return }
                actions.plan.wrappedValue.setStart(row.id, s.start.adding(days))
            }
    }

    private var resizeGesture: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { v in resizeDX = v.translation.width }
            .onEnded { v in
                let days = Int((v.translation.width / metrics.dayWidth).rounded())
                resizeDX = 0
                guard days != 0, let s = sched else { return }
                let p = actions.plan.wrappedValue
                actions.plan.wrappedValue.setEnd(row.id, s.end.adding(days), schedule: p.computeSchedule())
            }
    }
}

struct DependencyArrows: View {
    let rows: [RowInfo]
    let plan: Plan
    let schedule: ScheduleResult
    let metrics: GanttMetrics
    var rowHeight: CGFloat = Dim.rowHeight

    var body: some View {
        Canvas { ctx, _ in
            // Map every task to the visible row that shows it (hidden tasks → their collapsed group).
            var rowOf: [UUID: Int] = [:]
            for (r, row) in rows.enumerated() {
                let end = plan.subtreeEnd(row.index)
                rowOf[row.id] = r
                if row.task.collapsed {
                    for k in row.index..<end { rowOf[plan.tasks[k].id] = r }
                }
            }
            let color = Color.secondary.opacity(0.8)
            let h = rowHeight
            for (r, row) in rows.enumerated() {
                guard let succ = schedule[row.id] else { continue }
                for dep in row.task.dependencies {
                    guard let pr = rowOf[dep], pr != r, let pred = schedule[dep] else { continue }
                    let x1 = pred.isMilestone ? metrics.startX(pred) + 6 : metrics.endX(pred)
                    let y1 = CGFloat(pr) * h + h / 2
                    let x2 = succ.isMilestone ? metrics.startX(succ) - 7 : metrics.startX(succ)
                    let y2 = CGFloat(r) * h + h / 2
                    var p = Path()
                    p.move(to: CGPoint(x: x1, y: y1))
                    let elbow = x1 + 6
                    if x2 - 4 >= elbow {
                        p.addLine(to: CGPoint(x: elbow, y: y1))
                        p.addLine(to: CGPoint(x: elbow, y: y2))
                        p.addLine(to: CGPoint(x: x2 - 1, y: y2))
                    } else {
                        let midY = y2 + (y2 > y1 ? -h / 2 : h / 2)
                        p.addLine(to: CGPoint(x: elbow, y: y1))
                        p.addLine(to: CGPoint(x: elbow, y: midY))
                        p.addLine(to: CGPoint(x: x2 - 8, y: midY))
                        p.addLine(to: CGPoint(x: x2 - 8, y: y2))
                        p.addLine(to: CGPoint(x: x2 - 1, y: y2))
                    }
                    ctx.stroke(p, with: .color(color), lineWidth: 1)
                    var head = Path()
                    head.move(to: CGPoint(x: x2, y: y2))
                    head.addLine(to: CGPoint(x: x2 - 5, y: y2 - 3.5))
                    head.addLine(to: CGPoint(x: x2 - 5, y: y2 + 3.5))
                    head.closeSubpath()
                    ctx.fill(head, with: .color(color))
                }
            }
        }
    }
}

// MARK: - Shapes

struct GroupBarShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let barH = r.height * 0.55
        let tip = min(6, r.width / 2)
        p.addRect(CGRect(x: r.minX, y: r.minY, width: r.width, height: barH))
        p.move(to: CGPoint(x: r.minX, y: r.minY + barH))
        p.addLine(to: CGPoint(x: r.minX + tip, y: r.minY + barH))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        p.move(to: CGPoint(x: r.maxX, y: r.minY + barH))
        p.addLine(to: CGPoint(x: r.maxX - tip, y: r.minY + barH))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

struct Diamond: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.midY))
        p.closeSubpath()
        return p
    }
}
