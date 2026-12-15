import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import NutriFitCore
import NutriFitData

/// Profile › Shared Recipe Library and Backup.
///
/// Both sections use the system file picker (a folder for the library, a backup
/// file to restore). They share ONE `.fileImporter`: with two of them in the same
/// screen SwiftUI only presents one, and "Choose Shared Folder…" did nothing.
struct SharingAndBackupSections: View {
    let profile: Profile

    @Environment(\.modelContext) private var context
    @Environment(SharedLibraryController.self) private var library
    @State private var isPicking = false
    /// Kept after the picker closes, so the result knows what was chosen.
    @State private var picking = Pick.sharedFolder
    @State private var exportDocument: BackupDocument?
    @State private var pendingRestore: NutriFitBackup?
    @State private var message: String?
    @State private var error: NutriFitError?

    enum Pick {
        case sharedFolder, backupFile
    }

    var body: some View {
        sharedLibrarySection
            .fileImporter(
                isPresented: $isPicking,
                allowedContentTypes: picking == .sharedFolder ? [.folder] : [.json]
            ) { result in
                switch result {
                case .success(let url):
                    if picking == .sharedFolder { useFolder(url) } else { readBackup(url) }
                case .failure(let failure):
                    error = NutriFitError(failure, operation: "open the file")
                }
            }
            .errorAlert($error)
        backupSection
    }

    // MARK: Shared library

    private var sharedLibrarySection: some View {
        Section {
            if let name = library.folderName {
                LabeledContent("Folder", value: name)
                if let lastSync = library.lastSync {
                    LabeledContent("Last Sync", value: lastSync.formatted(date: .abbreviated, time: .shortened))
                }
                if let report = library.lastReport {
                    LabeledContent("Result", value: report.summary)
                        .accessibilityIdentifier("syncResult")
                    LabeledContent("Recipe Files in the Folder", value: "\(report.filesInFolder)")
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
                        .accessibilityIdentifier("syncError")
                }
                Button {
                    library.sync(context: context)
                } label: {
                    if library.isSyncing { ProgressView() } else { Label("Sync Now", systemImage: "arrow.triangle.2.circlepath") }
                }
                .accessibilityIdentifier("syncNowButton")
                Button("Change Folder…") { pick(.sharedFolder) }
                Button("Stop Sharing on This iPhone", role: .destructive) { library.stopSharing() }
            } else {
                Button("Choose Shared Folder…", systemImage: "folder.badge.person.crop") { pick(.sharedFolder) }
                    .accessibilityIdentifier("chooseFolderButton")
            }
        } header: {
            Text("Shared Recipe Library")
        } footer: {
            Text("In the Files app, create a folder in iCloud Drive and share it with the other person's Apple ID (Share › Collaborate, with permission to make changes). Then choose that folder here on both iPhones. Only recipes are written there — never diaries, goals or water. Recipes you create, edit or delete are sent right away; changes from the other iPhone arrive when NutriFit opens and with Sync Now.")
        }
    }

    private func pick(_ kind: Pick) {
        picking = kind
        isPicking = true
    }

    private func useFolder(_ url: URL) {
        do {
            try library.useFolder(url)
            library.sync(context: context)
        } catch {
            self.error = NutriFitError(error, operation: "use the shared folder")
        }
    }

    // MARK: Backup

    private var backupSection: some View {
        Section {
            Button("Back Up Now…", systemImage: "externaldrive.badge.plus") {
                do {
                    exportDocument = BackupDocument(data: try BackupService(context: context).makeBackup(of: profile).encoded())
                } catch {
                    self.error = NutriFitError(error, operation: "make the backup")
                }
            }
            Button("Restore from Backup…", systemImage: "clock.arrow.circlepath") { pick(.backupFile) }
            if let message {
                Text(message).font(.subheadline).foregroundStyle(.secondary)
            }
        } header: {
            Text("Backup")
        } footer: {
            Text("A file with your profile, goals, diary, water, meal plan and the recipe library. Save it in a private iCloud Drive folder. Syncing is not a backup: a deletion is shared like any other change.")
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
        .confirmationDialog(
            "Restore Backup?",
            isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
            titleVisibility: .visible,
            presenting: pendingRestore
        ) { backup in
            Button("Restore", role: .destructive) { restore(backup) }
            Button("Cancel", role: .cancel) {}
        } message: { backup in
            Text("Your diary, water, meal plan and settings on this iPhone will be replaced by the backup from \(backup.createdAt.formatted(date: .abbreviated, time: .shortened)). Recipes in the backup that are not in your library are added; existing recipes are not changed.")
        }
    }

    private func readBackup(_ url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            pendingRestore = try NutriFitBackup.decoded(from: Data(contentsOf: url))
        } catch {
            self.error = NutriFitError(error, operation: "read the backup")
        }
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
