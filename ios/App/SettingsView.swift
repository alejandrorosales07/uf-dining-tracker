import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var model: DiningModel
    @State private var editingGoals = false
    @State private var exporting = false
    @State private var importing = false
    @State private var readingBackup = false
    @State private var export: LogDocument?
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List {
                Section("Nutrition") {
                    Button {
                        editingGoals = true
                    } label: {
                        settingsRow("Daily goals", detail: "\(formatAmount(model.log.goals.calories)) kcal",
                                    symbol: "target")
                    }
                }

                Section {
                    Button(action: prepareExport) {
                        settingsRow("Export backup", detail: "Save a copy of your food log", symbol: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("export-backup")
                    Button { importing = true } label: {
                        settingsRow("Import backup", detail: "Add entries from a saved file", symbol: "square.and.arrow.down")
                    }
                    .disabled(readingBackup)
                } header: {
                    Text("Your data")
                } footer: {
                    Text("Importing keeps your current entries and adds missing entries and saved places.")
                }

                Section("Campus menus") {
                    Button {
                        Task { await model.refresh(force: true) }
                    } label: {
                        settingsRow("Check for updated menus", detail: checkCaption, symbol: "arrow.clockwise")
                    }
                    .disabled(model.isRefreshing)
                    if let source = URL(string: "https://dineoncampus.com/uf/") {
                        Link(destination: source) {
                            settingsRow("Florida Fresh Dining", detail: "Official campus menus and hours",
                                        symbol: "arrow.up.right.square")
                        }
                    }
                }

                Section("About") {
                    NavigationLink {
                        PrivacyView()
                    } label: {
                        settingsRow("Privacy & sources", detail: nil, symbol: "hand.raised")
                    }
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                }
            }
            .diningList()
            .navigationTitle("Settings")
            .sheet(isPresented: $editingGoals) {
                GoalsEditor(model: model)
            }
            .fileExporter(isPresented: $exporting, document: export, contentType: .json,
                          defaultFilename: "UF-Dining-Backup-\(model.today)") { result in
                if case .failure = result { message = "The backup couldn’t be exported. Try another save location." }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                switch result {
                case let .success(url): importBackup(url)
                case .failure: message = "The backup file couldn’t be opened."
                }
            }
            .alert("Food log backup", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) { message = nil }
            } message: {
                Text(message ?? "")
            }
        }
    }

    private var checkCaption: String {
        if model.isRefreshing { return "Checking now" }
        guard let check = model.lastSuccessfulCheck else { return "Fetch today’s and tomorrow’s snapshots" }
        let formatter = DateFormatter()
        formatter.timeZone = CampusDay.timeZone
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return "Checked \(formatter.string(from: check)) ET"
    }

    private func settingsRow(_ title: String, detail: String?, symbol: String) -> some View {
        HStack(spacing: 12) {
            DiningSymbol(name: symbol, size: 36)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(DiningStyle.primary)
                if let detail {
                    Text(detail).font(.subheadline).foregroundStyle(DiningStyle.secondary)
                }
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private func prepareExport() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            export = LogDocument(data: try encoder.encode(model.log))
            exporting = true
        } catch {
            message = "Your food log couldn’t be prepared for export."
        }
    }

    private func importBackup(_ url: URL) {
        readingBackup = true
        Task {
            defer { readingBackup = false }
            do {
                let backup = try await Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let file = try FileHandle(forReadingFrom: url)
                    defer { try? file.close() }
                    let limit = 20 * 1024 * 1024
                    guard let bytes = try file.read(upToCount: limit + 1), bytes.count <= limit else {
                        throw CocoaError(.fileReadTooLarge)
                    }
                    return try FoodLog.decodeBackup(bytes)
                }.value

                let before = model.log.entries.count
                if model.importLog(backup) {
                    let count = model.log.entries.count - before
                    message = count == 1 ? "Added 1 food entry." :
                        count == 0 ? "Backup imported. Your food entries were already up to date." : "Added \(count) food entries."
                } else {
                    message = model.saveError ?? "Your food log couldn’t be saved."
                    model.saveError = nil
                }
            } catch {
                message = "Choose a valid UF Dining Tracker backup up to 20 MB."
            }
        }
    }
}

private struct LogDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = bytes
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct PrivacyView: View {
    var body: some View {
        List {
            Section("Food log") {
                Text("Your entries, nutrition goals, and saved places are stored on your device. You can export a backup from Settings.")
            }
            Section("Menu sources") {
                Text("The app downloads public dining listings and menus from GitHub and Florida Fresh Dining. The date and venue identify the requested menu.")
                Text("UF Dining Tracker is independently developed. Menus, hours, and nutrition may change during service.")
            }
            Section("Contact") {
                if let url = URL(string: "https://github.com/alejandrorosales07/uf-dining-tracker/blob/99a76c4027c7492894c9b1488488a2553b78586a/ios/PRIVACY.md") {
                    Link("Privacy policy", destination: url)
                }
                if let url = URL(string: "https://github.com/alejandrorosales07/uf-dining-tracker/issues") {
                    Link("Project issues", destination: url)
                }
            }
        }
        .diningList()
        .navigationTitle("Privacy & sources")
        .navigationBarTitleDisplayMode(.inline)
    }
}
