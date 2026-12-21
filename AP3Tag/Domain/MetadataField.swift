//
//  FormatIdentifier.swift
//  AP3Tag
//
//  Created by Aviran Dabush on 21/12/2026.
//

public nonisolated struct FormatIdentifier: Hashable, Sendable, RawRepresentable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

public nonisolated enum MetadataField: Hashable, Sendable {
    case title
    case artist
    case album
    case albumArtist
    case composer
    case conductor
    case contentGrouping
    case copyright
    case encodedBy
    case encoderSettings
    case fileOwner
    case lyricist
    case mixArtist
    case publisher
    case subtitle
    case beatsPerMinute
    case originalFilename
    case genre
    case discPosition
    case trackPosition
    case initialKey
    case releaseDate
    case year
    case comment
    case lyrics
    case artwork
    case formatSpecific(format: FormatIdentifier, identifier: String)
}
