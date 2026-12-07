import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import NutriFitCore
import NutriFitData

/// Profile › Shared Recipe Library: choose the shared iCloud Drive folder, sync, stop.
struct SharedLibrarySection: View {
    @Environment(\.modelContext) private var context
    @Environment(SharedLibraryController.self) private var library
    @State private var isChoosingFolder = false
    @State private var error: NutriFitError?

    var body: some View {
        Section {
            if let name = library.folderName {
                LabeledContent("Folder", value: name)
                if let lastSync = library.lastSync {
                    LabeledContent("Last Sync", value: lastSync.formatted(date: .abbreviated, time: .shortened))
                }
                if let report = library.lastReport {
                    LabeledContent("Result", value: report.summary)
                    if !report.conflicts.isEmpty {
                        Text("Changed on both iPhones: \(report.conflicts.joined(separator: ", ")). Open each recipe to choose a version.")
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                    }
                    if !report.keptEdits.isEmpty {
                        Text("Deleted on the other iPhone but edited here, so kept: \(report.keptEdits.joined(separator: ", ")).")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                if let message = library.lastError {
                    Text(message).font(.subheadline).foregroundStyle(.red)
                }
                Button {
                    library.sync(context: context)
                } label: {
                    if library.isSyncing { ProgressView() } else { Label("Sync Now", systemImage: "arrow.triangle.2.circlepath") }
                }
                .accessibilityIdentifier("syncNowButton")
                Button("Change Folder…") { isChoosingFolder = true }
                Button("Stop Sharing on This iPhone", role: .destructive) { library.stopSharing() }
            } else {
                Button("Choose Shared Folder…", systemImage: "folder.badge.person.crop") { isChoosingFolder = true }
                    .accessibilityIdentifier("chooseFolderButton")
            }
        } header: {
            Text("Shared Recipe Library")
        } footer: {
            Text("In the Files app, create a folder in iCloud Drive and share it with the other person's Apple ID (Share › Collaborate). Then choose that folder here on both iPhones. Only recipes are written there — never diaries, goals or water. Changes are exchanged when NutriFit opens and with Sync Now.")
        }
        .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url):
                do {
                    try library.useFolder(url)
                    library.sync(context: context)
                } catch {
                    self.error = NutriFitError(error, operation: "use the shared folder")
                }
            case .failure(let failure):
                self.error = NutriFitError(failure, operation: "open the folder")
            }
        }
        .errorAlert($error)
    }
}

/// Profile › Backup: save a backup file anywhere (for example a private iCloud
/// Drive folder) and restore it.
struct BackupSection: View {
    let profile: Profile

    @Environment(\.modelContext) private var context
    @State private var exportDocument: BackupDocument?
    @State private var isRestoring = false
    @State private var pendingRestore: NutriFitBackup?
    @State private var message: String?
    @State private var error: NutriFitError?

    var body: some View {
        Section {
            Button("Back Up Now…", systemImage: "externaldrive.badge.plus") {
                do {
                    exportDocument = BackupDocument(data: try BackupService(context: context).makeBackup(of: profile).encoded())
                } catch {
                    self.error = NutriFitError(error, operation: "make the backup")
                }
            }
            Button("Restore from Backup…", systemImage: "clock.arrow.circlepath") { isRestoring = true }
            if let message {
                Text(message).font(.subheadline).foregroundStyle(.secondary)
            }
        } header: {
            Text("Backup")
        } footer: {
            Text("A file with your profile, goals, diary, water and the recipe library. Save it in a private iCloud Drive folder. Syncing is not a backup: a deletion is shared like any other change.")
        }
        .fileExporter(
            isPresented: Binding(get: { exportDocument != nil }, set: { if !$0 { exportDocument = nil } }),
            document: exportDocument,
            contentType: .json,
            defaultFilename: NutriFitBackup.suggestedFileName(on: DayKey.today())
        ) { result in
            if case .success = result { message = "Backup saved." }
            exportDocument = nil
        }
        .fileImporter(isPresented: $isRestoring, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            do {
                pendingRestore = try NutriFitBackup.decoded(from: Data(contentsOf: url))
            } catch {
                self.error = NutriFitError(error, operation: "read the backup")
            }
        }
        .confirmationDialog(
            "Restore Backup?",
            isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
            titleVisibility: .visible,
            presenting: pendingRestore
        ) { backup in
            Button("Restore", role: .destructive) { restore(backup) }
            Button("Cancel", role: .cancel) {}
        } message: { backup in
            Text("Your diary, water and settings on this iPhone will be replaced by the backup from \(backup.createdAt.formatted(date: .abbreviated, time: .shortened)). Recipes in the backup that are not in your library are added; existing recipes are not changed.")
        }
        .errorAlert($error)
    }

    private func restore(_ backup: NutriFitBackup) {
        do {
            let result = try BackupService(context: context).restore(backup, into: profile)
            message = "Restored \(result.diary) diary entries, \(result.water) water records and \(result.recipesAdded) recipes."
        } catch {
            self.error = NutriFitError(error, operation: "restore the backup")
        }
    }
}

/// The backup file for the system's save dialog.
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
