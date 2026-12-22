import AP3TagAdapters
import AP3TagDomain
import AP3TagLibrary
import Foundation
import Observation
import OSLog

private let metadataSaveLogger = Logger(
    subsystem: "com.gmail.avirandabush.AP3Tag",
    category: "MetadataSave"
)

nonisolated public enum UnsavedChangesResolution: Sendable {
    case save
    case discard
    case cancel
}

nonisolated private enum DeferredAction {
    case selection(Set<String>)
    case replaceLibrary([URL])
    case clearLibrary
}

nonisolated private enum MetadataLoadOutcome: Sendable {
    case loaded(String, MetadataReadResult)
    case failed(String, String)
}

nonisolated private enum MetadataSaveOutcome: Sendable {
    case saved(String, MetadataWriteResult, MetadataReadResult?, String?)
    case failed(String, String)
}

@MainActor
@Observable
public final class AppViewModel {
    public private(set) var filesList: [MediaFile] = []
    public private(set) var selectedFileIDs: Set<String> = []
    public private(set) var metadataLoadErrors: [String: String] = [:]
    public private(set) var saveErrors: [String: String] = [:]
    public private(set) var isLoadingMetadata = false
    public private(set) var isImporting = false
    public private(set) var isSaving = false
    public private(set) var validationMessage: String?

    public var isImportChoicePresented = false
    public var isUnsavedChangesPresented = false
    public var isLossySaveConfirmationPresented = false
    public var isStatusPresented = false
    public private(set) var statusTitle = ""
    public private(set) var statusMessage = ""
    public private(set) var lossySaveConfirmationMessage = ""

    @ObservationIgnored private let library: MediaLibrary
    @ObservationIgnored private let mp3Adapter: any MetadataAdapter
    @ObservationIgnored private let mp4Adapter: any MetadataAdapter
    @ObservationIgnored private var metadataByFileID: [String: MetadataReadResult] = [:]
    private var changesByFileID: [String: MetadataChanges] = [:]
    private var undoHistory: [[String: MetadataChanges]] = []
    private var redoHistory: [[String: MetadataChanges]] = []
    @ObservationIgnored private var pendingImportURLs: [URL] = []
    @ObservationIgnored private var deferredAction: DeferredAction?
    @ObservationIgnored private var actionAfterLossySave: DeferredAction?
    @ObservationIgnored private var pendingLossySaveFileIDs: Set<String> = []
    @ObservationIgnored private var queuedSelectionIDs: Set<String>?
    @ObservationIgnored private var selectionTask: Task<Void, Never>?
    @ObservationIgnored private var metadataLoadTask: Task<Void, Never>?
    @ObservationIgnored private var metadataLoadGeneration = 0

    public init(
        library: MediaLibrary = MediaLibrary(),
        mp3Adapter: any MetadataAdapter = MP3MetadataAdapter(),
        mp4Adapter: any MetadataAdapter = MP4MetadataAdapter()
    ) {
        self.library = library
        self.mp3Adapter = mp3Adapter
        self.mp4Adapter = mp4Adapter
    }

    public var selectedFiles: [MediaFile] {
        filesList.filter { selectedFileIDs.contains($0.id) }
    }

    public var hasUnsavedChanges: Bool {
        changesByFileID.values.contains { !$0.edits.isEmpty }
    }

    public var canUndo: Bool {
        !undoHistory.isEmpty
    }

    public var canRedo: Bool {
        !redoHistory.isEmpty
    }

    public func requestImport(_ urls: [URL]) async {
        guard !urls.isEmpty, !isImporting, !isSaving else {
            return
        }
        pendingImportURLs = urls
        let snapshot = await library.snapshot()
        if snapshot.files.isEmpty {
            pendingImportURLs = []
            await performImport(urls, choice: .replace)
        } else {
            isImportChoicePresented = true
        }
    }

    public func resolveImportChoice(_ choice: MediaLibraryImportChoice) async {
        let urls = pendingImportURLs
        pendingImportURLs = []
        isImportChoicePresented = false

        guard choice != .cancel, !urls.isEmpty else {
            return
        }
        if choice == .replace, hasUnsavedChanges {
            deferredAction = .replaceLibrary(urls)
            isUnsavedChangesPresented = true
            return
        }
        await performImport(urls, choice: choice)
    }

    public func requestSelection(_ fileIDs: Set<String>) {
        guard fileIDs != selectedFileIDs, !isSaving, !isImporting else {
            return
        }
        if hasUnsavedChanges {
            deferredAction = .selection(fileIDs)
            isUnsavedChangesPresented = true
            return
        }

        queuedSelectionIDs = fileIDs
        guard selectionTask == nil else {
            return
        }
        selectionTask = Task { [weak self] in
            guard let self else {
                return
            }
            while let nextSelection = self.queuedSelectionIDs {
                self.queuedSelectionIDs = nil
                await self.applySelection(nextSelection)
            }
            self.selectionTask = nil
        }
    }

    public func resolveUnsavedChanges(_ resolution: UnsavedChangesResolution) async {
        guard let action = deferredAction else {
            isUnsavedChangesPresented = false
            return
        }
        isUnsavedChangesPresented = false

        switch resolution {
        case .cancel:
            deferredAction = nil
        case .discard:
            discardAllChanges()
            deferredAction = nil
            await perform(action)
        case .save:
            deferredAction = nil
            await requestSave(after: action)
        }
    }

    public func clearFiles() {
        guard !isImporting, !isSaving else {
            return
        }
        if hasUnsavedChanges {
            deferredAction = .clearLibrary
            isUnsavedChangesPresented = true
        } else {
            Task {
                await clearLibrary()
            }
        }
    }

    public func setText(_ text: String, for field: MetadataField) {
        guard !isSaving, !isImporting else {
            return
        }
        validationMessage = nil
        let edit: MetadataEdit = text.isEmpty ? .clear : .set(.text(text))
        apply(edit, for: field)
    }

    public func setInteger(_ text: String, for field: MetadataField) {
        guard !isSaving, !isImporting else {
            return
        }
        if text.isEmpty {
            validationMessage = nil
            apply(.clear, for: field)
        } else if let value = Int64(text) {
            validationMessage = nil
            apply(.set(.integer(value)), for: field)
        } else {
            validationMessage = "Enter a whole number."
        }
    }

    public func text(for field: MetadataField) -> String {
        guard case .value(let value)? = commonState(for: field) else {
            return ""
        }
        return switch value {
        case .text(let text):
            text
        case .integer(let integer):
            String(integer)
        case .position(let position):
            position.part.map(String.init) ?? ""
        case .date, .artwork, .opaque:
            ""
        }
    }

    public func placeholder(for field: MetadataField) -> String {
        if isLoadingMetadata {
            return "Loading metadata…"
        }
        guard let state = commonState(for: field) else {
            if selectedFileIDs.count > 1, loadedMetadataCount == selectedFileIDs.count {
                return "Multiple values"
            }
            return loadedMetadataCount < selectedFileIDs.count
                ? "Metadata unavailable"
                : ""
        }
        return switch state {
        case .missing:
            "—"
        case .unsupported:
            "Not supported by this file format"
        case .value:
            ""
        }
    }

    public func positionText(for field: MetadataField, isTotal: Bool) -> String {
        let values = selectedFileIDs.sorted().compactMap { fileID -> UInt32?? in
            guard let result = metadataByFileID[fileID] else {
                return nil
            }
            let metadata = changesByFileID[fileID]?.applying(to: result.metadata) ?? result.metadata
            guard case .value(.position(let position)) = metadata[field] else {
                return .some(nil)
            }
            return .some(isTotal ? position.total : position.part)
        }
        guard values.count == selectedFileIDs.count, let first = values.first else {
            return ""
        }
        guard values.dropFirst().allSatisfy({ $0 == first }) else {
            return ""
        }
        return first.map(String.init) ?? ""
    }

    public func positionPlaceholder(for field: MetadataField, isTotal: Bool) -> String {
        if isLoadingMetadata {
            return "Loading…"
        }
        let values = selectedFileIDs.sorted().compactMap { fileID -> UInt32?? in
            guard let result = metadataByFileID[fileID] else {
                return nil
            }
            let metadata = changesByFileID[fileID]?.applying(to: result.metadata) ?? result.metadata
            guard case .value(.position(let position)) = metadata[field] else {
                return .some(nil)
            }
            return .some(isTotal ? position.total : position.part)
        }
        guard values.count == selectedFileIDs.count, let first = values.first else {
            return "Metadata unavailable"
        }
        guard values.dropFirst().allSatisfy({ $0 == first }) else {
            return "Multiple values"
        }
        return first == nil ? "—" : ""
    }

    public func setPosition(
        _ text: String,
        for field: MetadataField,
        isTotal: Bool
    ) {
        guard !isSaving, !isImporting else {
            return
        }
        let newValue: UInt32?
        if text.isEmpty {
            newValue = nil
        } else if let parsed = UInt32(text) {
            newValue = parsed
        } else {
            validationMessage = "Enter a whole number between 0 and \(UInt32.max)."
            return
        }

        validationMessage = nil
        var editsByID: [String: [MetadataField: MetadataEdit]] = [:]
        for fileID in selectedFileIDs where metadataByFileID[fileID] != nil {
            let currentPosition = position(for: field, fileID: fileID)
            let position = MetadataPosition(
                part: isTotal ? currentPosition?.part : newValue,
                total: isTotal ? newValue : currentPosition?.total
            )
            editsByID[fileID] = [field: .set(.position(position))]
        }
        apply(editsByID: editsByID)
    }

    public func fileSizeText() -> String {
        technicalText(for: \.fileSizeInBytes)
    }

    public func durationText() -> String {
        technicalText(for: \.durationInMilliseconds)
    }

    public func metadataError(for fileID: String) -> String? {
        metadataLoadErrors[fileID]
    }

    public func saveError(for fileID: String) -> String? {
        saveErrors[fileID]
    }

    public func saveChanges() async {
        metadataSaveLogger.info("Save requested from the app UI.")
        await requestSave(after: nil)
    }

    public func resolveLossySaveConfirmation(_ shouldSave: Bool) async {
        guard !pendingLossySaveFileIDs.isEmpty else {
            metadataSaveLogger.warning("Lossy-save decision received without pending risky files.")
            return
        }
        isLossySaveConfirmationPresented = false

        let fileIDs = pendingLossySaveFileIDs
        let action = actionAfterLossySave
        metadataSaveLogger.info(
            "Lossy-save confirmation resolved: approved=\(shouldSave, privacy: .public), riskyFileCount=\(fileIDs.count, privacy: .public), deferredAction=\(action != nil, privacy: .public)."
        )
        pendingLossySaveFileIDs = []
        actionAfterLossySave = nil
        lossySaveConfirmationMessage = ""

        guard shouldSave else {
            return
        }

        let saved = await savePendingChanges(
            presentSummary: action == nil,
            allowLossyFileIDs: fileIDs
        )
        if let action {
            if saved {
                await perform(action)
            } else if !statusMessage.isEmpty {
                isStatusPresented = true
            }
        }
    }

    public func cancelChanges() {
        guard !isSaving, !isImporting else {
            return
        }
        discardAllChanges()
    }

    public func deleteFields() {
        guard !isSaving, !isImporting else {
            return
        }
        let fields: [MetadataField] = [
            .title, .artist, .album, .albumArtist, .composer, .conductor,
            .contentGrouping, .copyright, .encodedBy, .encoderSettings,
            .fileOwner, .lyricist, .mixArtist, .publisher, .subtitle,
            .beatsPerMinute, .originalFilename, .genre, .discPosition,
            .trackPosition, .initialKey, .releaseDate, .year, .comment, .lyrics
        ]
        apply(edits: Dictionary(uniqueKeysWithValues: fields.map { ($0, .clear) }))
    }

    public func undo() {
        guard !isSaving, !isImporting else {
            return
        }
        guard let previous = undoHistory.popLast() else {
            return
        }
        redoHistory.append(changesByFileID)
        changesByFileID = previous
    }

    public func redo() {
        guard !isSaving, !isImporting else {
            return
        }
        guard let next = redoHistory.popLast() else {
            return
        }
        undoHistory.append(changesByFileID)
        changesByFileID = next
    }

    public func waitForPendingOperations() async {
        await selectionTask?.value
        await metadataLoadTask?.value
    }

    private var loadedMetadataCount: Int {
        selectedFileIDs.filter { metadataByFileID[$0] != nil }.count
    }

    private func requestStatus(title: String, message: String) {
        statusTitle = title
        statusMessage = message
        isStatusPresented = true
    }

    private func perform(_ action: DeferredAction) async {
        switch action {
        case .selection(let ids):
            await applySelection(ids)
        case .replaceLibrary(let urls):
            await performImport(urls, choice: .replace)
        case .clearLibrary:
            await clearLibrary()
        }
    }

    private func performImport(_ urls: [URL], choice: MediaLibraryImportChoice) async {
        guard !isImporting else {
            return
        }
        isImporting = true
        defer {
            isImporting = false
        }

        do {
            let report = try await library.importSources(urls, choice: choice)
            let snapshot = await library.snapshot()
            if choice == .replace {
                metadataLoadTask?.cancel()
                metadataByFileID = [:]
                metadataLoadErrors = [:]
                saveErrors = [:]
            }
            synchronize(with: snapshot)
            scheduleMetadataLoad()

            var lines = [
                "Library now contains \(snapshot.files.count) file(s); \(report.addedFiles.count) added."
            ]
            if !report.skippedFiles.isEmpty {
                lines.append("Skipped files:")
                lines.append(
                    contentsOf: report.skippedFiles.map {
                        "\($0.url.lastPathComponent): \($0.detail)"
                    }
                )
            }
            requestStatus(
                title: report.skippedFiles.isEmpty
                    ? "Library updated" : "Import completed with issues",
                message: lines.joined(separator: "\n")
            )
        } catch is CancellationError {
            requestStatus(
                title: "Import cancelled",
                message: "The library was not changed."
            )
        } catch {
            requestStatus(title: "Import failed", message: error.localizedDescription)
        }
    }

    private func applySelection(_ fileIDs: Set<String>) async {
        do {
            try await library.setSelection(fileIDs)
            let snapshot = await library.snapshot()
            selectedFileIDs = snapshot.selectedFileIDs
            filesList = snapshot.files
            scheduleMetadataLoad()
        } catch {
            requestStatus(title: "Selection failed", message: error.localizedDescription)
        }
    }

    private func clearLibrary() async {
        await library.clear()
        metadataLoadTask?.cancel()
        metadataLoadGeneration += 1
        filesList = []
        selectedFileIDs = []
        metadataByFileID = [:]
        metadataLoadErrors = [:]
        saveErrors = [:]
        changesByFileID = [:]
        undoHistory = []
        redoHistory = []
        isLoadingMetadata = false
    }

    private func synchronize(with snapshot: MediaLibrarySnapshot) {
        let currentIDs = Set(snapshot.files.map(\.id))
        let removedIDs = Set(filesList.map(\.id)).subtracting(currentIDs)
        for fileID in removedIDs {
            metadataByFileID.removeValue(forKey: fileID)
            metadataLoadErrors.removeValue(forKey: fileID)
            saveErrors.removeValue(forKey: fileID)
            changesByFileID.removeValue(forKey: fileID)
        }
        pruneHistory(for: removedIDs)
        filesList = snapshot.files
        selectedFileIDs = snapshot.selectedFileIDs
    }

    private func scheduleMetadataLoad() {
        metadataLoadTask?.cancel()
        metadataLoadGeneration += 1
        let generation = metadataLoadGeneration
        let selected = selectedFiles.filter { metadataByFileID[$0.id] == nil }
        for file in selected {
            metadataLoadErrors.removeValue(forKey: file.id)
        }
        guard !selected.isEmpty else {
            isLoadingMetadata = false
            return
        }

        isLoadingMetadata = true
        let tasks = selected.map { ($0, adapter(for: $0)) }
        metadataLoadTask = Task { [weak self] in
            let outcomes = await Self.readMetadata(tasks)
            guard let self,
                !Task.isCancelled,
                generation == self.metadataLoadGeneration
            else {
                return
            }

            for outcome in outcomes {
                switch outcome {
                case .loaded(let fileID, let result):
                    self.metadataByFileID[fileID] = result
                    self.metadataLoadErrors.removeValue(forKey: fileID)
                case .failed(let fileID, let message):
                    self.metadataLoadErrors[fileID] = message
                }
            }
            self.isLoadingMetadata = false

            let failures = self.selectedFiles.compactMap { file in
                self.metadataLoadErrors[file.id].map { "\(file.url.lastPathComponent): \($0)" }
            }
            if !failures.isEmpty {
                self.requestStatus(
                    title: "Some metadata could not be read",
                    message: failures.joined(separator: "\n")
                )
            }
        }
    }

    private static func readMetadata(
        _ tasks: [(MediaFile, any MetadataAdapter)]
    ) async -> [MetadataLoadOutcome] {
        await withTaskGroup(of: MetadataLoadOutcome.self) { group in
            for (file, adapter) in tasks {
                group.addTask {
                    do {
                        return .loaded(file.id, try await adapter.read(from: file.url))
                    } catch {
                        return .failed(file.id, error.localizedDescription)
                    }
                }
            }
            var outcomes: [MetadataLoadOutcome] = []
            for await outcome in group {
                outcomes.append(outcome)
            }
            return outcomes
        }
    }

    private func requestSave(after action: DeferredAction?) async {
        guard !isSaving, !isImporting, !isLossySaveConfirmationPresented else {
            metadataSaveLogger.warning(
                "Save request ignored: isSaving=\(self.isSaving, privacy: .public), isImporting=\(self.isImporting, privacy: .public), confirmationVisible=\(self.isLossySaveConfirmationPresented, privacy: .public)."
            )
            return
        }

        let dirtyFileCount = changesByFileID.values.filter { !$0.edits.isEmpty }.count
        let riskyFiles = filesList.compactMap { file -> (MediaFile, [MetadataPreservationIssue])? in
            guard let changes = changesByFileID[file.id], !changes.edits.isEmpty,
                let issues = metadataByFileID[file.id]?.preservationIssues,
                !issues.isEmpty
            else {
                return nil
            }
            return (file, issues)
        }
        metadataSaveLogger.info(
            "Save preparation: dirtyFileCount=\(dirtyFileCount, privacy: .public), riskyFileCount=\(riskyFiles.count, privacy: .public), deferredAction=\(action != nil, privacy: .public)."
        )
        if !riskyFiles.isEmpty {
            pendingLossySaveFileIDs = Set(riskyFiles.map(\.0.id))
            actionAfterLossySave = action
            let details = riskyFiles.flatMap { file, issues in
                issues.map { "\(file.url.lastPathComponent): \($0.description)" }
            }
            lossySaveConfirmationMessage =
                ([
                    "Saving these files may remove metadata that cannot be preserved:",
                    details.joined(separator: "\n"),
                    "Continue only if you accept this loss."
                ]).joined(separator: "\n\n")
            isLossySaveConfirmationPresented = true
            return
        }

        let saved = await savePendingChanges(
            presentSummary: action.map { _ in false } ?? true
        )
        if let action {
            if saved {
                await perform(action)
            } else if !statusMessage.isEmpty {
                isStatusPresented = true
            }
        }
    }

    private func savePendingChanges(
        presentSummary: Bool,
        allowLossyFileIDs: Set<String> = []
    ) async -> Bool {
        guard !isSaving else {
            metadataSaveLogger.warning("Save execution skipped because another save is active.")
            return false
        }
        let pending = filesList.compactMap {
            file -> (MediaFile, MetadataChanges, any MetadataAdapter)? in
            guard let changes = changesByFileID[file.id], !changes.edits.isEmpty else {
                return nil
            }
            return (file, changes, adapter(for: file))
        }
        guard !pending.isEmpty else {
            metadataSaveLogger.info("Save execution had no pending file changes.")
            return true
        }

        metadataSaveLogger.info(
            "Save execution started: fileCount=\(pending.count, privacy: .public), approvedRiskyFileCount=\(allowLossyFileIDs.count, privacy: .public)."
        )
        isSaving = true
        let outcomes = await Self.writeMetadata(
            pending,
            allowLossyFileIDs: allowLossyFileIDs
        )
        var lines: [String] = []
        var savedFileIDs: Set<String> = []
        for outcome in outcomes {
            switch outcome {
            case .saved(let fileID, let result, let refreshed, let refreshError):
                savedFileIDs.insert(fileID)
                let savedChanges = changesByFileID.removeValue(forKey: fileID)
                saveErrors.removeValue(forKey: fileID)
                if let refreshed {
                    metadataByFileID[fileID] = refreshed
                } else if let original = metadataByFileID[fileID],
                    let savedChanges
                {
                    metadataByFileID[fileID] = MetadataReadResult(
                        metadata: savedChanges.applying(to: original.metadata),
                        format: original.format,
                        preservationIssues: original.preservationIssues
                    )
                }

                var warnings = result.unsupportedFields.map {
                    "Unsupported field: \(String(describing: $0))"
                }
                warnings.append(
                    contentsOf: result.overriddenPreservationIssues.map(\.description)
                )
                if let refreshError {
                    warnings.append("Saved, but rereading failed: \(refreshError)")
                }
                let fileName = filesList.first { $0.id == fileID }?.url.lastPathComponent ?? fileID
                lines.append(
                    warnings.isEmpty
                        ? "\(fileName): saved."
                        : "\(fileName): saved with warnings — \(warnings.joined(separator: "; "))."
                )
            case .failed(let fileID, let message):
                saveErrors[fileID] = message
                let fileName = filesList.first { $0.id == fileID }?.url.lastPathComponent ?? fileID
                lines.append("\(fileName): failed — \(message)")
            }
        }

        pruneHistory(for: savedFileIDs)
        if changesByFileID.isEmpty {
            undoHistory = []
            redoHistory = []
        }
        isSaving = false
        let remainingDirtyFileCount = changesByFileID.values.filter { !$0.edits.isEmpty }.count
        metadataSaveLogger.info(
            "Save execution finished: savedFileCount=\(savedFileIDs.count, privacy: .public), remainingDirtyFileCount=\(remainingDirtyFileCount, privacy: .public), status=\(lines.joined(separator: " | "), privacy: .public)."
        )
        if presentSummary || !lines.isEmpty {
            requestStatus(
                title: lines.contains(where: { $0.contains(": failed —") })
                    ? "Save completed with issues"
                    : "Save complete",
                message: lines.joined(separator: "\n")
            )
            if !presentSummary {
                isStatusPresented = false
            }
        }
        return changesByFileID.isEmpty
    }

    private static func writeMetadata(
        _ pending: [(MediaFile, MetadataChanges, any MetadataAdapter)],
        allowLossyFileIDs: Set<String>
    ) async -> [MetadataSaveOutcome] {
        await withTaskGroup(of: MetadataSaveOutcome.self) { group in
            for (file, changes, adapter) in pending {
                group.addTask {
                    let fileName = file.url.lastPathComponent
                    metadataSaveLogger.info(
                        "Metadata write started: file=\(fileName, privacy: .public), format=\(String(describing: file.format), privacy: .public), editedFieldCount=\(changes.edits.count, privacy: .public), lossyOverride=\(allowLossyFileIDs.contains(file.id), privacy: .public)."
                    )
                    do {
                        let result = try await adapter.write(
                            changes,
                            to: file.url,
                            options: MetadataWriteOptions(
                                allowLossyReplacement: allowLossyFileIDs.contains(file.id)
                            )
                        )
                        metadataSaveLogger.info(
                            "Metadata write succeeded: file=\(fileName, privacy: .public), overriddenRiskCount=\(result.overriddenPreservationIssues.count, privacy: .public)."
                        )
                        do {
                            let refreshed = try await adapter.read(from: file.url)
                            metadataSaveLogger.info(
                                "Metadata reread succeeded: file=\(fileName, privacy: .public)."
                            )
                            return .saved(file.id, result, refreshed, nil)
                        } catch {
                            metadataSaveLogger.error(
                                "Metadata reread failed after write: file=\(fileName, privacy: .public), error=\(describe(error), privacy: .public)."
                            )
                            return .saved(
                                file.id,
                                result,
                                nil,
                                describe(error)
                            )
                        }
                    } catch {
                        metadataSaveLogger.error(
                            "Metadata write failed: file=\(fileName, privacy: .public), error=\(describe(error), privacy: .public)."
                        )
                        return .failed(file.id, describe(error))
                    }
                }
            }
            var outcomes: [MetadataSaveOutcome] = []
            for await outcome in group {
                outcomes.append(outcome)
            }
            return outcomes
        }
    }

    private nonisolated static func describe(_ error: Error) -> String {
        guard let adapterError = error as? MetadataAdapterError else {
            return error.localizedDescription
        }
        return switch adapterError {
        case .unsupportedFormat(let detail), .unsupportedTagVersion(let detail):
            detail
        case .unsupportedField(let field):
            "The field \(String(describing: field)) is not supported."
        case .invalidValue(let field, let detail):
            "Invalid \(String(describing: field)): \(detail)"
        case .dataLossRisk(let issues):
            "Saving was blocked to prevent data loss: "
                + issues.map(\.description).joined(separator: "; ")
        case .fileOperation(let detail):
            detail
        }
    }

    private func discardAllChanges() {
        changesByFileID = [:]
        undoHistory = []
        redoHistory = []
        saveErrors = [:]
        validationMessage = nil
    }

    private func apply(_ edit: MetadataEdit, for field: MetadataField) {
        let editsByID = Dictionary(
            uniqueKeysWithValues:
                selectedFileIDs
                .filter { metadataByFileID[$0] != nil }
                .map { ($0, [field: edit]) }
        )
        apply(editsByID: editsByID)
    }

    private func apply(edits: [MetadataField: MetadataEdit]) {
        let editsByID = Dictionary(
            uniqueKeysWithValues:
                selectedFileIDs
                .filter { metadataByFileID[$0] != nil }
                .map { ($0, edits) }
        )
        apply(editsByID: editsByID)
    }

    private func apply(editsByID: [String: [MetadataField: MetadataEdit]]) {
        guard !editsByID.isEmpty else {
            return
        }
        let previous = changesByFileID
        var updated = previous
        for (fileID, edits) in editsByID {
            var changes = updated[fileID] ?? MetadataChanges()
            for (field, edit) in edits {
                switch edit {
                case .set(let value):
                    changes.set(value, for: field)
                case .clear:
                    changes.clear(field)
                }
            }
            if changes.edits.isEmpty {
                updated.removeValue(forKey: fileID)
            } else {
                updated[fileID] = changes
            }
        }
        guard updated != previous else {
            return
        }
        undoHistory.append(previous)
        redoHistory = []
        changesByFileID = updated
        saveErrors = [:]
    }

    private func position(for field: MetadataField, fileID: String) -> MetadataPosition? {
        guard let result = metadataByFileID[fileID] else {
            return nil
        }
        let metadata = changesByFileID[fileID]?.applying(to: result.metadata) ?? result.metadata
        guard case .value(.position(let position)) = metadata[field] else {
            return nil
        }
        return position
    }

    private func commonState(for field: MetadataField) -> MetadataFieldState? {
        let states = selectedFileIDs.sorted().compactMap { fileID -> MetadataFieldState? in
            guard let result = metadataByFileID[fileID] else {
                return nil
            }
            let metadata = changesByFileID[fileID]?.applying(to: result.metadata) ?? result.metadata
            return metadata[field]
        }
        guard states.count == selectedFileIDs.count, let first = states.first else {
            return nil
        }
        return states.dropFirst().allSatisfy { $0 == first } ? first : nil
    }

    private func technicalText(
        for keyPath: KeyPath<TechnicalMetadata, UInt64?>
    ) -> String {
        let values = selectedFileIDs.sorted().compactMap { fileID in
            metadataByFileID[fileID].map { $0.metadata.technical[keyPath: keyPath] }
        }
        guard values.count == selectedFileIDs.count, let first = values.first else {
            return isLoadingMetadata ? "Loading…" : "—"
        }
        guard values.dropFirst().allSatisfy({ $0 == first }) else {
            return "Multiple values"
        }
        return first.map(String.init) ?? "—"
    }

    private func adapter(for file: MediaFile) -> any MetadataAdapter {
        file.format == .mp3 ? mp3Adapter : mp4Adapter
    }

    private func pruneHistory(for fileIDs: Set<String>) {
        guard !fileIDs.isEmpty else {
            return
        }
        undoHistory = undoHistory.map { $0.filter { !fileIDs.contains($0.key) } }
        redoHistory = redoHistory.map { $0.filter { !fileIDs.contains($0.key) } }
    }
}
