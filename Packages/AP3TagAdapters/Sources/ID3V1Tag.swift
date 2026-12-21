import AP3TagDomain
import Foundation

struct ID3V1Tag {
    static let byteCount = 128

    let data: Data

    static func read(from url: URL) throws -> ID3V1Tag? {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        let fileSize = try handle.seekToEnd()
        guard fileSize >= UInt64(byteCount) else { return nil }

        try handle.seek(toOffset: fileSize - UInt64(byteCount))
        guard let data = try handle.read(upToCount: byteCount),
            data.count == byteCount,
            data.prefix(3) == Data("TAG".utf8)
        else {
            return nil
        }

        return ID3V1Tag(data: data)
    }

    func values() -> [MetadataField: MetadataValue] {
        var values: [MetadataField: MetadataValue] = [:]
        Self.addText(data, range: 3..<33, field: .title, to: &values)
        Self.addText(data, range: 33..<63, field: .artist, to: &values)
        Self.addText(data, range: 63..<93, field: .album, to: &values)

        let year = Self.decodedText(data, range: 93..<97)
        if let year, let value = Int64(year) {
            values[.year] = .integer(value)
            values[.releaseDate] = .date(year)
        }

        let isV11 = Self.hasTrackNumber(data)
        Self.addText(
            data,
            range: 97..<(isV11 ? 125 : 127),
            field: .comment,
            to: &values
        )

        if isV11, data[126] > 0 {
            values[.trackPosition] = .position(
                MetadataPosition(part: UInt32(data[126]), total: nil)
            )
        }

        let genreIndex = Int(data[127])
        if genreIndex < Self.genres.count {
            values[.genre] = .text(Self.genres[genreIndex])
        } else if genreIndex != 255 {
            values[
                .formatSpecific(
                    format: FormatIdentifier(rawValue: "ID3v1"), identifier: "genreIndex")] =
                .opaque(Data([data[127]]))
        }

        return values
    }

    func applying(
        _ changes: MetadataChanges
    ) throws -> (tag: Data, unsupportedFields: [MetadataField]) {
        var updated = data
        var unsupportedFields: [MetadataField] = []

        try Self.updateText(
            .title, range: 3..<33, changes: changes,
            data: &updated, unsupportedFields: &unsupportedFields)
        try Self.updateText(
            .artist, range: 33..<63, changes: changes,
            data: &updated, unsupportedFields: &unsupportedFields)
        try Self.updateText(
            .album, range: 63..<93, changes: changes,
            data: &updated, unsupportedFields: &unsupportedFields)
        try Self.updateYear(
            changes: changes, data: &updated, unsupportedFields: &unsupportedFields)
        Self.updateTrackNumber(
            changes: changes,
            data: &updated,
            unsupportedFields: &unsupportedFields
        )
        try Self.updateComment(
            changes: changes, data: &updated, unsupportedFields: &unsupportedFields)
        Self.updateGenre(
            changes: changes,
            data: &updated,
            unsupportedFields: &unsupportedFields
        )

        if changes.edits[.discPosition] != nil {
            unsupportedFields.append(.discPosition)
        }

        return (updated, unsupportedFields)
    }

    static func write(_ tag: Data, to url: URL) throws {
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        let fileSize = try handle.seekToEnd()
        guard fileSize >= UInt64(byteCount) else {
            throw MetadataAdapterError.unsupportedFormat(
                "The ID3v1 tag disappeared before writing.")
        }
        try handle.seek(toOffset: fileSize - UInt64(byteCount))
        try handle.write(contentsOf: tag)
        try handle.synchronize()
    }

    private static func hasTrackNumber(_ data: Data) -> Bool {
        data[125] == 0 && data[126] > 0
    }

    private static func addText(
        _ data: Data,
        range: Range<Int>,
        field: MetadataField,
        to values: inout [MetadataField: MetadataValue]
    ) {
        if let text = decodedText(data, range: range), !text.isEmpty {
            values[field] = .text(text)
        }
    }

    private static func decodedText(_ data: Data, range: Range<Int>) -> String? {
        guard range.upperBound <= data.count else { return nil }
        let bytes = data[range].prefix { $0 != 0 }
        guard let text = String(data: Data(bytes), encoding: .isoLatin1) else { return nil }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func updateText(
        _ field: MetadataField,
        range: Range<Int>,
        changes: MetadataChanges,
        data: inout Data,
        unsupportedFields: inout [MetadataField]
    ) throws {
        guard let edit = changes.edits[field] else { return }
        let text: String
        switch edit {
        case .set(.text(let value)):
            text = value
        case .clear:
            text = ""
        case .set:
            throw MetadataAdapterError.invalidValue(field, "Expected text.")
        }
        guard isEncodable(text, in: range) else {
            unsupportedFields.append(field)
            return
        }
        try encode(text, in: range, field: field, data: &data)
    }

    private static func updateYear(
        changes: MetadataChanges,
        data: inout Data,
        unsupportedFields: inout [MetadataField]
    ) throws {
        let field: MetadataField = changes.edits[.year] == nil ? .releaseDate : .year
        guard let edit = changes.edits[field] else { return }
        let text: String
        switch edit {
        case .clear:
            text = ""
        case .set(.integer(let value)) where field == .year:
            guard (0...9999).contains(value) else {
                unsupportedFields.append(field)
                return
            }
            text = String(format: "%04lld", value)
        case .set(.date(let value)):
            guard value.count == 4, value.allSatisfy(\.isNumber) else {
                unsupportedFields.append(.releaseDate)
                return
            }
            text = value
        case .set:
            throw MetadataAdapterError.invalidValue(field, "Expected a year or date.")
        }
        guard text.isEmpty || isEncodable(text, in: 93..<97) else {
            unsupportedFields.append(field)
            return
        }
        try encode(text, in: 93..<97, field: field, data: &data)
    }

    private static func updateComment(
        changes: MetadataChanges,
        data: inout Data,
        unsupportedFields: inout [MetadataField]
    ) throws {
        guard let edit = changes.edits[.comment] else { return }
        let text: String
        switch edit {
        case .set(.text(let value)):
            text = value
        case .clear:
            text = ""
        case .set:
            throw MetadataAdapterError.invalidValue(.comment, "Expected text.")
        }
        let range = 97..<(hasTrackNumber(data) ? 125 : 127)
        guard isEncodable(text, in: range) else {
            unsupportedFields.append(.comment)
            return
        }
        try encode(text, in: range, field: .comment, data: &data)
    }

    private static func updateTrackNumber(
        changes: MetadataChanges,
        data: inout Data,
        unsupportedFields: inout [MetadataField]
    ) {
        guard let edit = changes.edits[.trackPosition] else { return }
        let part: UInt32?
        switch edit {
        case .clear:
            part = nil
        case .set(.position(let position)):
            part = position.part
            if position.total != nil {
                unsupportedFields.append(.trackPosition)
            }
        case .set:
            unsupportedFields.append(.trackPosition)
            return
        }

        if let part, !(1...255).contains(part) {
            unsupportedFields.append(.trackPosition)
            return
        }
        if part == nil {
            if hasTrackNumber(data) { data[126] = 0 }
            return
        }

        if !hasTrackNumber(data) {
            guard data[125] == 0 || data[125] == 32,
                data[126] == 0 || data[126] == 32
            else {
                unsupportedFields.append(.trackPosition)
                return
            }
            data[125] = 0
        }

        guard let part else { return }
        data[126] = UInt8(part)
    }

    private static func updateGenre(
        changes: MetadataChanges,
        data: inout Data,
        unsupportedFields: inout [MetadataField]
    ) {
        guard let edit = changes.edits[.genre] else { return }
        switch edit {
        case .clear:
            data[127] = 255
        case .set(.text(let genre)):
            guard
                let index = genres.firstIndex(where: {
                    $0.localizedCaseInsensitiveCompare(genre) == .orderedSame
                })
            else {
                unsupportedFields.append(.genre)
                return
            }
            data[127] = UInt8(index)
        case .set:
            unsupportedFields.append(.genre)
        }
    }

    private static func encode(
        _ text: String,
        in range: Range<Int>,
        field: MetadataField,
        data: inout Data
    ) throws {
        guard let bytes = text.data(using: .isoLatin1, allowLossyConversion: false),
            bytes.count <= range.count
        else {
            throw MetadataAdapterError.invalidValue(
                field,
                "ID3v1 requires Latin-1 text no longer than \(range.count) bytes."
            )
        }
        data.replaceSubrange(
            range, with: bytes + Data(repeating: 0, count: range.count - bytes.count))
    }

    private static func isEncodable(_ text: String, in range: Range<Int>) -> Bool {
        guard let bytes = text.data(using: .isoLatin1, allowLossyConversion: false) else {
            return false
        }
        return bytes.count <= range.count
    }

    private static let genres = [
        "Blues", "Classic Rock", "Country", "Dance", "Disco", "Funk", "Grunge",
        "Hip-Hop", "Jazz", "Metal", "New Age", "Oldies", "Other", "Pop", "R&B",
        "Rap", "Reggae", "Rock", "Techno", "Industrial", "Alternative", "Ska",
        "Death Metal", "Pranks", "Soundtrack", "Euro-Techno", "Ambient",
        "Trip-Hop", "Vocal", "Jazz+Funk", "Fusion", "Trance", "Classical",
        "Instrumental", "Acid", "House", "Game", "Sound Clip", "Gospel", "Noise",
        "AlternRock", "Bass", "Soul", "Punk", "Space", "Meditative",
        "Instrumental Pop", "Instrumental Rock", "Ethnic", "Gothic", "Darkwave",
        "Techno-Industrial", "Electronic", "Pop-Folk", "Eurodance", "Dream",
        "Southern Rock", "Comedy", "Cult", "Gangsta", "Top 40", "Christian Rap",
        "Pop/Funk", "Jungle", "Native American", "Cabaret", "New Wave",
        "Psychadelic", "Rave", "Showtunes", "Trailer", "Lo-Fi", "Tribal",
        "Acid Punk", "Acid Jazz", "Polka", "Retro", "Musical", "Rock & Roll",
        "Hard Rock", "Folk", "Folk-Rock", "National Folk", "Swing", "Fast Fusion",
        "Bebop", "Latin", "Revival", "Celtic", "Bluegrass", "Avantgarde",
        "Gothic Rock", "Progressive Rock", "Psychedelic Rock", "Symphonic Rock",
        "Slow Rock", "Big Band", "Chorus", "Easy Listening", "Acoustic", "Humour",
        "Speech", "Chanson", "Opera", "Chamber Music", "Sonata", "Symphony",
        "Booty Bass", "Primus", "Porn Groove", "Satire", "Slow Jam", "Club",
        "Tango", "Samba", "Folklore", "Ballad", "Power Ballad", "Rhythmic Soul",
        "Freestyle", "Duet", "Punk Rock", "Drum Solo", "A cappella", "Euro-House",
        "Dance Hall", "Goa", "Drum & Bass", "Club-House", "Hardcore", "Terror",
        "Indie", "BritPop", "Negerpunk", "Polsk Punk", "Beat",
        "Christian Gangsta Rap", "Heavy Metal", "Black Metal", "Crossover",
        "Contemporary Christian", "Christian Rock", "Merengue", "Salsa",
        "Thrash Metal", "Anime", "JPop", "Synthpop", "Abstract", "Art Rock",
        "Baroque", "Bhangra", "Big Beat", "Breakbeat", "Chillout", "Downtempo",
        "Dub", "EBM", "Eclectic", "Electro", "Electroclash", "Emo",
        "Experimental", "Garage", "Global", "IDM", "Illbient", "Industro-Goth",
        "Jam Band", "Krautrock", "Leftfield", "Lounge", "Math Rock", "New Romantic",
        "Nu-Breakz", "Post-Punk", "Post-Rock", "Psytrance", "Shoegaze",
        "Space Rock", "Trop Rock", "World Music", "Neoclassical", "Audiobook",
        "Audio Theatre", "Neue Deutsche Welle", "Podcast", "Indie Rock",
        "G-Funk", "Dubstep", "Garage Rock", "Psybient"
    ]
}
