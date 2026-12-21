import AP3TagAdapters
import AP3TagDomain
import AudioMarker
import Foundation
import XCTest

final class MP4MetadataAdapterTests: XCTestCase {
    func testMetadataWritePreservesVideoTrackAndMediaData() async throws {
        let url = temporaryURL(extension: "mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        let builder = MP4AtomBuilder()
        let movie = makeMovie(builder: builder, brand: "mp42", videoTrack: true)
        let originalMediaData = Data([0x01, 0x02, 0x03, 0x04])
        var file = movie
        file.append(builder.buildAtom(type: "mdat", data: originalMediaData))
        try file.write(to: url)

        let adapter = MP4MetadataAdapter()
        var changes = MetadataChanges()
        changes.set(.text("A new title"), for: .title)
        _ = try await adapter.write(changes, to: url)

        let result = try await adapter.read(from: url)
        XCTAssertEqual(result.metadata[.title], .value(.text("A new title")))
        let atoms = try MP4Reader().readAtoms(from: url)
        let moov = try XCTUnwrap(atoms.first(where: { $0.type == "moov" }))
        XCTAssertEqual(moov.children(ofType: "trak").count, 1)
        let mdat = try XCTUnwrap(atoms.first(where: { $0.type == "mdat" }))
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: mdat.dataOffset)
        XCTAssertEqual(try handle.read(upToCount: originalMediaData.count), originalMediaData)
    }

    func testUnknownTopLevelAtomBlocksWriteByDefault() async throws {
        let url = temporaryURL(extension: "m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        let builder = MP4AtomBuilder()
        var file = makeMovie(builder: builder, brand: "M4A ", videoTrack: false)
        file.append(builder.buildAtom(type: "mdat", data: Data([0, 1, 2])))
        file.append(builder.buildAtom(type: "free", data: Data([3, 4])))
        try file.write(to: url)

        let adapter = MP4MetadataAdapter()
        let readResult = try await adapter.read(from: url)
        XCTAssertFalse(readResult.preservationIssues.isEmpty)

        var changes = MetadataChanges()
        changes.set(.text("Title"), for: .title)
        do {
            _ = try await adapter.write(changes, to: url)
            XCTFail("Expected a data-loss safeguard error.")
        } catch let error as MetadataAdapterError {
            guard case .dataLossRisk = error else {
                return XCTFail("Unexpected adapter error: \(error)")
            }
        }
        let unchangedAtoms = try MP4Reader().readAtoms(from: url)
        XCTAssertTrue(unchangedAtoms.contains(where: { $0.type == "free" }))

        let overridden = try await adapter.write(
            changes,
            to: url,
            options: MetadataWriteOptions(allowLossyReplacement: true)
        )
        XCTAssertFalse(overridden.overriddenPreservationIssues.isEmpty)
        let rewrittenAtoms = try MP4Reader().readAtoms(from: url)
        XCTAssertFalse(rewrittenAtoms.contains(where: { $0.type == "free" }))
    }

    func testTrackTotalIsReadAndBlocksLossyWrite() async throws {
        let url = temporaryURL(extension: "m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        let builder = MP4AtomBuilder()
        let positionData = Data([0, 0, 0, 2, 0, 12, 0, 0])
        let trackValue = builder.buildDataAtom(typeIndicator: 0, value: positionData)
        let trackItem = builder.buildContainerAtom(type: "trkn", children: [trackValue])
        var file = makeMovie(
            builder: builder,
            brand: "M4A ",
            videoTrack: false,
            extraItems: [trackItem]
        )
        file.append(builder.buildAtom(type: "mdat", data: Data([0, 1, 2])))
        try file.write(to: url)

        let adapter = MP4MetadataAdapter()
        let result = try await adapter.read(from: url)
        XCTAssertEqual(
            result.metadata[.trackPosition],
            .value(.position(MetadataPosition(part: 2, total: 12)))
        )
        do {
            var changes = MetadataChanges()
            changes.set(.text("Title"), for: .title)
            _ = try await adapter.write(changes, to: url)
            XCTFail("Expected a data-loss safeguard error.")
        } catch let error as MetadataAdapterError {
            guard case .dataLossRisk = error else {
                return XCTFail("Unexpected adapter error: \(error)")
            }
        }
    }

    func testFullReleaseDateBlocksWriteByDefault() async throws {
        let url = temporaryURL(extension: "m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        let builder = MP4AtomBuilder()
        let date = builder.buildMetadataItem(
            type: "\u{00A9}day",
            typeIndicator: 1,
            value: Data("2020-10-31".utf8)
        )
        var file = makeMovie(
            builder: builder,
            brand: "M4A ",
            videoTrack: false,
            extraItems: [date]
        )
        file.append(builder.buildAtom(type: "mdat", data: Data([0, 1, 2])))
        try file.write(to: url)

        let adapter = MP4MetadataAdapter()
        let result = try await adapter.read(from: url)
        XCTAssertEqual(result.metadata[.releaseDate], .value(.date("2020-10-31")))
        var changes = MetadataChanges()
        changes.set(.text("Title"), for: .title)
        do {
            _ = try await adapter.write(changes, to: url)
            XCTFail("Expected a data-loss safeguard error.")
        } catch let error as MetadataAdapterError {
            guard case .dataLossRisk = error else {
                return XCTFail("Unexpected adapter error: \(error)")
            }
        }
    }

    private func makeMovie(
        builder: MP4AtomBuilder,
        brand: String,
        videoTrack: Bool,
        extraItems: [Data] = []
    ) -> Data {
        var ftypPayload = Data(brand.utf8)
        ftypPayload.append(Data([0, 0, 0, 0]))
        ftypPayload.append(Data(brand.utf8))
        let ftyp = builder.buildAtom(type: "ftyp", data: ftypPayload)

        var movieHeader = Data([0, 0, 0, 0])
        movieHeader.append(Data(repeating: 0, count: 8))
        movieHeader.append(bigEndianBytes(1_000))
        movieHeader.append(bigEndianBytes(10_000))
        movieHeader.append(Data(repeating: 0, count: 80))
        let mvhd = builder.buildAtom(type: "mvhd", data: movieHeader)

        var moovChildren = [mvhd]
        if videoTrack {
            var handler = Data(repeating: 0, count: 8)
            handler.append(Data("vide".utf8))
            handler.append(Data(repeating: 0, count: 12))
            let hdlr = builder.buildAtom(type: "hdlr", data: handler)
            let mdia = builder.buildContainerAtom(type: "mdia", children: [hdlr])
            moovChildren.append(builder.buildContainerAtom(type: "trak", children: [mdia]))
        }

        let dataAtom = builder.buildDataAtom(typeIndicator: 1, value: Data("Old title".utf8))
        let titleItem = builder.buildContainerAtom(type: "\u{00A9}nam", children: [dataAtom])
        let ilst = builder.buildContainerAtom(type: "ilst", children: [titleItem] + extraItems)
        let meta = builder.buildMetaAtom(children: [ilst])
        let udta = builder.buildContainerAtom(type: "udta", children: [meta])
        moovChildren.append(udta)

        return ftyp + builder.buildContainerAtom(type: "moov", children: moovChildren)
    }

    private func bigEndianBytes(_ value: UInt32) -> Data {
        Data([
            UInt8((value >> 24) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8(value & 0xFF)
        ])
    }

    private func temporaryURL(extension fileExtension: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).\(fileExtension)")
    }
}
