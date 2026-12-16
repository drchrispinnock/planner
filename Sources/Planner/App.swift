import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let plannerPlan = UTType(exportedAs: "local.planner.plan")
}

struct PlanDocument: FileDocument {
    var plan: Plan

    static var readableContentTypes: [UTType] { [.plannerPlan] }

    init(plan: Plan = .sample()) { self.plan = plan }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        plan = try JSONDecoder().decode(Plan.self, from: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return FileWrapper(regularFileWithContents: try enc.encode(plan))
    }
}

@main
struct PlannerApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: PlanDocument()) { file in
            ContentView(document: file.$document)
        }
        .defaultSize(width: 1500, height: 800)
        .commands { PlanCommands() }
    }
}

// MARK: - Menu commands

struct PlanActions {
    var add: () -> Void
    var delete: () -> Void
    var indent: () -> Void
    var outdent: () -> Void
    var moveUp: () -> Void
    var moveDown: () -> Void
    var collapseAll: () -> Void
    var expandAll: () -> Void
    var hasSelection: Bool
}

extension FocusedValues {
    @Entry var planActions: PlanActions? = nil
}

struct PlanCommands: Commands {
    @FocusedValue(\.planActions) private var actions

    var body: some Commands {
        CommandMenu("Task") {
            Button("New Task") { actions?.add() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(actions == nil)
            Button("Delete Task") { actions?.delete() }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(actions?.hasSelection != true)
            Divider()
            Button("Indent") { actions?.indent() }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(actions?.hasSelection != true)
            Button("Outdent") { actions?.outdent() }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(actions?.hasSelection != true)
            Divider()
            Button("Move Up") { actions?.moveUp() }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                .disabled(actions?.hasSelection != true)
            Button("Move Down") { actions?.moveDown() }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                .disabled(actions?.hasSelection != true)
            Divider()
            Button("Collapse All Groups") { actions?.collapseAll() }
                .disabled(actions == nil)
            Button("Expand All Groups") { actions?.expandAll() }
                .disabled(actions == nil)
        }
    }
}
