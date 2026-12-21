import AP3TagDomain
import AudioMarker
import Foundation

enum AdapterMetadataSupport {
    static let commonFields: [MetadataField] = [
        .title, .artist, .album, .albumArtist, .composer, .conductor,
        .contentGrouping, .copyright, .encodedBy, .encoderSettings,
        .fileOwner, .lyricist, .mixArtist, .publisher, .subtitle,
        .beatsPerMinute, .originalFilename, .genre, .discPosition,
        .trackPosition, .initialKey, .releaseDate, .year, .comment,
        .lyrics, .artwork
    ]

    static func metadata(
        values: [MetadataField: MetadataValue],
        capabilities: MetadataAdapterCapabilities,
        technical: TechnicalMetadata
    ) -> MediaMetadata {
        var fields = values.mapValues(MetadataFieldState.value)

        for field in commonFields where !capabilities.readableFields.contains(field) {
            fields[field] = .unsupported
        }

        return MediaMetadata(fields: fields, technical: technical)
    }

    static func technicalMetadata(
        for url: URL,
        duration: AudioTimestamp? = nil
    ) throws -> TechnicalMetadata {
        let fileSize = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
            .map { UInt64($0) }
        let durationInMilliseconds = duration.flatMap { timestamp -> UInt64? in
            let milliseconds = timestamp.timeInterval * 1_000
            guard milliseconds.isFinite, milliseconds >= 0,
                milliseconds <= Double(UInt64.max)
            else {
                return nil
            }
            return UInt64(milliseconds.rounded())
        }

        return TechnicalMetadata(
            fileSizeInBytes: fileSize,
            durationInMilliseconds: durationInMilliseconds
        )
    }
}
