//
//  MetadataEdit.swift
//  AP3Tag
//
//  Created by Aviran Dabush on 21/12/2026.
//

public nonisolated enum MetadataEdit: Equatable, Sendable {
    case set(MetadataValue)
    case clear
}

public nonisolated struct MetadataChanges: Equatable, Sendable {
    public private(set) var edits: [MetadataField: MetadataEdit]

    public init(edits: [MetadataField: MetadataEdit] = [:]) {
        self.edits = edits
    }

    public mutating func set(_ value: MetadataValue, for field: MetadataField) {
        edits[field] = .set(value)
    }

    public mutating func clear(_ field: MetadataField) {
        edits[field] = .clear
    }

    public func applying(to metadata: MediaMetadata) -> MediaMetadata {
        var updated = metadata

        for (field, edit) in edits {
            switch edit {
            case .set(let value):
                updated[field] = .value(value)
            case .clear:
                updated[field] = .missing
            }
        }

        return updated
    }
}
