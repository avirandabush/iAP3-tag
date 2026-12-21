import AP3TagDomain
import AudioMarker
import Foundation

public struct MP3MetadataAdapter: MetadataAdapter {
    public let capabilities = MetadataAdapterCapabilities(
        readableFields: [
            .title, .artist, .album, .albumArtist, .composer, .copyright,
            .encodedBy, .publisher, .beatsPerMinute, .genre, .discPosition,
            .trackPosition, .initialKey, .releaseDate, .year, .comment,
            .lyrics, .artwork
        ],
        writableFields: [
            .title, .artist, .album, .albumArtist, .composer, .copyright,
            .encodedBy, .publisher, .beatsPerMinute, .genre, .discPosition,
            .trackPosition, .initialKey, .releaseDate, .year, .comment,
            .lyrics, .artwork
        ]
    )

    public init() {}

    public func format(for url: URL) -> MetadataFileFormat {
        .mp3
    }

    public func read(from url: URL) async throws -> MetadataReadResult {
        try await Task.detached(priority: .userInitiated) {
            let snapshot = try Self.load(url)
            let values = Self.values(from: snapshot)
            let technical = try AdapterMetadataSupport.technicalMetadata(for: url)
            return MetadataReadResult(
                metadata: AdapterMetadataSupport.metadata(
                    values: values,
                    capabilities: self.capabilities,
                    technical: technical
                ),
                format: self.format(for: url),
                preservationIssues: snapshot.preservationIssues
            )
        }.value
    }

    public func write(
        _ changes: MetadataChanges,
        to url: URL,
        options: MetadataWriteOptions = MetadataWriteOptions()
    ) async throws -> MetadataWriteResult {
        try await Task.detached(priority: .userInitiated) {
            try Self.writeSynchronously(changes, to: url, options: options)
        }.value
    }

    private static func writeSynchronously(
        _ changes: MetadataChanges,
        to url: URL,
        options: MetadataWriteOptions
    ) throws -> MetadataWriteResult {
        guard !changes.edits.isEmpty else { return MetadataWriteResult() }
        guard !(changes.edits[.year] != nil && changes.edits[.releaseDate] != nil) else {
            throw MetadataAdapterError.invalidValue(
                .releaseDate,
                "Edit either the year or release date, not both."
            )
        }

        let snapshot = try load(url)
        if !snapshot.preservationIssues.isEmpty && !options.allowLossyReplacement {
            throw MetadataAdapterError.dataLossRisk(snapshot.preservationIssues)
        }

        var info = snapshot.info
        var unsupportedFields: [MetadataField] = []
        if snapshot.header == nil, let id3v1 = snapshot.id3v1 {
            for (field, value) in id3v1.values()
            where capabilitiesForWrite.contains(field) {
                try apply(
                    .set(value),
                    for: field,
                    to: &info.metadata,
                    unsupportedFields: &unsupportedFields
                )
            }
        }
        for (field, edit) in changes.edits {
            guard capabilitiesForWrite.contains(field) else {
                unsupportedFields.append(field)
                continue
            }
            try apply(edit, for: field, to: &info.metadata, unsupportedFields: &unsupportedFields)
        }

        guard changes.edits.keys.contains(where: capabilitiesForWrite.contains) else {
            return MetadataWriteResult(unsupportedFields: uniqueFields(unsupportedFields))
        }

        let updatedID3V1: Data?
        if let tag = snapshot.id3v1 {
            let update = try tag.applying(changes)
            updatedID3V1 = update.tag
            unsupportedFields.append(contentsOf: update.unsupportedFields)
        } else {
            updatedID3V1 = nil
        }

        try replaceSafely(
            url,
            info: info,
            hasID3v2: snapshot.header != nil,
            updatedID3V1: updatedID3V1
        )

        return MetadataWriteResult(
            unsupportedFields: uniqueFields(unsupportedFields),
            overriddenPreservationIssues: options.allowLossyReplacement
                ? snapshot.preservationIssues
                : []
        )
    }

    private static var capabilitiesForWrite: Set<MetadataField> {
        MP3MetadataAdapter().capabilities.writableFields
    }

    private static func load(_ url: URL) throws -> Snapshot {
        let id3v1 = try ID3V1Tag.read(from: url)
        var header: ID3Header?
        var frames: [ID3Frame] = []
        var info = AudioFileInfo()

        do {
            let reader = ID3Reader()
            let parsed = try reader.readRawFrames(from: url)
            header = parsed.header
            frames = parsed.frames
            info = try reader.read(from: url)
        } catch ID3Error.noTag {
        }

        return Snapshot(
            info: info,
            header: header,
            frames: frames,
            id3v1: id3v1,
            preservationIssues: preservationIssues(header: header, frames: frames)
        )
    }

    private static func values(from snapshot: Snapshot) -> [MetadataField: MetadataValue] {
        var values: [MetadataField: MetadataValue] = [:]
        let source = snapshot.info.metadata

        add(source.title, as: .title, to: &values)
        add(source.artist, as: .artist, to: &values)
        add(source.album, as: .album, to: &values)
        add(source.albumArtist, as: .albumArtist, to: &values)
        add(source.composer, as: .composer, to: &values)
        add(source.publisher, as: .publisher, to: &values)
        add(source.copyright, as: .copyright, to: &values)
        add(source.encoder, as: .encodedBy, to: &values)
        add(source.bpm, as: .beatsPerMinute, to: &values)
        add(source.key, as: .initialKey, to: &values)
        add(source.genre, as: .genre, to: &values)
        add(source.comment, as: .comment, to: &values)
        let lyrics =
            source.unsynchronizedLyrics
            ?? source.synchronizedLyrics.first?.lines.map(\.text).joined(separator: "\n")
        add(lyrics, as: .lyrics, to: &values)

        if let year = source.year {
            values[.year] = .integer(Int64(year))
        }
        if let artwork = source.artwork {
            values[.artwork] = .artwork(
                MetadataArtwork(data: artwork.data, mimeType: artwork.format.mimeType)
            )
        }
        if let trackNumber = source.trackNumber {
            values[.trackPosition] = .position(
                MetadataPosition(part: UInt32(clamping: trackNumber), total: nil)
            )
        }
        if let discNumber = source.discNumber {
            values[.discPosition] = .position(
                MetadataPosition(part: UInt32(clamping: discNumber), total: nil)
            )
        }

        for frame in snapshot.frames {
            if case .text(let id, let text) = frame {
                if id == "TDRC" || id == "TYER" {
                    values[.releaseDate] = .date(text)
                    if let year = Int64(text.prefix(4)) {
                        values[.year] = .integer(year)
                    }
                } else if id == "TRCK" {
                    values[.trackPosition] = .position(parsePosition(text))
                } else if id == "TPOS" {
                    values[.discPosition] = .position(parsePosition(text))
                }
            }

            if case .unknown(let id, let data) = frame {
                let field = MetadataField.formatSpecific(
                    format: FormatIdentifier(rawValue: "ID3v2"),
                    identifier: id
                )
                values[field] = .opaque(data)
            }
        }

        if let id3v1 = snapshot.id3v1 {
            for (field, value) in id3v1.values() where values[field] == nil {
                values[field] = value
            }
        }

        return values
    }

    private static func preservationIssues(
        header: ID3Header?,
        frames: [ID3Frame]
    ) -> [MetadataPreservationIssue] {
        var issues: [MetadataPreservationIssue] = []
        if let header,
            header.flags.unsynchronization || header.flags.extendedHeader
                || header.flags.experimental || header.flags.footer
        {
            issues.append(
                MetadataPreservationIssue(
                    description:
                        "The ID3v2 tag uses header features that the writer does not preserve."
                ))
        }

        if frames.contains(where: { $0.frameID == "TLEN" }) {
            issues.append(
                MetadataPreservationIssue(
                    description: "The ID3v2 duration frame is not preserved by the selected writer."
                ))
        }

        let positionsWithTotals = frames.compactMap { frame -> String? in
            guard case .text(let id, let text) = frame,
                id == "TRCK" || id == "TPOS",
                parsePosition(text).total != nil
            else {
                return nil
            }
            return id
        }
        if !positionsWithTotals.isEmpty {
            issues.append(
                MetadataPreservationIssue(
                    description: "The ID3v2 writer does not retain track or disc totals."
                ))
        }

        if frames.contains(where: {
            guard case .text(let id, let text) = $0, id == "TDRC" else { return false }
            return text.count > 4
        }) {
            issues.append(
                MetadataPreservationIssue(
                    description:
                        "The ID3v2 writer stores only the year and would lose release-date precision."
                ))
        }

        let counts = Dictionary(grouping: frames, by: \.frameID)
        if counts.values.contains(where: { $0.count > 1 }) {
            issues.append(
                MetadataPreservationIssue(
                    description:
                        "The ID3v2 tag contains repeated frames that the writer may collapse."
                ))
        }

        return issues
    }

    private static func replaceSafely(
        _ url: URL,
        info: AudioFileInfo,
        hasID3v2: Bool,
        updatedID3V1: Data?
    ) throws {
        let temporaryURL = url.deletingLastPathComponent()
            .appendingPathComponent(".\(UUID().uuidString).mp3")
        try FileManager.default.copyItem(at: url, to: temporaryURL)

        do {
            let writer = ID3Writer()
            if hasID3v2 {
                try writer.modify(info, in: temporaryURL)
            } else {
                try writer.write(info, to: temporaryURL, version: .v2_4)
            }
            if let updatedID3V1 {
                try ID3V1Tag.write(updatedID3V1, to: temporaryURL)
            }
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temporaryURL)
        } catch let writeError {
            do {
                if FileManager.default.fileExists(atPath: temporaryURL.path) {
                    try FileManager.default.removeItem(at: temporaryURL)
                }
            } catch {
                throw MetadataAdapterError.fileOperation(
                    "The metadata write failed (\(writeError.localizedDescription)) and its temporary file could not be removed (\(error.localizedDescription))."
                )
            }
            throw writeError
        }
    }

    private static func apply(
        _ edit: MetadataEdit,
        for field: MetadataField,
        to metadata: inout AudioMetadata,
        unsupportedFields: inout [MetadataField]
    ) throws {
        switch field {
        case .title:
            metadata.title = try textValue(edit, field: field)
        case .artist:
            metadata.artist = try textValue(edit, field: field)
        case .album:
            metadata.album = try textValue(edit, field: field)
        case .albumArtist:
            metadata.albumArtist = try textValue(edit, field: field)
        case .composer:
            metadata.composer = try textValue(edit, field: field)
        case .publisher:
            metadata.publisher = try textValue(edit, field: field)
        case .copyright:
            metadata.copyright = try textValue(edit, field: field)
        case .encodedBy:
            metadata.encoder = try textValue(edit, field: field)
        case .genre:
            metadata.genre = try textValue(edit, field: field)
        case .initialKey:
            metadata.key = try textValue(edit, field: field)
        case .comment:
            metadata.comment = try textValue(edit, field: field)
        case .lyrics:
            metadata.unsynchronizedLyrics = try textValue(edit, field: field)
            metadata.synchronizedLyrics = []
        case .beatsPerMinute:
            metadata.bpm = try integerValue(edit, field: field)
        case .year:
            metadata.year = try yearValue(edit, field: field)
        case .releaseDate:
            if case .clear = edit {
                metadata.year = nil
            } else if case .set(.date(let date)) = edit {
                guard let year = Int(date.prefix(4)), date.prefix(4).count == 4 else {
                    throw MetadataAdapterError.invalidValue(
                        field, "Expected a date beginning with a four-digit year.")
                }
                metadata.year = year
                if date.count > 4 { unsupportedFields.append(field) }
            } else {
                throw MetadataAdapterError.invalidValue(field, "Expected a date.")
            }
        case .trackPosition, .discPosition:
            let position = try positionValue(edit, field: field)
            if position?.total != nil { unsupportedFields.append(field) }
            let part = position?.part.map(Int.init)
            if field == .trackPosition {
                metadata.trackNumber = part
            } else {
                metadata.discNumber = part
            }
        case .artwork:
            switch edit {
            case .clear:
                metadata.artwork = nil
            case .set(.artwork(let artwork)):
                do {
                    metadata.artwork = try Artwork(data: artwork.data)
                } catch {
                    throw MetadataAdapterError.invalidValue(field, error.localizedDescription)
                }
            case .set:
                throw MetadataAdapterError.invalidValue(field, "Expected artwork data.")
            }
        default:
            unsupportedFields.append(field)
        }
    }

    private static func add(
        _ value: String?,
        as field: MetadataField,
        to values: inout [MetadataField: MetadataValue]
    ) {
        if let value { values[field] = .text(value) }
    }

    private static func add(
        _ value: Int?,
        as field: MetadataField,
        to values: inout [MetadataField: MetadataValue]
    ) {
        if let value { values[field] = .integer(Int64(value)) }
    }

    private static func textValue(
        _ edit: MetadataEdit,
        field: MetadataField
    ) throws -> String? {
        switch edit {
        case .clear:
            return nil
        case .set(.text(let value)):
            return value
        case .set:
            throw MetadataAdapterError.invalidValue(field, "Expected text.")
        }
    }

    private static func integerValue(
        _ edit: MetadataEdit,
        field: MetadataField
    ) throws -> Int? {
        switch edit {
        case .clear:
            return nil
        case .set(.integer(let value)):
            guard let converted = Int(exactly: value) else {
                throw MetadataAdapterError.invalidValue(field, "The integer is out of range.")
            }
            return converted
        case .set:
            throw MetadataAdapterError.invalidValue(field, "Expected an integer.")
        }
    }

    private static func yearValue(
        _ edit: MetadataEdit,
        field: MetadataField
    ) throws -> Int? {
        let year = try integerValue(edit, field: field)
        if let year, !(0...9999).contains(year) {
            throw MetadataAdapterError.invalidValue(field, "Year must be between 0 and 9999.")
        }
        return year
    }

    private static func positionValue(
        _ edit: MetadataEdit,
        field: MetadataField
    ) throws -> MetadataPosition? {
        switch edit {
        case .clear:
            return nil
        case .set(.position(let position)):
            return position
        case .set:
            throw MetadataAdapterError.invalidValue(field, "Expected a track or disc position.")
        }
    }

    private static func parsePosition(_ text: String) -> MetadataPosition {
        let components = text.split(separator: "/", omittingEmptySubsequences: false)
        return MetadataPosition(
            part: components.first.flatMap { UInt32($0) },
            total: components.count > 1 ? UInt32(components[1]) : nil
        )
    }

    private static func uniqueFields(_ fields: [MetadataField]) -> [MetadataField] {
        Array(Set(fields)).sorted { String(describing: $0) < String(describing: $1) }
    }

    private struct Snapshot {
        let info: AudioFileInfo
        let header: ID3Header?
        let frames: [ID3Frame]
        let id3v1: ID3V1Tag?
        let preservationIssues: [MetadataPreservationIssue]
    }
}
