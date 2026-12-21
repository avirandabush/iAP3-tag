//
//  MetadataPosition.swift
//  AP3Tag
//
//  Created by Aviran Dabush on 21/12/2026.
//

import Foundation

public nonisolated struct MetadataPosition: Equatable, Sendable {
    public let part: UInt32?
    public let total: UInt32?

    public init(part: UInt32?, total: UInt32?) {
        self.part = part
        self.total = total
    }
}

public nonisolated struct MetadataArtwork: Equatable, Sendable {
    public let data: Data
    public let mimeType: String?
    public let description: String?

    public init(data: Data, mimeType: String? = nil, description: String? = nil) {
        self.data = data
        self.mimeType = mimeType
        self.description = description
    }
}

public nonisolated enum MetadataValue: Equatable, Sendable {
    case text(String)
    case integer(Int64)
    case date(String)
    case position(MetadataPosition)
    case artwork(MetadataArtwork)
    case opaque(Data)
}

public nonisolated enum MetadataFieldState: Equatable, Sendable {
    case value(MetadataValue)
    case missing
    case unsupported
}

public nonisolated struct TechnicalMetadata: Equatable, Sendable {
    public let fileSizeInBytes: UInt64?
    public let durationInMilliseconds: UInt64?

    public init(fileSizeInBytes: UInt64? = nil, durationInMilliseconds: UInt64? = nil) {
        self.fileSizeInBytes = fileSizeInBytes
        self.durationInMilliseconds = durationInMilliseconds
    }
}
