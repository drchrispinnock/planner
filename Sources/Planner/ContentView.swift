import SwiftUI
import AppKit

enum Dim {
    static let rowHeight: CGFloat = 26
    static let headerHeight: CGFloat = 44
    static let numW: CGFloat = 36
    static let pctW: CGFloat = 58
    static let nameW: CGFloat = 230
    static let dateW: CGFloat = 112
    static let effortW: CGFloat = 58
    static let depsW: CGFloat = 86
    static let ownerW: CGFloat = 110
    static let indent: CGFloat = 16
    static func tableWidth(_ columns: [Column]) -> CGFloat {
        numW + nameW + columns.reduce(0) { $0 + $1.width }
    }
}

extension Column {
    var width: CGFloat {
        switch self {
        case .start, .end: Dim.dateW
        case .effort: Dim.effortW
        case .percentComplete: Dim.pctW
        case .dependencies: Dim.depsW
        case .owner: Dim.ownerW
        }
    }
}

/// A row as displayed: a visible task plus derived info.
struct RowInfo: Identifiable {
    let index: Int
    let task: PlanTask
    let isGroup: Bool
    var id: UUID { task.id }
}

/// What rows need to change the plan. Built by ContentView.
struct RowActions {
    var plan: Binding<Plan>
    var select: (UUID) -> Void
    var focus: (UUID?) -> Void
    var indent: (UUID) -> Void
    var outdent: (UUID) -> Void
    var addAfter: (UUID) -> Void
    var insertBefore: (UUID) -> Void
    var delete: (UUID) -> Void
    var focusNeighbour: (UUID, _ up: Bool) -> Void
    var openCalendar: () -> Void
    var openColumns: () -> Void

    func nameBinding(_ id: UUID) -> Binding<String> {
        Binding(
            get: { plan.wrappedValue.index(of: id).map { plan.wrappedValue.tasks[$0].name } ?? "" },
            set: { v in if let i = plan.wrappedValue.index(of: id) { plan.wrappedValue.tasks[i].name = v } }
        )
    }
}

extension ProjectSettingsView.Tab: Identifiable {
    var id: Self { self }
}

struct ContentView: View {
    @Binding var document: PlanDocument
    var fileURL: URL? = nil
    @State private var selection: UUID?
    @State private var focusRequest: UUID?
    @State private var settingsTab: ProjectSettingsView.Tab?
    @AppStorage("dayWidth") private var dayWidth: Double = 18

    var body: some View {
        let plan = document.plan
        let schedule = plan.computeSchedule()
        VStack(spacing: 0) {
            PlanGridView(
                plan: plan,
                schedule: schedule,
                dayWidth: CGFloat(dayWidth),
                selection: selection,
                focusRequest: focusRequest,
                actions: rowActions
            )
            Divider()
            StatusBar(plan: plan, schedule: schedule)
        }
        .overlay {
            if plan.tasks.isEmpty {
                ContentUnavailableView {
                    Label("No Tasks Yet", systemImage: "chart.bar.doc.horizontal")
                } description: {
                    Text("Add a task, then press Return to add the next one. ⌘] indents a task into a group.")
                } actions: {
                    Button("Add First Task") { addTask(after: nil) }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .frame(minWidth: 900, minHeight: 360)
        .toolbar { toolbar }
        .focusedSceneValue(\.planActions, menuActions)
        .sheet(item: $settingsTab) { tab in
            ProjectSettingsView(plan: $document.plan, tab: tab)
        }
    }

    // MARK: Actions

    private var rowActions: RowActions {
        RowActions(
            plan: $document.plan,
            select: { selection = $0 },
            focus: { focusRequest = $0 },
            indent: { indent($0) },
            outdent: { outdent($0) },
            addAfter: { addTask(after: $0) },
            insertBefore: { insertTask(before: $0) },
            delete: { id in selection = id; deleteSelected() },
            focusNeighbour: { id, up in
                let vis = document.plan.visibleIndices().map { document.plan.tasks[$0].id }
                guard let k = vis.firstIndex(of: id) else { return }
                let n = up ? k - 1 : k + 1
                if vis.indices.contains(n) { focusRequest = vis[n] }
            },
            openCalendar: { settingsTab = .calendar },
            openColumns: { settingsTab = .columns }
        )
    }

    private var menuActions: PlanActions {
        PlanActions(
            add: { addTask(after: selection) },
            insert: { insertTask(before: selection) },
            print: printPlan,
            delete: deleteSelected,
            indent: { if let s = selection { indent(s) } },
            outdent: { if let s = selection { outdent(s) } },
            moveUp: { if let s = selection { document.plan.moveUp(s); focusRequest = s } },
            moveDown: { if let s = selection { document.plan.moveDown(s); focusRequest = s } },
            setProgress: { pct in
                if let s = selection { document.plan.setPercentComplete(s, pct) }
            },
            settings: { settingsTab = .calendar },
            collapseAll: { document.plan.setAllCollapsed(true) },
            expandAll: { document.plan.setAllCollapsed(false) },
            hasSelection: selection != nil
        )
    }

    private func addTask(after id: UUID?) {
        let sched = document.plan.computeSchedule()
        let new = document.plan.addTask(after: id, schedule: sched)
        selection = new
        focusRequest = new
    }

    private func insertTask(before id: UUID?) {
        let sched = document.plan.computeSchedule()
        let new = document.plan.insertTask(before: id, schedule: sched)
        selection = new
        focusRequest = new
    }

    private func printPlan() {
        PlanPrinter.print(plan: document.plan, title: title)
    }

    private var title: String {
        fileURL?.deletingPathExtension().lastPathComponent ?? "Untitled Plan"
    }

    private func deleteSelected() {
        guard let s = selection else { return }
        NSApp.keyWindow?.makeFirstResponder(nil)
        selection = document.plan.delete(s)
    }

    private func indent(_ id: UUID) {
        document.plan.indent(id)
        selection = id
        focusRequest = id
    }

    private func outdent(_ id: UUID) {
        document.plan.outdent(id)
        selection = id
        focusRequest = id
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            Button { insertTask(before: selection) } label: {
                Label("Insert Task", systemImage: "text.line.first.and.arrowtriangle.forward")
            }
            .help("Insert a task above the selected one (⇧⌘↩)")
            Button { addTask(after: selection) } label: { Label("Add Task", systemImage: "plus") }
                .help("Add a task below the selected one (⌘↩)")
            Button(action: deleteSelected) { Label("Delete", systemImage: "trash") }
                .help("Delete task and its subtasks (⌘⌫)")
                .disabled(selection == nil)
        }
        ToolbarItemGroup {
            Button { menuActions.outdent() } label: { Label("Outdent", systemImage: "decrease.indent") }
                .help("Outdent (⌘[)")
                .disabled(selection == nil)
            Button { menuActions.indent() } label: { Label("Indent", systemImage: "increase.indent") }
                .help("Indent into group (⌘])")
                .disabled(selection == nil)
            Button { menuActions.moveUp() } label: { Label("Move Up", systemImage: "arrow.up") }
                .help("Move up (⌥⌘↑)")
                .disabled(selection == nil)
            Button { menuActions.moveDown() } label: { Label("Move Down", systemImage: "arrow.down") }
                .help("Move down (⌥⌘↓)")
                .disabled(selection == nil)
        }
        ToolbarItemGroup {
            Button { settingsTab = .calendar } label: {
                Label("Project Settings", systemImage: "gearshape")
            }
            .help("Project settings: working days, holidays and which fields to show (⌥⌘,)")
            HStack(spacing: 4) {
                Image(systemName: "minus.magnifyingglass").foregroundStyle(.secondary)
                Slider(value: $dayWidth, in: 6...44).frame(width: 110)
                Image(systemName: "plus.magnifyingglass").foregroundStyle(.secondary)
            }
            .help("Zoom the chart")
        }
    }
}

// MARK: - Status bar

struct StatusBar: View {
    let plan: Plan
    let schedule: ScheduleResult

    var body: some View {
        let leaves = plan.tasks.indices.filter { !plan.isGroup($0) }
        let effort = leaves.reduce(0.0) { $0 + max(0, plan.tasks[$1].effort) }
        let starts = schedule.items.values.map(\.start)
        let ends = schedule.items.values.map(\.end)
        HStack(spacing: 6) {
            Text("\(leaves.count) task\(leaves.count == 1 ? "" : "s")")
            Text("·")
            Text("\(effort.formatted()) days effort")
            if effort > 0 {
                let doneEffort = leaves.reduce(0.0) { $0 + max(0, plan.tasks[$1].effort) * plan.tasks[$1].percentComplete / 100 }
                Text("·")
                Text("\(Int((doneEffort / effort * 100).rounded()))% complete")
            }
            if let s = starts.min(), let e = ends.max() {
                Text("·")
                let weeks = Int((Double(e.ordinal - s.ordinal + 1) / 7).rounded(.up))
                Text("\(s.medium) – \(e.medium)  (\(weeks) week\(weeks == 1 ? "" : "s"))")
            }
            Spacer()
            Text("Working: \(plan.calendar.weekdaySummary)\(plan.exceptions.isEmpty ? "" : " + \(plan.exceptions.count) exception\(plan.exceptions.count == 1 ? "" : "s")")")
            if !schedule.cycles.isEmpty {
                Label("Circular dependency", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
    }
}

// MARK: - Table side

struct TableHeader: View {
    let columns: [Column]
    var setColumn: (Column, Bool) -> Void = { _, _ in }
    var openSettings: () -> Void = {}

    var body: some View {
        HStack(spacing: 0) {
            Text("#").frame(width: Dim.numW)
            Text("Task").frame(width: Dim.nameW, alignment: .leading).padding(.leading, 4)
            ForEach(columns) { c in
                switch c {
                case .start, .end:
                    Text(c.title).frame(width: c.width, alignment: .leading)
                case .effort, .percentComplete:
                    Text(c.title).frame(width: c.width - 10, alignment: .trailing).padding(.trailing, 10)
                case .dependencies, .owner:
                    Text(c.title).frame(width: c.width - 4, alignment: .leading).padding(.leading, 4)
                }
            }
        }
        .font(.callout.weight(.medium))
        .foregroundStyle(.secondary)
        .frame(width: Dim.tableWidth(columns), height: Dim.headerHeight, alignment: .bottomLeading)
        .padding(.bottom, 6)
        .contentShape(Rectangle())
        .contextMenu {
            ForEach(Column.allCases) { c in
                Toggle(c.title, isOn: Binding(get: { columns.contains(c) }, set: { setColumn(c, $0) }))
            }
            Divider()
            Button("Project Settings…", action: openSettings)
        }
    }
}

struct TaskTableRow: View {
    let row: RowInfo
    let sched: TaskSchedule?
    let depsText: String
    let columns: [Column]
    var ownerSuggestions: [String] = []
    let isSelected: Bool
    let wantsFocus: Bool
    let actions: RowActions
    @Binding var dragging: UUID?
    @Binding var drop: DropSpot?

    private var id: UUID { row.id }

    var body: some View {
        HStack(spacing: 0) {
            Text("\(row.index + 1)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(width: Dim.numW, height: Dim.rowHeight)
                .contentShape(Rectangle())
                .onHover { $0 ? NSCursor.openHand.push() : NSCursor.pop() }
                .onDrag {
                    dragging = id
                    actions.select(id)
                    return NSItemProvider(object: id.uuidString as NSString)
                } preview: {
                    Label(row.task.name.isEmpty ? "Task \(row.index + 1)" : row.task.name,
                          systemImage: "line.3.horizontal")
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                }
                .help("Drag to reorder")

            HStack(spacing: 2) {
                Color.clear.frame(width: CGFloat(row.task.level) * Dim.indent, height: 1)
                if row.isGroup {
                    Button { actions.plan.wrappedValue.toggleCollapsed(id) } label: {
                        Image(systemName: row.task.collapsed ? "chevron.right" : "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 14, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    Color.clear.frame(width: 14, height: 1)
                }
                NameField(
                    text: actions.nameBinding(id),
                    isBold: row.isGroup,
                    wantsFocus: wantsFocus,
                    onFocus: { actions.select(id) },
                    onFocusGranted: { actions.focus(nil) },
                    onReturn: { actions.addAfter(id) },
                    onArrow: { up in actions.focusNeighbour(id, up) }
                )
            }
            .frame(width: Dim.nameW, alignment: .leading)
            .padding(.leading, 4)

            ForEach(columns) { c in cell(c) }
        }
        .frame(width: Dim.tableWidth(columns), height: Dim.rowHeight, alignment: .leading)
        .background(isSelected ? Color.accentColor.opacity(0.15) : Color.clear)
        .overlay(alignment: .bottom) { Rectangle().fill(.separator.opacity(0.5)).frame(height: 0.5) }
        .overlay(alignment: drop?.after == true ? .bottom : .top) {
            if let d = drop, d.id == id {
                let deeper = d.after && row.isGroup && !row.task.collapsed
                DropLine(level: row.task.level + (deeper ? 1 : 0))
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { actions.select(id) })
        .contextMenu {
            Button("Insert Task Above") { actions.insertBefore(id) }
            Button("Add Task Below") { actions.addAfter(id) }
            Divider()
            if row.task.pinned {
                Button("Unpin Start Date") { actions.plan.wrappedValue.unpin(id) }
            }
            Button("Indent") { actions.indent(id) }
            Button("Outdent") { actions.outdent(id) }
            Menu("Progress") {
                ForEach([0.0, 25, 50, 75, 100], id: \.self) { pct in
                    Button("\(Int(pct))% Complete") { actions.plan.wrappedValue.setPercentComplete(id, pct) }
                }
            }
            Divider()
            Button("Delete Task", role: .destructive) { actions.delete(id) }
        }
        .onDrop(of: [.text], delegate: RowDropDelegate(target: id, dragging: $dragging, drop: $drop) { moved, after in
            actions.plan.wrappedValue.move(moved, to: id, after: after)
            actions.select(moved)
        })
    }

    @ViewBuilder
    private func cell(_ c: Column) -> some View {
        switch c {
        case .start:
            dateCell(start: true).frame(width: c.width, alignment: .leading)
        case .end:
            dateCell(start: false).frame(width: c.width, alignment: .leading)
        case .effort:
            Group {
                if row.isGroup {
                    Text(format(sched?.effort ?? 0)).fontWeight(.semibold)
                } else {
                    CommitField(value: format(row.task.effort), alignment: .trailing, onFocus: { actions.select(id) }) {
                        actions.plan.wrappedValue.setEffort(id, text: $0)
                        let p = actions.plan.wrappedValue
                        return p.index(of: id).map { format(p.tasks[$0].effort) } ?? $0
                    }
                }
            }
            .monospacedDigit()
            .frame(width: c.width - 10, alignment: .trailing)
            .padding(.trailing, 10)
        case .percentComplete:
            Group {
                if row.isGroup {
                    Text(percentText(sched?.progress ?? 0)).fontWeight(.semibold)
                } else {
                    CommitField(value: percentText(row.task.percentComplete / 100), alignment: .trailing,
                                onFocus: { actions.select(id) }) {
                        actions.plan.wrappedValue.setPercentComplete(id, text: $0)
                        let p = actions.plan.wrappedValue
                        return p.index(of: id).map { percentText(p.tasks[$0].percentComplete / 100) } ?? $0
                    }
                }
            }
            .monospacedDigit()
            .foregroundStyle((sched?.progress ?? 0) >= 1 ? Color.secondary : Color.primary)
            .frame(width: c.width - 10, alignment: .trailing)
            .padding(.trailing, 10)
        case .dependencies:
            CommitField(value: depsText, alignment: .leading, onFocus: { actions.select(id) }) {
                actions.plan.wrappedValue.setDependencies(id, text: $0)
                let p = actions.plan.wrappedValue
                return p.index(of: id).map { p.dependencyText(for: p.tasks[$0]) } ?? $0
            }
            .frame(width: c.width - 8, alignment: .leading)
            .padding(.leading, 4)
            .padding(.trailing, 4)
        case .owner:
            CommitField(value: row.task.owner, alignment: .leading, onFocus: { actions.select(id) },
                        suggestions: ownerSuggestions) {
                actions.plan.wrappedValue.setOwner(id, text: $0)
                let p = actions.plan.wrappedValue
                return p.index(of: id).map { p.tasks[$0].owner } ?? $0
            }
            .frame(width: c.width - 8, alignment: .leading)
            .padding(.leading, 4)
            .padding(.trailing, 4)
        }
    }

    @ViewBuilder
    private func dateCell(start: Bool) -> some View {
        if let s = sched {
            let day = start ? s.start : s.end
            if row.isGroup {
                Text(day.date, format: .dateTime.day().month(.abbreviated).year(.twoDigits))
                    .fontWeight(.semibold)
            } else {
                DatePicker("", selection: Binding(
                    get: { day.date },
                    set: { d in
                        let newDay = Day(date: d)
                        guard newDay != day else { return }   // only real changes pin or resize
                        if start {
                            actions.plan.wrappedValue.setStart(id, newDay)
                        } else {
                            let sch = actions.plan.wrappedValue.computeSchedule()
                            actions.plan.wrappedValue.setEnd(id, newDay, schedule: sch)
                        }
                    }
                ), displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.field)
                .controlSize(.small)
                .overlay(alignment: .trailing) {
                    if start && s.pinned {
                        Button { actions.plan.wrappedValue.unpin(id) } label: {
                            Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(.orange)
                        }
                        .buttonStyle(.plain)
                        .offset(x: 12)
                        .help(s.pushedByDependency
                              ? "Pinned start date, but predecessors finish later. Click to unpin and follow them."
                              : "Pinned: won't start before this date. Click to unpin and follow predecessors.")
                    }
                }
            }
        }
    }

    private func percentText(_ fraction: Double) -> String { "\(Int((fraction * 100).rounded()))%" }

    private func format(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...2))) }
}

// MARK: - Drag and drop

/// Where a dragged row will land: before/after a row, or at the end (id nil).
struct DropSpot: Equatable {
    var id: UUID?
    var after: Bool
}

struct DropLine: View {
    let level: Int
    var body: some View {
        HStack(spacing: 0) {
            Circle().stroke(Color.accentColor, lineWidth: 2).frame(width: 7, height: 7)
            Rectangle().fill(Color.accentColor).frame(height: 2)
        }
        .padding(.leading, Dim.numW + 4 + CGFloat(level) * Dim.indent + 14)
        .offset(y: 0)
        .allowsHitTesting(false)
    }
}

struct RowDropDelegate: DropDelegate {
    let target: UUID?
    @Binding var dragging: UUID?
    @Binding var drop: DropSpot?
    let perform: (_ moved: UUID, _ after: Bool) -> Void

    private func spot(_ info: DropInfo) -> DropSpot {
        DropSpot(id: target, after: target != nil && info.location.y > Dim.rowHeight / 2)
    }

    func validateDrop(info: DropInfo) -> Bool { dragging != nil }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let s = spot(info)
        if drop != s { drop = s }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if drop?.id == target { drop = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        let s = spot(info)
        defer { drop = nil; dragging = nil }
        guard let moved = dragging else { return false }
        perform(moved, s.after)
        return true
    }
}

/// A plain text field that edits locally and commits on Return or when focus leaves.
struct CommitField: View {
    let value: String
    var alignment: TextAlignment = .leading
    var onFocus: () -> Void = {}
    /// Completions offered as you type (e.g. owners already used in the plan).
    var suggestions: [String] = []
    /// Applies the text and returns the value to display afterwards.
    let commit: (String) -> String

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $text)
            .textFieldStyle(.plain)
            .multilineTextAlignment(alignment)
            .focused($focused)
            .onAppear { text = value }
            .onChange(of: value) { _, v in text = v }
            .onChange(of: focused) { _, f in
                if f { onFocus() } else { text = commit(text) }
            }
            .onSubmit { text = commit(text) }
            .textInputSuggestions {
                ForEach(matches, id: \.self) { Text($0).textInputCompletion($0) }
            }
    }

    private var matches: [String] {
        guard focused, !text.isEmpty else { return [] }
        return suggestions.filter { $0.localizedCaseInsensitiveHasPrefix(text) && $0 != text }
    }
}

private extension String {
    func localizedCaseInsensitiveHasPrefix(_ p: String) -> Bool {
        range(of: p, options: [.caseInsensitive, .anchored]) != nil
    }
}

// MARK: - Name field with outline keys

final class FocusAwareTextField: NSTextField {
    var onBecomeFirstResponder: (() -> Void)?
    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { onBecomeFirstResponder?() }
        return ok
    }
}

/// An AppKit text field so Return and the arrow keys can drive the outline.
struct NameField: NSViewRepresentable {
    @Binding var text: String
    var isBold: Bool
    var wantsFocus: Bool
    var onFocus: () -> Void
    var onFocusGranted: () -> Void
    var onReturn: () -> Void
    var onArrow: (_ up: Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> FocusAwareTextField {
        let f = FocusAwareTextField()
        f.isBordered = false
        f.isBezeled = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.placeholderString = "New task"
        f.lineBreakMode = .byTruncatingTail
        f.usesSingleLineMode = true
        f.cell?.isScrollable = true
        f.cell?.wraps = false
        f.delegate = context.coordinator
        f.setContentHuggingPriority(.defaultLow, for: .horizontal)
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        f.stringValue = text
        return f
    }

    func updateNSView(_ f: FocusAwareTextField, context: Context) {
        context.coordinator.parent = self
        let coordinator = context.coordinator
        f.onBecomeFirstResponder = { coordinator.parent.onFocus() }
        let font = isBold
            ? NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
            : NSFont.systemFont(ofSize: NSFont.systemFontSize)
        if f.font != font { f.font = font }
        if f.currentEditor() == nil, f.stringValue != text { f.stringValue = text }
        if wantsFocus { Self.grabFocus(f, attempts: 6, done: onFocusGranted) }
    }

    private static func grabFocus(_ f: NSTextField, attempts: Int, done: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
            if f.currentEditor() != nil { done(); return }
            if let w = f.window {
                w.makeFirstResponder(f)
                if let ed = f.currentEditor() {
                    ed.selectedRange = NSRange(location: (f.stringValue as NSString).length, length: 0)
                }
                done()
            } else if attempts > 0 {
                grabFocus(f, attempts: attempts - 1, done: done)
            } else {
                done()
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: NameField
        init(_ parent: NameField) { self.parent = parent }

        func controlTextDidChange(_ obj: Notification) {
            guard let f = obj.object as? NSTextField else { return }
            parent.text = f.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
            switch sel {
            case #selector(NSResponder.insertNewline(_:)): parent.onReturn(); return true
            case #selector(NSResponder.moveUp(_:)): parent.onArrow(true); return true
            case #selector(NSResponder.moveDown(_:)): parent.onArrow(false); return true
            default: return false
            }
        }
    }
}
