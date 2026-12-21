import SwiftUI
import AppKit
import PDFKit

/// Print layout sizes, in points before any scaling to the page.
private enum P {
    static let rowH: CGFloat = 16
    static let titleH: CGFloat = 30
    static let headerH: CGFloat = 26
    static let numW: CGFloat = 24
    static let nameW: CGFloat = 170
    static let dateW: CGFloat = 48
    static let effortW: CGFloat = 34
    static let pctW: CGFloat = 32
    static let depsW: CGFloat = 46
    static let ownerW: CGFloat = 64
    static func tableW(_ columns: [Column]) -> CGFloat { numW + nameW + columns.reduce(0) { $0 + width($1) } }
    static func width(_ c: Column) -> CGFloat {
        switch c {
        case .start, .end: dateW
        case .effort: effortW
        case .percentComplete: pctW
        case .dependencies: depsW
        case .owner: ownerW
        }
    }
}

/// Prints a plan: renders it as paginated PDF pages and hands them to the
/// standard print panel (which offers preview and Save as PDF).
@MainActor
enum PlanPrinter {
    static func print(plan: Plan, title: String) {
        let info = NSPrintInfo.shared
        let data = pdf(plan: plan, title: title, info: info)
        guard let doc = PDFDocument(data: data),
              let op = doc.printOperation(for: info, scalingMode: .pageScaleDownToFit, autoRotate: true)
        else { return }
        op.jobTitle = title
        op.showsPrintPanel = true
        op.showsProgressPanel = true
        if let window = NSApp.keyWindow {
            op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            op.run()
        }
    }

    static func pdf(plan: Plan, title: String, info: NSPrintInfo) -> Data {
        let schedule = plan.computeSchedule()
        let rows = plan.visibleIndices().map { RowInfo(index: $0, task: plan.tasks[$0], isGroup: plan.isGroup($0)) }

        let paper = info.paperSize
        let margin = CGPoint(x: info.leftMargin, y: info.topMargin)
        let content = CGSize(width: paper.width - info.leftMargin - info.rightMargin,
                             height: paper.height - info.topMargin - info.bottomMargin)

        // Timeline: the plan's own span, whole weeks, fitted to the page width.
        let starts = schedule.items.values.map(\.start), ends = schedule.items.values.map(\.end)
        let first = (starts.min() ?? .today).mondayOnOrBefore
        let last = ends.max() ?? Day.today
        // One spare week on the right so the last bars' labels fit.
        let days = max(7, Int((Double(last.ordinal - first.ordinal + 1) / 7).rounded(.up)) * 7 + 7)
        let dayWidth = min(18, max(3, (content.width - P.tableW(plan.columns)) / CGFloat(days)))
        let metrics = GanttMetrics(origin: first, days: days, dayWidth: dayWidth, projectWeekStart: first)

        let designW = P.tableW(plan.columns) + metrics.width
        let scale = min(1, content.width / designW)
        let designH = content.height / scale
        let perPage = max(1, Int((designH - P.titleH - P.headerH - 4) / P.rowH))
        let pages = stride(from: 0, to: max(rows.count, 1), by: perPage).map {
            Array(rows[$0..<min($0 + perPage, rows.count)])
        }

        let subtitle: String = {
            guard let s = starts.min(), let e = ends.max() else { return "No tasks" }
            return "\(s.medium) – \(e.medium) · Working: \(plan.calendar.weekdaySummary) · Printed \(Day.today.medium)"
        }()

        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: paper)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { return Data() }

        for (n, pageRows) in pages.enumerated() {
            let page = PrintPage(title: title, subtitle: subtitle, page: n + 1, pageCount: pages.count,
                                 rows: pageRows, plan: plan, schedule: schedule, metrics: metrics,
                                 size: CGSize(width: designW, height: designH))
                .environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: page)
            renderer.proposedSize = ProposedViewSize(width: designW, height: designH)
            ctx.beginPDFPage(nil)
            renderer.render { size, draw in
                ctx.saveGState()
                ctx.translateBy(x: margin.x, y: paper.height - margin.y - size.height * scale)
                ctx.scaleBy(x: scale, y: scale)
                draw(ctx)
                ctx.restoreGState()
            }
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return data as Data
    }
}

// MARK: - Page

private struct PrintPage: View {
    let title: String
    let subtitle: String
    let page: Int
    let pageCount: Int
    let rows: [RowInfo]
    let plan: Plan
    let schedule: ScheduleResult
    let metrics: GanttMetrics
    let size: CGSize

    var body: some View {
        let bodyH = CGFloat(rows.count) * P.rowH
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).font(.system(size: 14, weight: .bold))
                Text(subtitle).font(.system(size: 8)).foregroundStyle(.secondary)
                Spacer()
                Text("Page \(page) of \(pageCount)").font(.system(size: 8)).foregroundStyle(.secondary)
            }
            .frame(height: P.titleH, alignment: .top)

            HStack(spacing: 0) {
                PrintTableHeader(columns: plan.columns)
                PrintTimeline(metrics: metrics, calendar: plan.calendar)
                    .frame(width: metrics.width, height: P.headerH)
            }
            .frame(height: P.headerH)
            .overlay(alignment: .bottom) { Rectangle().fill(.black.opacity(0.4)).frame(height: 0.75) }

            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        PrintTableRow(row: row, sched: schedule[row.id], depsText: plan.dependencyText(for: row.task), columns: plan.columns)
                    }
                }
                .frame(width: P.tableW(plan.columns), alignment: .top)
                .overlay(alignment: .trailing) { Rectangle().fill(.black.opacity(0.3)).frame(width: 0.75) }

                ZStack(alignment: .topLeading) {
                    GanttBackground(metrics: metrics, calendar: plan.calendar)
                    PrintBars(rows: rows, plan: plan, schedule: schedule, metrics: metrics)
                    DependencyArrows(rows: rows, plan: plan, schedule: schedule, metrics: metrics, rowHeight: P.rowH)
                }
                .frame(width: metrics.width, height: bodyH)
                .clipped()
            }
            Spacer(minLength: 0)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(Color.white)
    }
}

private struct PrintTableHeader: View {
    let columns: [Column]

    var body: some View {
        HStack(spacing: 0) {
            Text("#").frame(width: P.numW - 4, alignment: .trailing).padding(.trailing, 4)
            Text("Task").frame(width: P.nameW, alignment: .leading)
            ForEach(columns) { c in
                switch c {
                case .start, .end: Text(c.title).frame(width: P.width(c), alignment: .leading)
                case .effort: Text("Effort").frame(width: P.width(c) - 4, alignment: .trailing).padding(.trailing, 4)
                case .percentComplete: Text("Done").frame(width: P.width(c) - 4, alignment: .trailing).padding(.trailing, 4)
                case .dependencies: Text("Pred.").frame(width: P.width(c) - 4, alignment: .leading).padding(.leading, 4)
                case .owner: Text("Owner").frame(width: P.width(c) - 4, alignment: .leading).padding(.leading, 4)
                }
            }
        }
        .font(.system(size: 7.5, weight: .semibold))
        .foregroundStyle(.secondary)
        .frame(width: P.tableW(columns), height: P.headerH, alignment: .bottomLeading)
        .padding(.bottom, 3)
    }
}

private struct PrintTableRow: View {
    let row: RowInfo
    let sched: TaskSchedule?
    let depsText: String
    let columns: [Column]

    var body: some View {
        let weight: Font.Weight = row.isGroup ? .semibold : .regular
        HStack(spacing: 0) {
            Text("\(row.index + 1)").foregroundStyle(.secondary)
                .frame(width: P.numW - 4, alignment: .trailing).padding(.trailing, 4)
            Text(row.task.name.isEmpty ? "—" : row.task.name).fontWeight(weight).lineLimit(1)
                .padding(.leading, CGFloat(row.task.level) * 10)
                .frame(width: P.nameW, alignment: .leading)
            ForEach(columns) { c in
                switch c {
                case .start: Text(sched?.start.short ?? "").frame(width: P.width(c), alignment: .leading)
                case .end: Text(sched?.end.short ?? "").frame(width: P.width(c), alignment: .leading)
                case .effort:
                    Text((sched?.effort ?? 0).formatted(.number.precision(.fractionLength(0...1))))
                        .frame(width: P.width(c) - 4, alignment: .trailing).padding(.trailing, 4)
                case .percentComplete:
                    Text("\(Int(((sched?.progress ?? 0) * 100).rounded()))%")
                        .frame(width: P.width(c) - 4, alignment: .trailing).padding(.trailing, 4)
                case .dependencies:
                    Text(depsText).lineLimit(1).frame(width: P.width(c) - 4, alignment: .leading).padding(.leading, 4)
                case .owner:
                    Text(row.task.owner).lineLimit(1).frame(width: P.width(c) - 4, alignment: .leading).padding(.leading, 4)
                }
            }
        }
        .font(.system(size: 7.5).monospacedDigit())
        .frame(width: P.tableW(columns), height: P.rowH)
        .overlay(alignment: .bottom) { Rectangle().fill(.black.opacity(0.08)).frame(height: 0.5) }
    }
}

private struct PrintTimeline: View {
    let metrics: GanttMetrics
    let calendar: WorkCalendar

    var body: some View {
        Canvas { ctx, size in
            let dw = metrics.dayWidth
            let mid = size.height / 2
            // Top: months. Bottom: week numbers (or day numbers when there is room).
            for i in 0..<metrics.days {
                let day = metrics.origin.adding(i)
                guard day.dayOfMonth == 1 || i == 0 else { continue }
                let x = CGFloat(i) * dw
                ctx.fill(Path(CGRect(x: x, y: 0, width: 0.5, height: mid)), with: .color(.black.opacity(0.35)))
                let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate(i == 0 || day.components.month == 1 ? "MMM yyyy" : "MMM")
                ctx.draw(Text(f.string(from: day.date)).font(.system(size: 7, weight: .semibold)).foregroundStyle(.black.opacity(0.75)),
                         at: CGPoint(x: x + 2, y: mid / 2 + 1), anchor: .leading)
            }
            var d = 0
            while d < metrics.days {
                let x = CGFloat(d) * dw
                ctx.fill(Path(CGRect(x: x, y: mid, width: 0.5, height: mid)), with: .color(.black.opacity(0.25)))
                if dw < 11 {
                    let n = d / 7 + 1
                    ctx.draw(Text(dw * 7 >= 18 ? "W\(n)" : "\(n)").font(.system(size: 6)).foregroundStyle(.black.opacity(0.55)),
                             at: CGPoint(x: x + 2, y: mid + mid / 2), anchor: .leading)
                }
                d += 7
            }
            for i in 0..<metrics.days {
                let day = metrics.origin.adding(i)
                let x = CGFloat(i) * dw
                if !calendar.isWorkday(day) {
                    ctx.fill(Path(CGRect(x: x, y: mid, width: dw, height: mid)), with: .color(.black.opacity(0.05)))
                }
                if dw >= 11 {
                    ctx.draw(Text("\(day.dayOfMonth)").font(.system(size: 6).monospacedDigit()).foregroundStyle(.black.opacity(0.55)),
                             at: CGPoint(x: x + dw / 2, y: mid + mid / 2), anchor: .center)
                }
            }
        }
    }
}

private struct PrintBars: View {
    let rows: [RowInfo]
    let plan: Plan
    let schedule: ScheduleResult
    let metrics: GanttMetrics

    var body: some View {
        Canvas { ctx, size in
            let h = P.rowH
            let today = Day.today
            for (r, row) in rows.enumerated() {
                let y = CGFloat(r) * h
                ctx.fill(Path(CGRect(x: 0, y: y + h - 0.5, width: size.width, height: 0.5)), with: .color(.black.opacity(0.06)))
                guard let s = schedule[row.id] else { continue }
                let x = metrics.startX(s)
                let w = max(metrics.endX(s) - x, 2)
                let overdue = s.progress < 1 && s.end < today
                let bar = CGRect(x: x, y: y + (h - 9) / 2, width: w, height: 9)
                if s.isGroup {
                    ctx.fill(GroupBarShape().path(in: bar), with: .color(.black.opacity(0.75)))
                    if s.progress > 0 {
                        ctx.fill(Path(CGRect(x: x, y: bar.minY, width: w * s.progress, height: bar.height * 0.55)),
                                 with: .color(Color(red: 0.2, green: 0.45, blue: 0.9)))
                    }
                } else if s.isMilestone {
                    ctx.fill(Diamond().path(in: CGRect(x: x - 4.5, y: y + (h - 9) / 2, width: 9, height: 9)),
                             with: .color(overdue ? .red : .orange))
                } else {
                    ctx.fill(Path(roundedRect: bar, cornerRadius: 2.5),
                             with: .color(overdue ? Color(red: 0.85, green: 0.25, blue: 0.25) : Color(red: 0.3, green: 0.55, blue: 0.95)))
                    if s.progress > 0 {
                        ctx.fill(Path(CGRect(x: x, y: bar.midY - 1.25, width: w * s.progress, height: 2.5)),
                                 with: .color(.black.opacity(0.6)))
                    }
                }
                let lx = s.isMilestone ? x + 7 : x + w + 3
                ctx.draw(Text(plan.barLabel(row.task)).font(.system(size: 7, weight: s.isGroup ? .semibold : .regular))
                            .foregroundStyle(.black.opacity(0.7)),
                         at: CGPoint(x: lx, y: y + h / 2), anchor: .leading)
            }
        }
    }
}
