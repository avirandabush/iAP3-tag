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
        HStack {
            Button {
                let urls = pickerService.openFolderPicker()
                Task { await viewModel.requestImport(urls) }
            } label: {
                Image(systemName: "folder.fill.badge.plus")
                    .foregroundStyle(.blue)
            }
            .padding(0)
            .padding(.trailing, 10)
            .help("Choose Folders")
            .buttonStyle(.glass)
            .disabled(viewModel.isImporting || viewModel.isSaving)

            Button {
                let urls = pickerService.openFilePicker()
                Task { await viewModel.requestImport(urls) }
            } label: {
                Image(systemName: "document.badge.plus.fill")
                    .foregroundStyle(.blue)
            }
            .padding(0)
            .padding(.trailing, 10)
            .help("Choose Files")
            .buttonStyle(.glass)
            .disabled(viewModel.isImporting || viewModel.isSaving)

            Button {
                viewModel.clearFiles()
            } label: {
                Image(systemName: "delete.forward.fill")
                    .foregroundStyle(.blue)
            }
            .padding(0)
            .help("Clear All Files")
            .buttonStyle(.glass)
            .disabled(viewModel.filesList.isEmpty || viewModel.isImporting || viewModel.isSaving)
        }
    }
}

#Preview {
    LeftToolbar(viewModel: AppViewModel())
}
