import XCTest
@testable import AP3TagDomain

final class MetadataChangesTests: XCTestCase {
    func testMissingAndUnsupportedStatesRemainDistinct() {
        var metadata = MediaMetadata()
        XCTAssertEqual(metadata[.title], .missing)

        metadata[.title] = .unsupported

        XCTAssertEqual(metadata[.title], .unsupported)
        XCTAssertEqual(metadata[.artist], .missing)
    }

    func testFormatSpecificOpaqueMetadataCanBeRepresented() {
        let format = FormatIdentifier(rawValue: "mp4")
        let field = MetadataField.formatSpecific(format: format, identifier: "----:example:rating")
        let opaqueValue = MetadataValue.opaque(Data([0x01, 0x02, 0x03]))
        let metadata = MediaMetadata(fields: [field: .value(opaqueValue)])

        XCTAssertEqual(metadata[field], .value(opaqueValue))
    }

    func testChangesOnlyAffectExplicitlyEditedFields() {
        let formatField = MetadataField.formatSpecific(
            format: FormatIdentifier(rawValue: "mp3"),
            identifier: "custom-frame"
        )
        let original = MediaMetadata(
            fields: [
                .title: .value(.text("Old title")),
                .artist: .value(.text("Artist")),
                .album: .value(.text("Album")),
                formatField: .value(.opaque(Data([0xAB])))
            ],
            technical: TechnicalMetadata(fileSizeInBytes: 1024, durationInMilliseconds: 180_000)
        )
        var changes = MetadataChanges()
        changes.set(.text("New title"), for: .title)
        changes.clear(.album)

        let updated = changes.applying(to: original)

        XCTAssertEqual(updated[.title], .value(.text("New title")))
        XCTAssertEqual(updated[.artist], .value(.text("Artist")))
        XCTAssertEqual(updated[.album], .missing)
        XCTAssertEqual(updated[formatField], .value(.opaque(Data([0xAB]))))
        XCTAssertEqual(
            updated.technical,
            TechnicalMetadata(fileSizeInBytes: 1024, durationInMilliseconds: 180_000)
        )
    }
}
