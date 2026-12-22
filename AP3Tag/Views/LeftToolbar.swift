//
//  LeftToolbar.swift
//  AP3Tag
//
//  Created by Aviran Dabush on 26/11/2025.
//

import AP3TagApplication
import SwiftUI

struct LeftToolbar: View {
    @Bindable var viewModel: AppViewModel
    @State private var pickerService = FilePickerService()

    var body: some View {
        Menu {
            Button("Choose Files…", systemImage: "doc.badge.plus") {
                importFiles()
            }
            Button("Choose Folder…", systemImage: "folder.badge.plus") {
                importFolder()
            }

            Divider()

            Button("Clear Library", systemImage: "trash", role: .destructive) {
                viewModel.clearFiles()
            }
            .disabled(viewModel.filesList.isEmpty)
        } label: {
            Label("Open", systemImage: "folder.badge.plus")
        }
        .menuStyle(.borderlessButton)
        .help("Open files or folders")
        .disabled(viewModel.isImporting || viewModel.isSaving)
    }

    private func importFiles() {
        let urls = pickerService.openFilePicker()
        Task { await viewModel.requestImport(urls) }
    }

    private func importFolder() {
        let urls = pickerService.openFolderPicker()
        Task { await viewModel.requestImport(urls) }
    }
}

#Preview {
    LeftToolbar(viewModel: AppViewModel())
}
