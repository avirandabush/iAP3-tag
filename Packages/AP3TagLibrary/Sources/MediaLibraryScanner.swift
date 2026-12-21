import Foundation

struct MediaLibraryScanRoot: Sendable {
    let url: URL
    let key: URL
}

struct MediaLibraryScanResult: Sendable {
    let files: [MediaFile]
    let rootsByFileID: [String: Set<URL>]
    let issues: [MediaLibraryIssue]
}

enum MediaLibraryScanner {
    static func scan(roots: [MediaLibraryScanRoot]) throws -> MediaLibraryScanResult {
        var filesByID: [String: MediaFile] = [:]
        var rootsByFileID: [String: Set<URL>] = [:]
        var issues: Set<MediaLibraryIssue> = []

        for root in roots {
            try Task.checkCancellation()
            guard root.url.isFileURL else {
                issues.insert(
                    MediaLibraryIssue(
                        url: root.url,
                        kind: .unreadable,
                        detail: "Only local file URLs can be imported."
                    )
                )
                continue
            }

            let values: URLResourceValues
            do {
                values = try root.url.resourceValues(forKeys: resourceKeys)
            } catch {
                issues.insert(unreadableIssue(for: root.url, error: error))
                continue
            }

            if values.isDirectory == true {
                if values.isPackage != true {
                    try scanDirectory(
                        root.url,
                        rootKey: root.key,
                        filesByID: &filesByID,
                        rootsByFileID: &rootsByFileID,
                        issues: &issues
                    )
                }
            } else if values.isRegularFile == true {
                scanFile(
                    root.url,
                    rootKey: root.key,
                    filesByID: &filesByID,
                    rootsByFileID: &rootsByFileID,
                    issues: &issues
                )
            } else {
                issues.insert(
                    MediaLibraryIssue(
                        url: root.url,
                        kind: .unreadable,
                        detail: "The selected path is not a regular file or directory."
                    )
                )
            }
        }

        let files = filesByID.values.sorted(by: fileOrder)
        let sortedIssues = issues.sorted {
            let pathComparison = $0.url.path.localizedStandardCompare($1.url.path)
            if pathComparison != .orderedSame {
                return pathComparison == .orderedAscending
            }
            return $0.kind.rawValue < $1.kind.rawValue
        }
        return MediaLibraryScanResult(
            files: files,
            rootsByFileID: rootsByFileID,
            issues: sortedIssues
        )
    }

    private static let resourceKeys: Set<URLResourceKey> = [
        .isDirectoryKey,
        .isRegularFileKey,
        .isPackageKey
    ]

    private static func scanDirectory(
        _ directory: URL,
        rootKey: URL,
        filesByID: inout [String: MediaFile],
        rootsByFileID: inout [String: Set<URL>],
        issues: inout Set<MediaLibraryIssue>
    ) throws {
        var pendingDirectories = [directory]
        var nextDirectory = 0

        while nextDirectory < pendingDirectories.count {
            try Task.checkCancellation()
            let currentDirectory = pendingDirectories[nextDirectory]
            nextDirectory += 1

            let children: [URL]
            do {
                children = try FileManager.default.contentsOfDirectory(
                    at: currentDirectory,
                    includingPropertiesForKeys: Array(resourceKeys),
                    options: [.skipsHiddenFiles]
                )
            } catch {
                issues.insert(unreadableIssue(for: currentDirectory, error: error))
                continue
            }

            for child in children {
                try Task.checkCancellation()
                let values: URLResourceValues
                do {
                    values = try child.resourceValues(forKeys: resourceKeys)
                } catch {
                    issues.insert(unreadableIssue(for: child, error: error))
                    continue
                }

                if values.isDirectory == true {
                    if values.isPackage != true {
                        pendingDirectories.append(child)
                    }
                } else if values.isRegularFile == true {
                    scanFile(
                        child,
                        rootKey: rootKey,
                        filesByID: &filesByID,
                        rootsByFileID: &rootsByFileID,
                        issues: &issues
                    )
                }
            }
        }
    }

    private static func scanFile(
        _ url: URL,
        rootKey: URL,
        filesByID: inout [String: MediaFile],
        rootsByFileID: inout [String: Set<URL>],
        issues: inout Set<MediaLibraryIssue>
    ) {
        guard let format = format(for: url.pathExtension) else {
            issues.insert(
                MediaLibraryIssue(
                    url: url,
                    kind: .unsupportedFormat,
                    detail: "Only MP3, MP4, and M4A files are supported."
                )
            )
            return
        }

        do {
            try MediaFileHeaderValidator.validate(url, format: format)
        } catch let error as MediaFileProbeError {
            issues.insert(
                MediaLibraryIssue(
                    url: url,
                    kind: error.issueKind,
                    detail: error.message
                )
            )
            return
        } catch {
            issues.insert(unreadableIssue(for: url, error: error))
            return
        }

        let mediaFile = MediaFile(url: url, format: format)
        filesByID[mediaFile.id] = mediaFile
        rootsByFileID[mediaFile.id, default: []].insert(rootKey)
    }

    private static func format(for pathExtension: String) -> MediaFileFormat? {
        switch pathExtension.lowercased() {
        case "mp3":
            .mp3
        case "mp4":
            .mp4
        case "m4a":
            .m4a
        default:
            nil
        }
    }

    private static func unreadableIssue(for url: URL, error: Error) -> MediaLibraryIssue {
        MediaLibraryIssue(
            url: url,
            kind: .unreadable,
            detail: error.localizedDescription
        )
    }

    private static func fileOrder(_ lhs: MediaFile, _ rhs: MediaFile) -> Bool {
        lhs.canonicalURL.path.localizedStandardCompare(rhs.canonicalURL.path) == .orderedAscending
    }
}

private enum MediaFileProbeError: Error {
    case unsupported(String)
    case malformed(String)
    case unreadable(String)

    var issueKind: MediaLibraryIssueKind {
        switch self {
        case .unsupported:
            .unsupportedFormat
        case .malformed:
            .malformedMedia
        case .unreadable:
            .unreadable
        }
    }

    var message: String {
        switch self {
        case .unsupported(let message), .malformed(let message), .unreadable(let message):
            message
        }
    }
}

private enum MediaFileHeaderValidator {
    private static let maximumMP3HeaderSearch = 64 * 1_024
    private static let maximumFileTypeAtomSize = 1_024 * 1_024
    private static let supportedMP4Brands: Set<String> = [
        "M4A ",
        "M4B ",
        "aax ",
        "iso2",
        "isom",
        "mp41",
        "mp42"
    ]

    static func validate(_ url: URL, format: MediaFileFormat) throws {
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: url)
        } catch {
            throw MediaFileProbeError.unreadable(error.localizedDescription)
        }
        defer {
            try? handle.close()
        }

        let fileSize: UInt64
        do {
            fileSize = try handle.seekToEnd()
        } catch {
            throw MediaFileProbeError.unreadable(error.localizedDescription)
        }

        switch format {
        case .mp3:
            try validateMP3(handle, fileSize: fileSize)
        case .mp4, .m4a:
            try validateMP4(handle, fileSize: fileSize)
        }
    }

    private static func validateMP3(_ handle: FileHandle, fileSize: UInt64) throws {
        guard fileSize >= 4 else {
            throw MediaFileProbeError.malformed("The file is too small to contain MP3 audio.")
        }

        let initialBytes = try read(handle, offset: 0, count: 10)
        var audioOffset: UInt64 = 0
        if initialBytes.starts(with: [0x49, 0x44, 0x33]) {
            guard initialBytes.count == 10 else {
                throw MediaFileProbeError.malformed("The ID3 header is truncated.")
            }
            guard initialBytes[3] == 3 || initialBytes[3] == 4 else {
                throw MediaFileProbeError.unsupported("Only ID3v2.3 and ID3v2.4 are supported.")
            }
            let sizeBytes = Array(initialBytes[6...9])
            guard sizeBytes.allSatisfy({ $0 & 0x80 == 0 }) else {
                throw MediaFileProbeError.malformed("The ID3 tag has an invalid size.")
            }

            let tagSize = sizeBytes.reduce(UInt64(0)) { ($0 << 7) | UInt64($1) }
            audioOffset = 10 + tagSize
            guard audioOffset < fileSize else {
                throw MediaFileProbeError.malformed("The ID3 tag has no following audio data.")
            }
        }

        let searchCount = Int(min(UInt64(maximumMP3HeaderSearch), fileSize - audioOffset))
        let audioBytes = try read(handle, offset: audioOffset, count: searchCount)
        guard containsMPEGFrameHeader(audioBytes) else {
            throw MediaFileProbeError.malformed("No valid MPEG audio frame header was found.")
        }
    }

    private static func validateMP4(_ handle: FileHandle, fileSize: UInt64) throws {
        guard fileSize >= 16 else {
            throw MediaFileProbeError.malformed(
                "The file is too small to contain an MP4 file-type atom.")
        }
        let header = try read(handle, offset: 0, count: 8)
        guard header.count == 8, Array(header[4...7]) == Array("ftyp".utf8) else {
            throw MediaFileProbeError.malformed("The first MP4 atom is not a file-type atom.")
        }

        let atomSize =
            UInt64(header[0]) << 24
            | UInt64(header[1]) << 16
            | UInt64(header[2]) << 8
            | UInt64(header[3])
        guard atomSize >= 16, atomSize <= fileSize, atomSize <= maximumFileTypeAtomSize else {
            throw MediaFileProbeError.malformed("The MP4 file-type atom has an invalid size.")
        }

        let payload = try read(handle, offset: 8, count: Int(atomSize - 8))
        guard payload.count == Int(atomSize - 8), payload.count >= 8 else {
            throw MediaFileProbeError.malformed("The MP4 file-type atom is truncated.")
        }

        var brands: Set<String> = []
        for offset in stride(from: 0, through: payload.count - 4, by: 4) {
            if let brand = String(bytes: payload[offset..<offset + 4], encoding: .ascii) {
                brands.insert(brand)
            }
        }
        guard !brands.isDisjoint(with: supportedMP4Brands) else {
            throw MediaFileProbeError.unsupported("The MP4 file uses an unsupported brand.")
        }
    }

    private static func read(_ handle: FileHandle, offset: UInt64, count: Int) throws -> Data {
        do {
            try handle.seek(toOffset: offset)
            return try handle.read(upToCount: count) ?? Data()
        } catch {
            throw MediaFileProbeError.unreadable(error.localizedDescription)
        }
    }

    private static func containsMPEGFrameHeader(_ data: Data) -> Bool {
        let bytes = Array(data)
        guard bytes.count >= 4 else {
            return false
        }

        for index in 0...(bytes.count - 4) {
            let first = bytes[index]
            let second = bytes[index + 1]
            let third = bytes[index + 2]
            let version = (second >> 3) & 0x03
            let layer = (second >> 1) & 0x03
            let bitrate = (third >> 4) & 0x0F
            let sampleRate = (third >> 2) & 0x03
            if first == 0xFF,
                second & 0xE0 == 0xE0,
                version != 0x01,
                layer != 0,
                bitrate != 0x0F,
                sampleRate != 0x03
            {
                return true
            }
        }
        return false
    }
}
