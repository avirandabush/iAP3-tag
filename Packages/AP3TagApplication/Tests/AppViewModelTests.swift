import AP3TagAdapters
import AP3TagDomain
import AP3TagLibrary
import Foundation
import Observation
import XCTest

@testable import AP3TagApplication

final class AppViewModelTests: XCTestCase {
    @MainActor
    func testEditingInvalidatesObservationOfSaveAvailability() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "Track.mp3")
        try writeValidMP3(to: file)

        let adapter = TestMetadataAdapter(
            recorder: MetadataAdapterRecorder(
                initialMetadata: MediaMetadata(fields: [.title: .value(.text("Original"))])
            )
        )
        let viewModel = AppViewModel(mp3Adapter: adapter, mp4Adapter: adapter)
        await viewModel.requestImport([file])
        await viewModel.waitForPendingOperations()

        let invalidation = ObservationInvalidationRecorder()
        withObservationTracking {
            _ = viewModel.hasUnsavedChanges
        } onChange: {
            Task { await invalidation.recordInvalidation() }
        }
        viewModel.setText("Edited", for: .title)
        await Task.yield()

        let didInvalidate = await invalidation.didInvalidate
        XCTAssertTrue(didInvalidate)
        XCTAssertTrue(viewModel.hasUnsavedChanges)
    }

    @MainActor
    func testUndoRedoAndSaveCommitEditsThroughAdapter() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "Track.mp3")
        try writeValidMP3(to: file)

        let initial = MediaMetadata(fields: [.title: .value(.text("Original"))])
        let recorder = MetadataAdapterRecorder(initialMetadata: initial)
        let adapter = TestMetadataAdapter(recorder: recorder)
        let viewModel = AppViewModel(mp3Adapter: adapter, mp4Adapter: adapter)
        await viewModel.requestImport([file])
        await viewModel.waitForPendingOperations()

        let initialTitle = viewModel.text(for: .title)
        XCTAssertEqual(initialTitle, "Original")
        viewModel.setText("Edited", for: .title)
        let isDirtyAfterEdit = viewModel.hasUnsavedChanges
        XCTAssertTrue(isDirtyAfterEdit)
        viewModel.undo()
        let isDirtyAfterUndo = viewModel.hasUnsavedChanges
        XCTAssertFalse(isDirtyAfterUndo)
        viewModel.redo()
        let isDirtyAfterRedo = viewModel.hasUnsavedChanges
        XCTAssertTrue(isDirtyAfterRedo)

        await viewModel.saveChanges()

        let savedMetadata = await recorder.metadata(for: file)
        XCTAssertEqual(savedMetadata[.title], .value(.text("Edited")))
        let isDirtyAfterSave = viewModel.hasUnsavedChanges
        let isStillSaving = viewModel.isSaving
        XCTAssertFalse(isDirtyAfterSave)
        XCTAssertFalse(isStillSaving)
    }

    @MainActor
    func testChangingSelectionWithUnsavedEditsRequiresDecision() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let firstFile = directory.appending(path: "First.mp3")
        let secondFile = directory.appending(path: "Second.mp3")
        try writeValidMP3(to: firstFile)
        try writeValidMP3(to: secondFile)

        let initial = MediaMetadata(fields: [.title: .value(.text("Original"))])
        let adapter = TestMetadataAdapter(
            recorder: MetadataAdapterRecorder(initialMetadata: initial)
        )
        let viewModel = AppViewModel(mp3Adapter: adapter, mp4Adapter: adapter)
        await viewModel.requestImport([firstFile, secondFile])
        await viewModel.waitForPendingOperations()
        let firstID = try XCTUnwrap(viewModel.selectedFileIDs.first)
        let secondID = try XCTUnwrap(viewModel.filesList.first { $0.id != firstID }?.id)

        viewModel.setText("Unsaved", for: .title)
        viewModel.requestSelection([secondID])

        let isPromptPresented = viewModel.isUnsavedChangesPresented
        let selectionBeforeDecision = viewModel.selectedFileIDs
        XCTAssertTrue(isPromptPresented)
        XCTAssertEqual(selectionBeforeDecision, [firstID])
        await viewModel.resolveUnsavedChanges(.discard)
        await viewModel.waitForPendingOperations()

        let selectionAfterDecision = viewModel.selectedFileIDs
        let isStillDirty = viewModel.hasUnsavedChanges
        XCTAssertEqual(selectionAfterDecision, [secondID])
        XCTAssertFalse(isStillDirty)
    }

    @MainActor
    func testLossySaveRequiresConfirmationBeforeChangingSelection() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let firstFile = directory.appending(path: "First.mp3")
        let secondFile = directory.appending(path: "Second.mp3")
        try writeValidMP3(to: firstFile)
        try writeValidMP3(to: secondFile)

        let preservationIssue = MetadataPreservationIssue(
            description: "The ID3v2 writer does not retain track or disc totals."
        )
        let recorder = MetadataAdapterRecorder(
            initialMetadata: MediaMetadata(fields: [.title: .value(.text("Original"))])
        )
        let adapter = TestMetadataAdapter(
            recorder: recorder,
            preservationIssuesByFileName: ["First.mp3": [preservationIssue]]
        )
        let viewModel = AppViewModel(mp3Adapter: adapter, mp4Adapter: adapter)
        await viewModel.requestImport([firstFile, secondFile])
        await viewModel.waitForPendingOperations()
        let firstID = try XCTUnwrap(viewModel.selectedFileIDs.first)
        let secondID = try XCTUnwrap(viewModel.filesList.first { $0.id != firstID }?.id)

        viewModel.setText("Edited", for: .title)
        viewModel.requestSelection([secondID])
        await viewModel.resolveUnsavedChanges(.save)

        let confirmationPresented = viewModel.isLossySaveConfirmationPresented
        let confirmationMessage = viewModel.lossySaveConfirmationMessage
        let selectionBeforeConfirmation = viewModel.selectedFileIDs
        let metadataBeforeConfirmation = await recorder.metadata(for: firstFile)
        XCTAssertTrue(confirmationPresented)
        XCTAssertTrue(confirmationMessage.contains("First.mp3"))
        XCTAssertTrue(confirmationMessage.contains(preservationIssue.description))
        XCTAssertEqual(selectionBeforeConfirmation, [firstID])
        XCTAssertEqual(metadataBeforeConfirmation[.title], .value(.text("Original")))

        await viewModel.resolveLossySaveConfirmation(false)
        let selectionAfterCancel = viewModel.selectedFileIDs
        let stillDirtyAfterCancel = viewModel.hasUnsavedChanges
        let metadataAfterCancel = await recorder.metadata(for: firstFile)
        XCTAssertEqual(selectionAfterCancel, [firstID])
        XCTAssertTrue(stillDirtyAfterCancel)
        XCTAssertEqual(metadataAfterCancel[.title], .value(.text("Original")))

        viewModel.requestSelection([secondID])
        await viewModel.resolveUnsavedChanges(.save)
        XCTAssertTrue(viewModel.isLossySaveConfirmationPresented)
        viewModel.isLossySaveConfirmationPresented = false
        await viewModel.resolveLossySaveConfirmation(true)
        await viewModel.waitForPendingOperations()

        let metadataAfterConfirmation = await recorder.metadata(for: firstFile)
        let lossyReplacementWasAllowed = await recorder.lossyReplacementWasAllowed(for: firstFile)
        XCTAssertEqual(viewModel.selectedFileIDs, [secondID])
        XCTAssertEqual(metadataAfterConfirmation[.title], .value(.text("Edited")))
        XCTAssertTrue(lossyReplacementWasAllowed)
        XCTAssertFalse(viewModel.hasUnsavedChanges)
    }

    @MainActor
    func testLossyBulkSaveOverridesOnlyFilesWithKnownRisks() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let riskyFile = directory.appending(path: "Risky.mp3")
        let safeFile = directory.appending(path: "Safe.mp3")
        try writeValidMP3(to: riskyFile)
        try writeValidMP3(to: safeFile)

        let issue = MetadataPreservationIssue(
            description: "The ID3v2 writer does not retain track or disc totals."
        )
        let recorder = MetadataAdapterRecorder(
            initialMetadata: MediaMetadata(fields: [.title: .value(.text("Original"))])
        )
        let adapter = TestMetadataAdapter(
            recorder: recorder,
            preservationIssuesByFileName: ["Risky.mp3": [issue]]
        )
        let viewModel = AppViewModel(mp3Adapter: adapter, mp4Adapter: adapter)
        await viewModel.requestImport([riskyFile, safeFile])
        await viewModel.waitForPendingOperations()
        viewModel.requestSelection(Set(viewModel.filesList.map(\.id)))
        await viewModel.waitForPendingOperations()

        viewModel.setText("Bulk edit", for: .title)
        await viewModel.saveChanges()
        XCTAssertTrue(viewModel.isLossySaveConfirmationPresented)
        XCTAssertTrue(viewModel.lossySaveConfirmationMessage.contains("Risky.mp3"))
        XCTAssertFalse(viewModel.lossySaveConfirmationMessage.contains("Safe.mp3"))

        await viewModel.resolveLossySaveConfirmation(true)

        let riskyWriteWasAllowed = await recorder.lossyReplacementWasAllowed(for: riskyFile)
        let safeWriteWasAllowed = await recorder.lossyReplacementWasAllowed(for: safeFile)
        let riskyMetadata = await recorder.metadata(for: riskyFile)
        let safeMetadata = await recorder.metadata(for: safeFile)
        XCTAssertTrue(riskyWriteWasAllowed)
        XCTAssertFalse(safeWriteWasAllowed)
        XCTAssertEqual(riskyMetadata[.title], .value(.text("Bulk edit")))
        XCTAssertEqual(safeMetadata[.title], .value(.text("Bulk edit")))
    }

    @MainActor
    func testStaleMetadataReadCannotReplaceNewSelectionState() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let firstFile = directory.appending(path: "First.mp3")
        let secondFile = directory.appending(path: "Second.mp3")
        try writeValidMP3(to: firstFile)
        try writeValidMP3(to: secondFile)

        let initialMetadata = MediaMetadata(fields: [.title: .value(.text("Default"))])
        let recorder = MetadataAdapterRecorder(
            initialMetadata: initialMetadata,
            metadataByFileName: [
                "First.mp3": MediaMetadata(fields: [.title: .value(.text("First"))]),
                "Second.mp3": MediaMetadata(fields: [.title: .value(.text("Second"))])
            ]
        )
        let adapter = TestMetadataAdapter(
            recorder: recorder,
            readDelays: ["First.mp3": .milliseconds(150)]
        )
        let viewModel = AppViewModel(mp3Adapter: adapter, mp4Adapter: adapter)

        await viewModel.requestImport([firstFile, secondFile])
        let firstID = try XCTUnwrap(viewModel.selectedFileIDs.first)
        let secondID = try XCTUnwrap(viewModel.filesList.first { $0.id != firstID }?.id)
        viewModel.requestSelection([secondID])
        await viewModel.waitForPendingOperations()
        try await Task.sleep(for: .milliseconds(200))

        let selectedIDs = viewModel.selectedFileIDs
        let displayedTitle = viewModel.text(for: .title)
        let staleReadError = viewModel.metadataLoadErrors[firstID]
        XCTAssertEqual(selectedIDs, [secondID])
        XCTAssertEqual(displayedTitle, "Second")
        XCTAssertNil(staleReadError)
    }

    @MainActor
    func testMetadataReadFailuresAreSurfacedForSelectedFiles() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "Unreadable.mp3")
        try writeValidMP3(to: file)

        let initial = MediaMetadata(fields: [.title: .value(.text("Original"))])
        let adapter = TestMetadataAdapter(
            recorder: MetadataAdapterRecorder(initialMetadata: initial),
            failingReadFileNames: ["Unreadable.mp3"]
        )
        let viewModel = AppViewModel(mp3Adapter: adapter, mp4Adapter: adapter)
        await viewModel.requestImport([file])
        await viewModel.waitForPendingOperations()

        let fileID = try XCTUnwrap(viewModel.selectedFileIDs.first)
        let readError = viewModel.metadataLoadErrors[fileID]
        let statusPresented = viewModel.isStatusPresented
        let statusTitle = viewModel.statusTitle
        let statusMessage = viewModel.statusMessage
        XCTAssertEqual(readError, "Simulated read failure.")
        XCTAssertTrue(statusPresented)
        XCTAssertEqual(statusTitle, "Some metadata could not be read")
        XCTAssertTrue(statusMessage.contains("Unreadable.mp3: Simulated read failure."))
    }

    @MainActor
    func testBulkSaveContinuesAndKeepsFailedFileChangesDirty() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let firstFile = directory.appending(path: "First.mp3")
        let failingFile = directory.appending(path: "Failure.mp3")
        try writeValidMP3(to: firstFile)
        try writeValidMP3(to: failingFile)

        let initial = MediaMetadata(fields: [.title: .value(.text("Original"))])
        let recorder = MetadataAdapterRecorder(
            initialMetadata: initial,
            failingFileNames: ["Failure.mp3"]
        )
        let adapter = TestMetadataAdapter(recorder: recorder)
        let viewModel = AppViewModel(mp3Adapter: adapter, mp4Adapter: adapter)
        await viewModel.requestImport([firstFile, failingFile])
        await viewModel.waitForPendingOperations()
        viewModel.requestSelection(Set(viewModel.filesList.map(\.id)))
        await viewModel.waitForPendingOperations()

        viewModel.setText("Bulk edit", for: .title)
        await viewModel.saveChanges()

        let isDirtyAfterPartialSave = viewModel.hasUnsavedChanges
        let errors = viewModel.saveErrors
        let statusPresented = viewModel.isStatusPresented
        let statusTitle = viewModel.statusTitle
        let statusMessage = viewModel.statusMessage
        XCTAssertTrue(isDirtyAfterPartialSave)
        XCTAssertEqual(errors.count, 1)
        XCTAssertEqual(errors.values.first, "Simulated write failure.")
        XCTAssertTrue(statusPresented)
        XCTAssertEqual(statusTitle, "Save completed with issues")
        XCTAssertTrue(statusMessage.contains("First.mp3: saved."))
        XCTAssertTrue(statusMessage.contains("Failure.mp3: failed — Simulated write failure."))
        let savedFirstMetadata = await recorder.metadata(for: firstFile)
        let unchangedFailingMetadata = await recorder.metadata(for: failingFile)
        XCTAssertEqual(savedFirstMetadata[.title], .value(.text("Bulk edit")))
        XCTAssertEqual(unchangedFailingMetadata[.title], .value(.text("Original")))
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        return directory
    }

    private func writeValidMP3(to url: URL) throws {
        let frameHeader: [UInt8] = [0xFF, 0xFB, 0x90, 0x64]
        try Data(frameHeader + Array(repeating: 0, count: 413)).write(to: url)
    }
}

private actor MetadataAdapterRecorder {
    private var metadataByPath: [String: MediaMetadata]
    private var lossyReplacementByPath: [String: Bool] = [:]
    private let failingFileNames: Set<String>
    private let metadataByFileName: [String: MediaMetadata]

    init(
        initialMetadata: MediaMetadata,
        failingFileNames: Set<String> = [],
        metadataByFileName: [String: MediaMetadata] = [:]
    ) {
        metadataByPath = [:]
        self.failingFileNames = failingFileNames
        self.metadataByFileName = metadataByFileName
        initialValue = initialMetadata
    }

    private let initialValue: MediaMetadata

    func metadata(for url: URL) -> MediaMetadata {
        metadataByPath[key(for: url)] ?? metadataByFileName[url.lastPathComponent] ?? initialValue
    }

    func save(
        _ changes: MetadataChanges,
        to url: URL,
        options: MetadataWriteOptions
    ) throws {
        guard !failingFileNames.contains(url.lastPathComponent) else {
            throw TestMetadataAdapterError.writeFailure
        }
        let path = key(for: url)
        lossyReplacementByPath[path] = options.allowLossyReplacement
        metadataByPath[path] = changes.applying(to: metadataByPath[path] ?? initialValue)
    }

    func lossyReplacementWasAllowed(for url: URL) -> Bool {
        lossyReplacementByPath[key(for: url)] ?? false
    }

    private func key(for url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.absoluteString
    }
}

private struct TestMetadataAdapter: MetadataAdapter {
    let capabilities = MetadataAdapterCapabilities(
        readableFields: [.title],
        writableFields: [.title]
    )
    let recorder: MetadataAdapterRecorder
    var readDelays: [String: Duration] = [:]
    var failingReadFileNames: Set<String> = []
    var preservationIssuesByFileName: [String: [MetadataPreservationIssue]] = [:]

    func format(for url: URL) -> MetadataFileFormat {
        .mp3
    }

    func read(from url: URL) async throws -> MetadataReadResult {
        if failingReadFileNames.contains(url.lastPathComponent) {
            throw TestMetadataAdapterError.readFailure
        }
        if let delay = readDelays[url.lastPathComponent] {
            await Task.detached {
                try? await Task.sleep(for: delay)
            }.value
        }
        return MetadataReadResult(
            metadata: await recorder.metadata(for: url),
            format: .mp3,
            preservationIssues: preservationIssuesByFileName[url.lastPathComponent] ?? []
        )
    }

    func write(
        _ changes: MetadataChanges,
        to url: URL,
        options: MetadataWriteOptions
    ) async throws -> MetadataWriteResult {
        let issues = preservationIssuesByFileName[url.lastPathComponent] ?? []
        guard issues.isEmpty || options.allowLossyReplacement else {
            throw MetadataAdapterError.dataLossRisk(issues)
        }
        try await recorder.save(changes, to: url, options: options)
        return MetadataWriteResult(
            overriddenPreservationIssues: options.allowLossyReplacement ? issues : []
        )
    }
}

private actor ObservationInvalidationRecorder {
    private(set) var didInvalidate = false

    func recordInvalidation() {
        didInvalidate = true
    }
}

private enum TestMetadataAdapterError: Error, LocalizedError, Sendable {
    case writeFailure
    case readFailure

    var errorDescription: String? {
        switch self {
        case .writeFailure:
            "Simulated write failure."
        case .readFailure:
            "Simulated read failure."
        }
    }
}
