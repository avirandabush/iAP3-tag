import AP3TagAdapters
import AP3TagDomain
import AudioMarker
import Foundation
import XCTest

final class MP3MetadataAdapterTests: XCTestCase {
    func testReadEditAndPreserveUnknownID3FrameAndVersion() async throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let info = AudioFileInfo(metadata: AudioMetadata(title: "Before"))
        let tag = ID3TagBuilder(version: .v2_3).buildTag(
            from: info,
            unknownFrames: [.unknown(id: "XZZZ", data: Data([1, 2, 3]))],
            padding: 0
        )
        try (tag + Data([0xFF, 0xFB, 0x90, 0x64])).write(to: url)

        let adapter = MP3MetadataAdapter()
        let initial = try await adapter.read(from: url)
        XCTAssertEqual(initial.metadata[.title], .value(.text("Before")))

        var changes = MetadataChanges()
        changes.set(.text("After"), for: .title)
        _ = try await adapter.write(changes, to: url)

        let result = try await adapter.read(from: url)
        XCTAssertEqual(result.metadata[.title], .value(.text("After")))
        let (header, frames) = try ID3Reader().readRawFrames(from: url)
        XCTAssertEqual(header.version, .v2_3)
        XCTAssertTrue(frames.contains(.unknown(id: "XZZZ", data: Data([1, 2, 3]))))
    }

    func testID3V1FallbackIsUpdatedAndAFirstID3V2TagUsesVersion24() async throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }

        var tag = Data(repeating: 0, count: 128)
        tag.replaceSubrange(0..<3, with: Data("TAG".utf8))
        tag.replaceSubrange(3..<6, with: Data("Old".utf8))
        tag[127] = 17
        try (Data(repeating: 0xAB, count: 200) + tag).write(to: url)

        let adapter = MP3MetadataAdapter()
        let initial = try await adapter.read(from: url)
        XCTAssertEqual(initial.metadata[.title], .value(.text("Old")))
        XCTAssertEqual(initial.metadata[.genre], .value(.text("Rock")))

        var changes = MetadataChanges()
        changes.set(.text("New"), for: .title)
        _ = try await adapter.write(changes, to: url)

        let result = try await adapter.read(from: url)
        XCTAssertEqual(result.metadata[.title], .value(.text("New")))
        let (header, _) = try ID3Reader().readRawFrames(from: url)
        XCTAssertEqual(header.version, .v2_4)

        let file = try Data(contentsOf: url)
        let id3v1 = Array(file.suffix(128))
        XCTAssertEqual(Array(id3v1.prefix(3)), Array("TAG".utf8))
        XCTAssertEqual(Array(id3v1[3..<6]), Array("New".utf8))
    }

    func testTrackTotalsBlockRiskyWriteByDefault() async throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let tag = ID3TagBuilder(version: .v2_4).buildTag(
            from: AudioFileInfo(),
            unknownFrames: [.text(id: "TRCK", text: "2/12")],
            padding: 0
        )
        try (tag + Data([0xFF, 0xFB, 0x90, 0x64])).write(to: url)

        var changes = MetadataChanges()
        changes.set(.text("After"), for: .title)
        do {
            _ = try await MP3MetadataAdapter().write(changes, to: url)
            XCTFail("Expected a data-loss safeguard error.")
        } catch let error as MetadataAdapterError {
            guard case .dataLossRisk = error else {
                return XCTFail("Unexpected adapter error: \(error)")
            }
        }
    }

    func testExplicitLossyReplacementWritesSupportedFieldsAndReportsPreservationRisks() async throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let tag = ID3TagBuilder(version: .v2_4).buildTag(
            from: AudioFileInfo(metadata: AudioMetadata(title: "Before")),
            unknownFrames: [
                .text(id: "TLEN", text: "12345"),
                .text(id: "TRCK", text: "2/12")
            ],
            padding: 0
        )
        try (tag + Data([0xFF, 0xFB, 0x90, 0x64])).write(to: url)

        let adapter = MP3MetadataAdapter()
        let initial = try await adapter.read(from: url)
        XCTAssertEqual(initial.preservationIssues.count, 2)

        var changes = MetadataChanges()
        changes.set(.text("After"), for: .title)
        let writeResult = try await adapter.write(
            changes,
            to: url,
            options: MetadataWriteOptions(allowLossyReplacement: true)
        )

        let updated = try await adapter.read(from: url)
        XCTAssertEqual(updated.metadata[.title], .value(.text("After")))
        XCTAssertEqual(writeResult.overriddenPreservationIssues, initial.preservationIssues)
    }

    func testExistingV24WinsConflictsAndBothVersionsAreUpdated() async throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let v2 = ID3TagBuilder(version: .v2_4).buildTag(
            from: AudioFileInfo(metadata: AudioMetadata(title: "V2 title")),
            padding: 0
        )
        var v1 = Data(repeating: 0, count: 128)
        v1.replaceSubrange(0..<3, with: Data("TAG".utf8))
        v1.replaceSubrange(3..<11, with: Data("V1 title".utf8))
        v1[127] = 255
        try (v2 + Data([0xFF, 0xFB, 0x90, 0x64]) + v1).write(to: url)

        let adapter = MP3MetadataAdapter()
        let initial = try await adapter.read(from: url)
        XCTAssertEqual(initial.metadata[.title], .value(.text("V2 title")))

        var changes = MetadataChanges()
        changes.set(.text("Updated"), for: .title)
        _ = try await adapter.write(changes, to: url)

        let result = try await adapter.read(from: url)
        XCTAssertEqual(result.metadata[.title], .value(.text("Updated")))
        let file = Array(try Data(contentsOf: url).suffix(128))
        XCTAssertEqual(Array(file[3..<10]), Array("Updated".utf8))
        let (header, _) = try ID3Reader().readRawFrames(from: url)
        XCTAssertEqual(header.version, .v2_4)
    }

    func testFullRecordingDateBlocksWriteByDefault() async throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let tag = ID3TagBuilder(version: .v2_4).buildTag(
            from: AudioFileInfo(),
            unknownFrames: [.text(id: "TDRC", text: "2020-10-31")],
            padding: 0
        )
        try (tag + Data([0xFF, 0xFB, 0x90, 0x64])).write(to: url)

        let result = try await MP3MetadataAdapter().read(from: url)
        XCTAssertEqual(result.metadata[.releaseDate], .value(.date("2020-10-31")))
        var changes = MetadataChanges()
        changes.set(.text("Title"), for: .title)
        do {
            _ = try await MP3MetadataAdapter().write(changes, to: url)
            XCTFail("Expected a data-loss safeguard error.")
        } catch let error as MetadataAdapterError {
            guard case .dataLossRisk = error else {
                return XCTFail("Unexpected adapter error: \(error)")
            }
        }
    }

    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).mp3")
    }
}
