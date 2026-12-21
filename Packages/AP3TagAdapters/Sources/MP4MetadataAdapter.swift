import AP3TagDomain
import AudioMarker
import Foundation

public struct MP4MetadataAdapter: MetadataAdapter {
    public let capabilities = MetadataAdapterCapabilities(
        readableFields: [
            .title, .artist, .album, .albumArtist, .composer, .copyright,
            .encodedBy, .publisher, .beatsPerMinute, .genre, .discPosition,
            .trackPosition, .releaseDate, .year, .comment, .lyrics, .artwork
        ],
        writableFields: [
            .title, .artist, .album, .albumArtist, .composer, .copyright,
            .encodedBy, .publisher, .beatsPerMinute, .genre, .discPosition,
            .trackPosition, .releaseDate, .year, .comment, .lyrics, .artwork
        ]
    )

    public init() {}

    public func format(for url: URL) -> MetadataFileFormat {
        url.pathExtension.lowercased() == "m4a" ? .m4a : .mp4
    }

    public func read(from url: URL) async throws -> MetadataReadResult {
        guard ["mp4", "m4a"].contains(url.pathExtension.lowercased()) else {
            throw MetadataAdapterError.unsupportedFormat(
                "MP4 metadata adapters accept only .mp4 and .m4a files."
            )
        }
        return try await Task.detached(priority: .userInitiated) {
            let reader = MP4Reader()
            let info = try reader.read(from: url)
            let atoms = try reader.readAtoms(from: url)
            let values = try Self.values(from: info, atoms: atoms, url: url)
            let technical = try AdapterMetadataSupport.technicalMetadata(
                for: url,
                duration: info.duration
            )
            return MetadataReadResult(
                metadata: AdapterMetadataSupport.metadata(
                    values: values,
                    capabilities: self.capabilities,
                    technical: technical
                ),
                format: self.format(for: url),
                preservationIssues: try Self.preservationIssues(
                    atoms: atoms,
                    url: url,
                    metadata: info.metadata
                )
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
        guard ["mp4", "m4a"].contains(url.pathExtension.lowercased()) else {
            throw MetadataAdapterError.unsupportedFormat(
                "MP4 metadata adapters accept only .mp4 and .m4a files."
            )
        }
        guard !(changes.edits[.year] != nil && changes.edits[.releaseDate] != nil) else {
            throw MetadataAdapterError.invalidValue(
                .releaseDate,
                "Edit either the year or release date, not both."
            )
        }

        let reader = MP4Reader()
        let original = try reader.read(from: url)
        let atoms = try reader.readAtoms(from: url)
        let issues = try preservationIssues(atoms: atoms, url: url, metadata: original.metadata)
        if !issues.isEmpty && !options.allowLossyReplacement {
            throw MetadataAdapterError.dataLossRisk(issues)
        }

        var info = original
        var unsupportedFields: [MetadataField] = []
        for (field, edit) in changes.edits {
            guard
                capabilitiesForWrite.contains(field)
                    || isMP4CustomField(field)
            else {
                unsupportedFields.append(field)
                continue
            }
            try apply(edit, for: field, to: &info.metadata, unsupportedFields: &unsupportedFields)
        }

        guard !changes.edits.isEmpty else { return MetadataWriteResult() }
        guard
            changes.edits.keys.contains(where: {
                capabilitiesForWrite.contains($0) || isMP4CustomField($0)
            })
        else {
            return MetadataWriteResult(unsupportedFields: uniqueFields(unsupportedFields))
        }

        try replaceSafely(url, info: info)
        return MetadataWriteResult(
            unsupportedFields: uniqueFields(unsupportedFields),
            overriddenPreservationIssues: options.allowLossyReplacement ? issues : []
        )
    }

    private static var capabilitiesForWrite: Set<MetadataField> {
        MP4MetadataAdapter().capabilities.writableFields
    }

    private static func values(
        from info: AudioFileInfo,
        atoms: [MP4Atom],
        url: URL
    ) throws -> [MetadataField: MetadataValue] {
        var values: [MetadataField: MetadataValue] = [:]
        let metadata = info.metadata
        add(metadata.title, as: .title, to: &values)
        add(metadata.artist, as: .artist, to: &values)
        add(metadata.album, as: .album, to: &values)
        add(metadata.albumArtist, as: .albumArtist, to: &values)
        add(metadata.composer, as: .composer, to: &values)
        add(metadata.publisher, as: .publisher, to: &values)
        add(metadata.copyright, as: .copyright, to: &values)
        add(metadata.encoder, as: .encodedBy, to: &values)
        add(metadata.bpm, as: .beatsPerMinute, to: &values)
        add(metadata.genre, as: .genre, to: &values)
        add(metadata.comment, as: .comment, to: &values)
        let lyrics =
            metadata.unsynchronizedLyrics
            ?? metadata.synchronizedLyrics.first?.lines.map(\.text).joined(separator: "\n")
        add(lyrics, as: .lyrics, to: &values)

        if let year = metadata.year {
            values[.year] = .integer(Int64(year))
            values[.releaseDate] = .date(String(year))
        }
        if let artwork = metadata.artwork {
            values[.artwork] = .artwork(
                MetadataArtwork(data: artwork.data, mimeType: artwork.format.mimeType)
            )
        }
        if let trackNumber = metadata.trackNumber {
            values[.trackPosition] = .position(
                MetadataPosition(part: UInt32(clamping: trackNumber), total: nil)
            )
        }
        if let discNumber = metadata.discNumber {
            values[.discPosition] = .position(
                MetadataPosition(part: UInt32(clamping: discNumber), total: nil)
            )
        }
        for (key, value) in metadata.customTextFields {
            values[.formatSpecific(format: FormatIdentifier(rawValue: "MP4"), identifier: key)] =
                .text(value)
        }

        guard let moov = atoms.first(where: { $0.type == "moov" }),
            let ilst = moov.find(path: "udta.meta.ilst")
        else {
            return values
        }

        if let dateAtom = ilst.children.first(where: { $0.type == "\u{00A9}day" }),
            let text = try readTextValue(from: dateAtom, url: url)
        {
            values[.releaseDate] = .date(text)
            if let year = Int64(text.prefix(4)) {
                values[.year] = .integer(year)
            }
        }
        if let track = ilst.children.first(where: { $0.type == "trkn" }),
            let position = try readPosition(from: track, url: url)
        {
            values[.trackPosition] = .position(position)
        }
        if let disc = ilst.children.first(where: { $0.type == "disk" }),
            let position = try readPosition(from: disc, url: url)
        {
            values[.discPosition] = .position(position)
        }

        return values
    }

    private static func preservationIssues(
        atoms: [MP4Atom],
        url: URL,
        metadata: AudioMetadata
    ) throws -> [MetadataPreservationIssue] {
        var issues: [MetadataPreservationIssue] = []
        if atoms.filter({ $0.type == "ftyp" }).count != 1
            || atoms.filter({ $0.type == "moov" }).count != 1
            || atoms.filter({ $0.type == "mdat" }).count != 1
        {
            issues.append(
                MetadataPreservationIssue(
                    description: "The file has an unexpected number of required top-level atoms."
                ))
        }
        if atoms.first?.type != "ftyp" {
            issues.append(
                MetadataPreservationIssue(
                    description: "The file has atoms before its file-type declaration."
                ))
        }
        if atoms.contains(where: { !["ftyp", "moov", "mdat"].contains($0.type) }) {
            issues.append(
                MetadataPreservationIssue(
                    description: "The file has top-level atoms that the writer may not retain."
                ))
        }

        guard let moov = atoms.first(where: { $0.type == "moov" }) else {
            return issues
        }
        let udtas = moov.children(ofType: "udta")
        if udtas.count > 1 {
            issues.append(
                MetadataPreservationIssue(
                    description: "The movie contains multiple user-data atoms."
                ))
        }

        let supportedItems: Set<String> = [
            "\u{00A9}nam", "\u{00A9}ART", "\u{00A9}alb", "\u{00A9}gen",
            "\u{00A9}day", "\u{00A9}wrt", "\u{00A9}cmt", "\u{00A9}too",
            "\u{00A9}lyr", "trkn", "disk", "covr", "aART", "cprt",
            "gnre", "tmpo", "----"
        ]

        for udta in udtas {
            if udta.children.contains(where: { !["meta", "chpl"].contains($0.type) }) {
                issues.append(
                    MetadataPreservationIssue(
                        description:
                            "The movie contains user-data atoms other than metadata or chapters."
                    ))
            }
            let metadataAtoms = udta.children(ofType: "meta")
            if metadataAtoms.count > 1 {
                issues.append(
                    MetadataPreservationIssue(
                        description: "The movie contains multiple metadata atoms."
                    ))
            }

            for meta in metadataAtoms {
                if meta.children.contains(where: { !["hdlr", "ilst"].contains($0.type) }) {
                    issues.append(
                        MetadataPreservationIssue(
                            description:
                                "The metadata atom contains children the writer does not retain."
                        ))
                }
                guard let ilst = meta.child(ofType: "ilst") else { continue }
                if ilst.children.contains(where: { !supportedItems.contains($0.type) }) {
                    issues.append(
                        MetadataPreservationIssue(
                            description:
                                "The item list contains metadata items the writer does not retain."
                        ))
                }
                let itemCounts = Dictionary(grouping: ilst.children, by: \.type)
                if itemCounts.values.contains(where: { $0.count > 1 }) {
                    issues.append(
                        MetadataPreservationIssue(
                            description: "The item list contains duplicate metadata items."
                        ))
                }
                if ilst.children.contains(where: { $0.type == "----" && !isCompleteCustomItem($0) })
                {
                    issues.append(
                        MetadataPreservationIssue(
                            description:
                                "A custom metadata item is incomplete and cannot be round-tripped."
                        ))
                }
                let customItemCount = ilst.children.filter { $0.type == "----" }.count
                if customItemCount != metadata.customTextFields.count {
                    issues.append(
                        MetadataPreservationIssue(
                            description:
                                "One or more custom metadata items cannot be decoded and retained."
                        ))
                }
                if let day = ilst.children.first(where: { $0.type == "\u{00A9}day" }),
                    let text = try readTextValue(from: day, url: url),
                    text.count > 4
                {
                    issues.append(
                        MetadataPreservationIssue(
                            description:
                                "The MP4 writer stores only the year and would lose release-date precision."
                        ))
                }
                for type in ["trkn", "disk"] {
                    if let item = ilst.children.first(where: { $0.type == type }),
                        let position = try readPosition(from: item, url: url),
                        position.total != nil
                    {
                        issues.append(
                            MetadataPreservationIssue(
                                description: "The MP4 writer does not retain track or disc totals."
                            ))
                    }
                }
            }
        }

        return issues
    }

    private static func isCompleteCustomItem(_ atom: MP4Atom) -> Bool {
        atom.child(ofType: "mean") != nil
            && atom.child(ofType: "name") != nil
            && atom.child(ofType: "data") != nil
    }

    private static func readTextValue(from atom: MP4Atom, url: URL) throws -> String? {
        guard let dataAtom = atom.child(ofType: "data"), dataAtom.dataSize >= 8 else {
            return nil
        }
        let payloadSize = dataAtom.dataSize - 8
        guard payloadSize <= 1_048_576 else {
            throw MetadataAdapterError.unsupportedFormat(
                "An MP4 metadata value exceeds the supported size.")
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: dataAtom.dataOffset)
        guard let header = try handle.read(upToCount: 8), header.count == 8 else {
            return nil
        }
        let type = header.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        guard let value = try handle.read(upToCount: Int(payloadSize)),
            value.count == Int(payloadSize)
        else {
            return nil
        }
        return type == 2
            ? String(data: value, encoding: .utf16BigEndian)
            : String(data: value, encoding: .utf8)
    }

    private static func readPosition(from atom: MP4Atom, url: URL) throws -> MetadataPosition? {
        guard let dataAtom = atom.child(ofType: "data"), dataAtom.dataSize >= 14 else {
            return nil
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: dataAtom.dataOffset + 8)
        guard let bytes = try handle.read(upToCount: 6), bytes.count == 6 else {
            return nil
        }
        let part = UInt32(bytes[2]) << 8 | UInt32(bytes[3])
        let total = UInt32(bytes[4]) << 8 | UInt32(bytes[5])
        return MetadataPosition(part: part == 0 ? nil : part, total: total == 0 ? nil : total)
    }

    private static func replaceSafely(_ url: URL, info: AudioFileInfo) throws {
        let temporaryURL = url.deletingLastPathComponent()
            .appendingPathComponent(".\(UUID().uuidString).mp4")
        try FileManager.default.copyItem(at: url, to: temporaryURL)
        do {
            try MP4Writer().write(info, to: temporaryURL)
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temporaryURL)
        } catch {
            do {
                if FileManager.default.fileExists(atPath: temporaryURL.path) {
                    try FileManager.default.removeItem(at: temporaryURL)
                }
            } catch let cleanupError {
                throw MetadataAdapterError.fileOperation(
                    "The metadata write failed (\(error.localizedDescription)) and its temporary file could not be removed (\(cleanupError.localizedDescription))."
                )
            }
            throw error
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
        case .comment:
            metadata.comment = try textValue(edit, field: field)
        case .lyrics:
            metadata.unsynchronizedLyrics = try textValue(edit, field: field)
            metadata.synchronizedLyrics = []
        case .beatsPerMinute:
            let value = try integerValue(edit, field: field)
            try validateUInt16(value, field: field)
            metadata.bpm = value
        case .year:
            metadata.year = try yearValue(edit, field: field)
        case .releaseDate:
            if case .clear = edit {
                metadata.year = nil
            } else if case .set(.date(let date)) = edit {
                guard date.count >= 4, let year = Int(date.prefix(4)) else {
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
            try validateUInt16(position?.part.map(Int.init), field: field)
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
        case .formatSpecific(let format, let identifier) where format.rawValue == "MP4":
            switch edit {
            case .clear:
                metadata.customTextFields.removeValue(forKey: identifier)
            case .set(.text(let value)):
                metadata.customTextFields[identifier] = value
            case .set:
                throw MetadataAdapterError.invalidValue(field, "Expected text.")
            }
        default:
            unsupportedFields.append(field)
        }
    }

    private static func isMP4CustomField(_ field: MetadataField) -> Bool {
        guard case .formatSpecific(let format, let identifier) = field,
            format.rawValue == "MP4"
        else {
            return false
        }
        let components = identifier.split(separator: ":", maxSplits: 1)
        return components.count == 2 && components.allSatisfy { !$0.isEmpty }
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

    private static func validateUInt16(_ value: Int?, field: MetadataField) throws {
        guard let value else { return }
        guard (0...Int(UInt16.max)).contains(value) else {
            throw MetadataAdapterError.invalidValue(
                field,
                "The MP4 format supports values between 0 and \(UInt16.max)."
            )
        }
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

    private static func uniqueFields(_ fields: [MetadataField]) -> [MetadataField] {
        Array(Set(fields)).sorted { String(describing: $0) < String(describing: $1) }
    }
}
