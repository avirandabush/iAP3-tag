//
//  FilesView.swift
//  AP3Tag
//
//  Created by Aviran Dabush on 26/11/2025.
//

import AP3TagApplication
import AP3TagLibrary
import SwiftUI

struct FilesView: View {
    @Bindable var viewModel: AppViewModel
    @State private var pickerService = FilePickerService()

    var body: some View {
        Group {
            if viewModel.filesList.isEmpty {
                emptyLibraryContent
            } else {
                libraryList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var emptyLibraryContent: some View {
        if viewModel.isImporting {
            ContentUnavailableView {
                Label("Scanning Files", systemImage: "doc.viewfinder")
            } description: {
                ProgressView("Looking for supported media…")
            }
        } else {
            ContentUnavailableView {
                Label("No Media Files", systemImage: "music.note.list")
            } description: {
                Text("Choose audio or video files, or open a folder to get started.")
            } actions: {
                Button("Choose Files…") {
                    importFiles()
                }
                Button("Choose Folder…") {
                    importFolder()
                }
                .disabled(viewModel.isSaving)
            }
        }
    }

    private var libraryList: some View {
        List(
            selection: Binding(
                get: { viewModel.selectedFileIDs },
                set: { viewModel.requestSelection($0) }
            )
        ) {
            ForEach(viewModel.filesList) { file in
                fileRowView(file)
                    .tag(file.id)
            }
        }
        .listStyle(.sidebar)
        .overlay(alignment: .top) {
            if viewModel.isImporting {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Scanning files…")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .padding(.top, 12)
                .allowsHitTesting(false)
            }
        }
    }

    private func fileRowView(_ file: MediaFile) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon(for: file.format))
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 3) {
                Text(file.url.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(file.url.deletingLastPathComponent().path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(file.url.lastPathComponent)
        .accessibilityValue("\(file.format.rawValue.uppercased()), \(file.url.path)")
    }

    private func icon(for format: MediaFileFormat) -> String {
        switch format {
        case .mp3, .m4a:
            "music.note"
        case .mp4:
            "film"
        }
    }

    private func importFiles() {
        guard !viewModel.isImporting, !viewModel.isSaving else {
            return
        }
        let urls = pickerService.openFilePicker()
        Task { await viewModel.requestImport(urls) }
    }

    private func importFolder() {
        guard !viewModel.isImporting, !viewModel.isSaving else {
            return
        }
        let urls = pickerService.openFolderPicker()
        Task { await viewModel.requestImport(urls) }
    }
}

#Preview {
    FilesView(viewModel: AppViewModel())
}
