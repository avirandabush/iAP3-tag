//
//  FilePickerService.swift
//  AP3Tag
//
//  Created by Aviran Dabush on 26/11/2025.
//

import AppKit
import UniformTypeIdentifiers

@MainActor
final class FilePickerService {
    private let supportedContentTypes: [UTType] = [.mp3, .mpeg4Audio, .mpeg4Movie]

    func openFolderPicker() -> [URL] {
        showPanel(canChooseFiles: false, canChooseDirectories: true)
    }

    func openFilePicker() -> [URL] {
        showPanel(canChooseFiles: true, canChooseDirectories: false)
    }

    private func showPanel(canChooseFiles: Bool, canChooseDirectories: Bool) -> [URL] {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = canChooseFiles
        panel.canChooseDirectories = canChooseDirectories

        panel.allowedContentTypes = supportedContentTypes
        return panel.runModal() == .OK ? panel.urls : []
    }
}
