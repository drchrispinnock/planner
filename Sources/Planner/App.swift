import SwiftUI
import UniformTypeIdentifiers
import Sparkle

extension UTType {
    static let plannerPlan = UTType(exportedAs: "com.chrispinnock.planner.plan")
}

struct PlanDocument: FileDocument {
    var plan: Plan

    static var readableContentTypes: [UTType] { [.plannerPlan] }

    init(plan: Plan = Plan()) { self.plan = plan }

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
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // Keep windows on quit and restore them on launch, whatever the system-wide
        // "Close windows when quitting an application" setting says.
        UserDefaults.standard.register(defaults: ["NSQuitAlwaysKeepsWindows": true])
    }

    private let updaterController = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil
    )

    var body: some Scene {
        DocumentGroup(newDocument: PlanDocument()) { file in
            ContentView(document: file.$document, fileURL: file.fileURL)
        }
        .defaultSize(width: 1500, height: 800)
        .commands {
            CommandGroup(after: .appInfo) {
                CheckForUpdatesView(updater: updaterController.updater)
            }
            PlanCommands()
        }
    }
}

// MARK: - Menu commands

struct PlanActions {
    var add: () -> Void
    var insert: () -> Void
    var print: () -> Void
    var delete: () -> Void
    var indent: () -> Void
    var outdent: () -> Void
    var moveUp: () -> Void
    var moveDown: () -> Void
    var setProgress: (Double) -> Void
    var settings: () -> Void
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
        CommandGroup(after: .saveItem) {
            Button("Project Settings…") { actions?.settings() }
                .keyboardShortcut(",", modifiers: [.command, .option])
                .disabled(actions == nil)
        }
        CommandGroup(replacing: .printItem) {
            Button("Page Setup…") { NSApp.runPageLayout(nil) }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            Button("Print…") { actions?.print() }
                .keyboardShortcut("p", modifiers: .command)
                .disabled(actions == nil)
        }
        CommandMenu("Task") {
            Button("Insert Task Above") { actions?.insert() }
                .keyboardShortcut(.return, modifiers: [.command, .shift])
                .disabled(actions == nil)
            Button("Add Task Below") { actions?.add() }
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
            Menu("Progress") {
                ForEach([0.0, 25, 50, 75, 100], id: \.self) { pct in
                    Button("\(Int(pct))% Complete") { actions?.setProgress(pct) }
                }
            }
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

// MARK: - Updates (Sparkle)

/// Publishes whether a check for updates can start, for the menu item's enabled state.
final class UpdaterViewModel: ObservableObject {
    @Published var canCheckForUpdates = false
    init(updater: SPUUpdater) {
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheckForUpdates)
    }
}

struct CheckForUpdatesView: View {
    @ObservedObject private var model: UpdaterViewModel
    private let updater: SPUUpdater

    init(updater: SPUUpdater) {
        self.updater = updater
        model = UpdaterViewModel(updater: updater)
    }

    var body: some View {
        Button("Check for Updates…", action: updater.checkForUpdates)
            .disabled(!model.canCheckForUpdates)
    }
}

// MARK: - Reopen last plans

/// Remembers which plan files were open at quit and reopens any that
/// window restoration did not bring back.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let openFilesKey = "OpenPlanFiles"

    private var savedURLs: [URL] {
        (UserDefaults.standard.stringArray(forKey: Self.openFilesKey) ?? [])
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        // We are about to reopen the last plans: skip the Open panel / blank document.
        savedURLs.isEmpty
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Gantt charts print best in landscape. Page Setup can change it.
        let info = NSPrintInfo.shared
        info.orientation = .landscape
        info.topMargin = 30; info.bottomMargin = 30; info.leftMargin = 30; info.rightMargin = 30

        let urls = savedURLs
        guard !urls.isEmpty else { return }
        // Give window restoration a moment, then open whatever is still missing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            let controller = NSDocumentController.shared
            let open = Set(controller.documents.compactMap { $0.fileURL?.standardizedFileURL })
            for url in urls where !open.contains(url.standardizedFileURL) {
                controller.openDocument(withContentsOf: url, display: true) { _, _, _ in }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        let paths = NSDocumentController.shared.documents.compactMap { $0.fileURL?.path }
        UserDefaults.standard.set(paths, forKey: Self.openFilesKey)
    }
}
