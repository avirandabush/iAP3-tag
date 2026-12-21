//
//  MediaMetadata.swift
//  AP3Tag
//
//  Created by Aviran Dabush on 21/12/2026.
//

public nonisolated struct MediaMetadata: Equatable, Sendable {
    private var fields: [MetadataField: MetadataFieldState]

    public let technical: TechnicalMetadata

    public init(
        fields: [MetadataField: MetadataFieldState] = [:],
        technical: TechnicalMetadata = TechnicalMetadata()
    ) {
        self.fields = fields
        self.technical = technical
    }

    public subscript(field: MetadataField) -> MetadataFieldState {
        get {
            fields[field] ?? .missing
        }
        set {
            if newValue == .missing {
                fields.removeValue(forKey: field)
            } else {
                fields[field] = newValue
            }
        }
    }
}
