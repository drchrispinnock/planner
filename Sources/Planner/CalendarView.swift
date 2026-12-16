import SwiftUI

/// Edits a plan's working calendar: weekly pattern plus dated exceptions.
struct CalendarSettingsView: View {
    @Binding var plan: Plan
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Working Calendar").font(.title2.weight(.semibold))

            VStack(alignment: .leading, spacing: 8) {
                Text("Working days").font(.headline)
                HStack(spacing: 6) {
                    ForEach(0..<7, id: \.self) { i in
                        Toggle(WorkCalendar.weekdayNames[i], isOn: Binding(
                            get: { plan.workingWeekdays.contains(i) },
                            set: { _ in plan.toggleWeekday(i) }
                        ))
                        .toggleStyle(.button)
                    }
                    Spacer()
                    Button("Mon–Fri") { plan.workingWeekdays = [0, 1, 2, 3, 4] }
                    Button("Every Day") { plan.workingWeekdays = Array(0...6) }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Exceptions").font(.headline)
                    Spacer()
                    Button { add(working: false) } label: { Label("Add Day Off", systemImage: "minus.circle") }
                    Button { add(working: true) } label: { Label("Add Working Day", systemImage: "plus.circle") }
                }
                Text("Days off (holidays, leave) and extra working days. Each can be one day or a range. Later entries win where they overlap. Tip: right-click a day in the chart header.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if plan.exceptions.isEmpty {
                    Text("No exceptions — every day follows the weekly pattern.")
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, minHeight: 80)
                } else {
                    ScrollView {
                        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                            GridRow {
                                Text("From"); Text("To"); Text("Type"); Text("Note"); Text("")
                            }
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.secondary)
                            ForEach($plan.exceptions) { $e in
                                GridRow {
                                    DatePicker("", selection: Binding(
                                        get: { e.start.date },
                                        set: { d in
                                            let new = Day(date: d)
                                            let len = e.end.ordinal - e.start.ordinal
                                            e.start = new
                                            if e.end < new { e.end = new.adding(max(0, len)) }
                                        }
                                    ), displayedComponents: .date)
                                    .labelsHidden().datePickerStyle(.field)
                                    DatePicker("", selection: Binding(
                                        get: { e.end.date },
                                        set: { d in e.end = max(Day(date: d), e.start) }
                                    ), displayedComponents: .date)
                                    .labelsHidden().datePickerStyle(.field)
                                    Picker("", selection: $e.working) {
                                        Text("Day off").tag(false)
                                        Text("Working day").tag(true)
                                    }
                                    .labelsHidden()
                                    .frame(width: 120)
                                    TextField("e.g. Christmas Day", text: $e.name)
                                        .textFieldStyle(.roundedBorder)
                                    Button { plan.exceptions.removeAll { $0.id == e.id } } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.borderless)
                                    .help("Remove")
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .frame(minHeight: 120, maxHeight: 320)
                }
            }

            HStack {
                Text(summary).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Sort by Date") {
                    plan.exceptions.sort { $0.start < $1.start }
                }
                .disabled(plan.exceptions.count < 2)
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 680)
    }

    private var summary: String {
        let off = plan.exceptions.filter { !$0.working }.count
        let on = plan.exceptions.count - off
        return "\(plan.calendar.weekdaySummary) · \(off) day-off entr\(off == 1 ? "y" : "ies") · \(on) extra working"
    }

    private func add(working: Bool) {
        let base = plan.exceptions.map(\.end).max().map { $0.adding(1) } ?? .today
        _ = plan.addException(working: working, on: max(base, .today))
    }
}
