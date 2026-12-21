import AP3TagDomain
import Foundation

public enum MetadataFileFormat: String, Equatable, Sendable {
    case mp3
    case mp4
    case m4a
}

public struct MetadataPreservationIssue: Equatable, Sendable {
    public let description: String

    public init(description: String) {
        self.description = description
    }
}

public struct MetadataAdapterCapabilities: Equatable, Sendable {
    public let readableFields: Set<MetadataField>
    public let writableFields: Set<MetadataField>

    public init(
        readableFields: Set<MetadataField>,
        writableFields: Set<MetadataField>
    ) {
        self.readableFields = readableFields
        self.writableFields = writableFields
    }
}

public struct MetadataReadResult: Equatable, Sendable {
    public let metadata: MediaMetadata
    public let format: MetadataFileFormat
    public let preservationIssues: [MetadataPreservationIssue]

    public init(
        metadata: MediaMetadata,
        format: MetadataFileFormat,
        preservationIssues: [MetadataPreservationIssue] = []
    ) {
        self.metadata = metadata
        self.format = format
        self.preservationIssues = preservationIssues
    }
}

public struct MetadataWriteResult: Equatable, Sendable {
    public let unsupportedFields: [MetadataField]
    public let overriddenPreservationIssues: [MetadataPreservationIssue]

    public init(
        unsupportedFields: [MetadataField] = [],
        overriddenPreservationIssues: [MetadataPreservationIssue] = []
    ) {
        self.unsupportedFields = unsupportedFields
        self.overriddenPreservationIssues = overriddenPreservationIssues
    }
}

public struct MetadataWriteOptions: Equatable, Sendable {
    public let allowLossyReplacement: Bool

    public init(allowLossyReplacement: Bool = false) {
        self.allowLossyReplacement = allowLossyReplacement
    }
}

public enum MetadataAdapterError: Error, Equatable, Sendable {
    case unsupportedFormat(String)
    case unsupportedTagVersion(String)
    case unsupportedField(MetadataField)
    case invalidValue(MetadataField, String)
    case dataLossRisk([MetadataPreservationIssue])
    case fileOperation(String)
}

public protocol MetadataAdapter: Sendable {
    var capabilities: MetadataAdapterCapabilities { get }

    func format(for url: URL) -> MetadataFileFormat
    func read(from url: URL) async throws -> MetadataReadResult
    func write(
        _ changes: MetadataChanges,
        to url: URL,
        options: MetadataWriteOptions
    ) async throws -> MetadataWriteResult
}
