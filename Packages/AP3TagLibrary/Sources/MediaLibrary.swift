import Foundation

private struct SecurityScopeAccess: Sendable {
    let url: URL
    let didStart: Bool

    func stop() {
        if didStart {
            url.stopAccessingSecurityScopedResource()
        }
    }
}

public actor MediaLibrary {
    private var files: [MediaFile] = []
    private var selectedFileIDs: Set<String> = []
    private var securityScopes: [URL: SecurityScopeAccess] = [:]
    private var isImporting = false

    public init() {}

    deinit {
        for access in securityScopes.values {
            access.stop()
        }
    }

    public func snapshot() -> MediaLibrarySnapshot {
        MediaLibrarySnapshot(files: files, selectedFileIDs: selectedFileIDs)
    }

    public func setSelection(_ fileIDs: Set<String>) throws {
        let knownIDs = Set(files.map(\.id))
        let unknownIDs = fileIDs.subtracting(knownIDs).sorted()
        guard unknownIDs.isEmpty else {
            throw MediaLibraryError.unknownSelectedFiles(unknownIDs)
        }
        selectedFileIDs = fileIDs
    }

    public func importSources(
        _ sources: [URL],
        choice: MediaLibraryImportChoice
    ) async throws -> MediaLibraryImportReport {
        if choice == .cancel {
            return MediaLibraryImportReport(
                outcome: .cancelled,
                addedFiles: [],
                skippedFiles: [],
                libraryFileCount: files.count
            )
        }
        try Task.checkCancellation()
        guard !isImporting else {
            throw MediaLibraryError.importAlreadyInProgress
        }
        guard !sources.isEmpty else {
            return MediaLibraryImportReport(
                outcome: .noSources,
                addedFiles: [],
                skippedFiles: [],
                libraryFileCount: files.count
            )
        }

        isImporting = true
        defer {
            isImporting = false
        }

        var roots: [MediaLibraryScanRoot] = []
        var seenRootKeys: Set<URL> = []
        var newlyAcquiredScopes: [URL: SecurityScopeAccess] = [:]
        for source in sources {
            let key =
                source.isFileURL
                ? source.resolvingSymlinksInPath().standardizedFileURL
                : source.standardizedFileURL
            guard seenRootKeys.insert(key).inserted else {
                continue
            }
            roots.append(MediaLibraryScanRoot(url: source, key: key))
            if source.isFileURL, securityScopes[key] == nil {
                let didStart = source.startAccessingSecurityScopedResource()
                newlyAcquiredScopes[key] = SecurityScopeAccess(url: source, didStart: didStart)
            }
        }

        let scanTask = Task.detached(priority: .userInitiated) {
            try MediaLibraryScanner.scan(roots: roots)
        }

        do {
            let scanResult = try await withTaskCancellationHandler {
                try await scanTask.value
            } onCancel: {
                scanTask.cancel()
            }
            try Task.checkCancellation()
            return commit(scanResult, choice: choice, newScopes: newlyAcquiredScopes)
        } catch {
            for access in newlyAcquiredScopes.values {
                access.stop()
            }
            throw error
        }
    }

    public func clear() {
        files = []
        selectedFileIDs = []
        for access in securityScopes.values {
            access.stop()
        }
        securityScopes = [:]
    }

    private func commit(
        _ scanResult: MediaLibraryScanResult,
        choice: MediaLibraryImportChoice,
        newScopes: [URL: SecurityScopeAccess]
    ) -> MediaLibraryImportReport {
        let existingIDs = Set(files.map(\.id))
        let newlyAddedFiles: [MediaFile]
        switch choice {
        case .replace:
            newlyAddedFiles = scanResult.files
        case .add:
            newlyAddedFiles = scanResult.files.filter { !existingIDs.contains($0.id) }
        case .cancel:
            preconditionFailure("Cancelled imports do not reach commit.")
        }

        let nextFiles: [MediaFile]
        switch choice {
        case .replace:
            nextFiles = scanResult.files
            selectedFileIDs = nextFiles.first.map { [$0.id] } ?? []
        case .add:
            nextFiles = (files + newlyAddedFiles).sorted(by: Self.fileOrder)
            if selectedFileIDs.isEmpty, let firstFile = nextFiles.first {
                selectedFileIDs = [firstFile.id]
            }
        case .cancel:
            preconditionFailure("Cancelled imports do not reach commit.")
        }
        files = nextFiles

        let addedIDs = Set(newlyAddedFiles.map(\.id))
        let requiredRootKeys = Set(
            addedIDs.flatMap { scanResult.rootsByFileID[$0] ?? [] }
        )
        retainScopes(requiredRootKeys, choice: choice, newScopes: newScopes)

        return MediaLibraryImportReport(
            outcome: .completed,
            addedFiles: newlyAddedFiles,
            skippedFiles: scanResult.issues,
            libraryFileCount: files.count
        )
    }

    private func retainScopes(
        _ requiredRootKeys: Set<URL>,
        choice: MediaLibraryImportChoice,
        newScopes: [URL: SecurityScopeAccess]
    ) {
        switch choice {
        case .replace:
            var retainedScopes: [URL: SecurityScopeAccess] = [:]
            for key in requiredRootKeys {
                if let access = newScopes[key] ?? securityScopes[key] {
                    retainedScopes[key] = access
                }
            }
            for (key, access) in securityScopes where retainedScopes[key] == nil {
                access.stop()
            }
            for (key, access) in newScopes where retainedScopes[key] == nil {
                access.stop()
            }
            securityScopes = retainedScopes
        case .add:
            for (key, access) in newScopes {
                if requiredRootKeys.contains(key) {
                    securityScopes[key] = access
                } else {
                    access.stop()
                }
            }
        case .cancel:
            for access in newScopes.values {
                access.stop()
            }
        }
    }

    private static func fileOrder(_ lhs: MediaFile, _ rhs: MediaFile) -> Bool {
        lhs.canonicalURL.path.localizedStandardCompare(rhs.canonicalURL.path) == .orderedAscending
    }
}
