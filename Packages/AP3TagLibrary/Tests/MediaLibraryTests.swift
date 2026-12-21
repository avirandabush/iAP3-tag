import Foundation
import XCTest

@testable import AP3TagLibrary

final class MediaLibraryTests: XCTestCase {
    func testRecursiveImportFiltersDeduplicatesAndOrdersFiles() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let album = directory.appending(path: "Album", directoryHint: .isDirectory)
        let nested = album.appending(path: "Nested", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let alpha = album.appending(path: "Alpha.m4a")
        let beta = nested.appending(path: "Beta.mp4")
        let zeta = directory.appending(path: "Zeta.mp3")
        let textFile = directory.appending(path: "notes.txt")
        try writeValidMP4(to: alpha, brand: "M4A ")
        try writeValidMP4(to: beta, brand: "isom")
        try writeValidMP3(to: zeta)
        try Data("notes".utf8).write(to: textFile)

        let library = MediaLibrary()
        let report = try await library.importSources(
            [directory, alpha],
            choice: .replace
        )
        let snapshot = await library.snapshot()

        XCTAssertEqual(report.outcome, .completed)
        XCTAssertEqual(report.addedFiles.count, 3)
        XCTAssertEqual(
            snapshot.files.map(\.id),
            [
                MediaFile(url: alpha, format: .m4a).id,
                MediaFile(url: beta, format: .mp4).id,
                MediaFile(url: zeta, format: .mp3).id
            ]
        )
        XCTAssertEqual(snapshot.selectedFileIDs, [snapshot.files[0].id])
        XCTAssertEqual(
            report.skippedFiles.map { $0.url.resolvingSymlinksInPath().path },
            [
                textFile.resolvingSymlinksInPath().path
            ])
        XCTAssertEqual(report.skippedFiles.first?.kind, .unsupportedFormat)
    }

    func testAddReplaceAndCancelPreserveLibrarySemantics() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let firstFile = directory.appending(path: "First.mp3")
        let secondFile = directory.appending(path: "Second.m4a")
        try writeValidMP3(to: firstFile)
        try writeValidMP4(to: secondFile, brand: "M4A ")
        let library = MediaLibrary()

        _ = try await library.importSources([firstFile], choice: .replace)
        _ = try await library.importSources([secondFile], choice: .add)
        var snapshot = await library.snapshot()
        XCTAssertEqual(snapshot.files.map(\.url), [firstFile, secondFile])
        XCTAssertEqual(snapshot.selectedFileIDs, [snapshot.files[0].id])
        try await library.setSelection(Set(snapshot.files.map(\.id)))
        snapshot = await library.snapshot()
        XCTAssertEqual(snapshot.selectedFileIDs, Set(snapshot.files.map(\.id)))

        let cancelledReport = try await library.importSources(
            [secondFile],
            choice: .cancel
        )
        XCTAssertEqual(cancelledReport.outcome, .cancelled)
        let cancelledSnapshot = await library.snapshot()
        XCTAssertEqual(cancelledSnapshot, snapshot)

        _ = try await library.importSources([secondFile], choice: .replace)
        snapshot = await library.snapshot()
        XCTAssertEqual(snapshot.files.map(\.url), [secondFile])
        XCTAssertEqual(snapshot.selectedFileIDs, [snapshot.files[0].id])
    }

    func testMalformedSupportedFilesAreReportedAndSelectionIsValidated() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let malformedFile = directory.appending(path: "Broken.mp4")
        try Data("not an mp4".utf8).write(to: malformedFile)
        let library = MediaLibrary()
        let report = try await library.importSources([malformedFile], choice: .replace)

        XCTAssertTrue(report.addedFiles.isEmpty)
        XCTAssertEqual(report.skippedFiles.count, 1)
        XCTAssertEqual(report.skippedFiles[0].kind, .malformedMedia)
        let snapshot = await library.snapshot()
        XCTAssertTrue(snapshot.files.isEmpty)

        do {
            try await library.setSelection(["missing-file"])
            XCTFail("Expected selection of an unknown file to fail.")
        } catch {
            XCTAssertEqual(
                error as? MediaLibraryError,
                .unknownSelectedFiles(["missing-file"])
            )
        }
    }

    func testEmptyFolderAndUnavailableSourceAreReportedWithoutPartialImport() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let existingFile = directory.appending(path: "Existing.mp3")
        let emptyFolder = directory.appending(path: "Empty", directoryHint: .isDirectory)
        let missingFile = directory.appending(path: "Missing.m4a")
        try writeValidMP3(to: existingFile)
        try FileManager.default.createDirectory(at: emptyFolder, withIntermediateDirectories: true)

        let library = MediaLibrary()
        _ = try await library.importSources([existingFile], choice: .replace)
        let report = try await library.importSources(
            [emptyFolder, missingFile],
            choice: .replace
        )
        let snapshot = await library.snapshot()

        XCTAssertTrue(snapshot.files.isEmpty)
        XCTAssertEqual(report.libraryFileCount, 0)
        XCTAssertEqual(report.skippedFiles.map(\.url.lastPathComponent), ["Missing.m4a"])
        XCTAssertEqual(report.skippedFiles.first?.kind, .unreadable)
    }

    func testCancellationDoesNotModifyExistingLibrary() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let existingFile = directory.appending(path: "Existing.mp3")
        try writeValidMP3(to: existingFile)
        let library = MediaLibrary()
        _ = try await library.importSources([existingFile], choice: .replace)
        let before = await library.snapshot()

        let cancelledTask = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await library.importSources([directory], choice: .replace)
        }
        do {
            _ = try await cancelledTask.value
            XCTFail("Expected a cancelled import to throw.")
        } catch is CancellationError {
        }

        let after = await library.snapshot()
        XCTAssertEqual(after, before)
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

    private func writeValidMP4(to url: URL, brand: String) throws {
        var payload = Data(brand.utf8)
        payload.append(contentsOf: [0, 0, 0, 0])
        payload.append(contentsOf: Data(brand.utf8))

        let atomSize = UInt32(payload.count + 8)
        var file = Data([
            UInt8((atomSize >> 24) & 0xFF),
            UInt8((atomSize >> 16) & 0xFF),
            UInt8((atomSize >> 8) & 0xFF),
            UInt8(atomSize & 0xFF)
        ])
        file.append(contentsOf: Data("ftyp".utf8))
        file.append(payload)
        try file.write(to: url)
    }
}
