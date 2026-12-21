import Foundation

nonisolated public enum MediaFileFormat: String, Sendable {
    case mp3
    case mp4
    case m4a
}

nonisolated public struct MediaFile: Hashable, Identifiable, Sendable {
    public let url: URL
    public let format: MediaFileFormat

    public var canonicalURL: URL {
        url.isFileURL ? url.resolvingSymlinksInPath().standardizedFileURL : url.standardizedFileURL
    }

    public var id: String {
        canonicalURL.absoluteString
    }

    public init(url: URL, format: MediaFileFormat) {
        self.url = url
        self.format = format
    }
}

nonisolated public struct MediaLibrarySnapshot: Equatable, Sendable {
    public let files: [MediaFile]
    public let selectedFileIDs: Set<String>

    public init(files: [MediaFile], selectedFileIDs: Set<String>) {
        self.files = files
        self.selectedFileIDs = selectedFileIDs
    }
}

nonisolated public enum MediaLibraryImportChoice: Sendable {
    case replace
    case add
    case cancel
}

nonisolated public enum MediaLibraryImportOutcome: Equatable, Sendable {
    case completed
    case cancelled
    case noSources
}

nonisolated public enum MediaLibraryIssueKind: String, Equatable, Sendable {
    case unsupportedFormat
    case unreadable
    case malformedMedia
}

nonisolated public struct MediaLibraryIssue: Equatable, Hashable, Sendable {
    public let url: URL
    public let kind: MediaLibraryIssueKind
    public let detail: String

    public init(url: URL, kind: MediaLibraryIssueKind, detail: String) {
        self.url = url
        self.kind = kind
        self.detail = detail
    }
}

nonisolated public struct MediaLibraryImportReport: Equatable, Sendable {
    public let outcome: MediaLibraryImportOutcome
    public let addedFiles: [MediaFile]
    public let skippedFiles: [MediaLibraryIssue]
    public let libraryFileCount: Int

    public init(
        outcome: MediaLibraryImportOutcome,
        addedFiles: [MediaFile],
        skippedFiles: [MediaLibraryIssue],
        libraryFileCount: Int
    ) {
        self.outcome = outcome
        self.addedFiles = addedFiles
        self.skippedFiles = skippedFiles
        self.libraryFileCount = libraryFileCount
    }
}

nonisolated public enum MediaLibraryError: Error, Equatable, LocalizedError, Sendable {
    case importAlreadyInProgress
    case unknownSelectedFiles([String])

    public var errorDescription: String? {
        switch self {
        case .importAlreadyInProgress:
            "A library import is already in progress."
        case .unknownSelectedFiles(let fileIDs):
            "Selection contains files that are not in the library: \(fileIDs.joined(separator: ", "))"
        }
    }
}
