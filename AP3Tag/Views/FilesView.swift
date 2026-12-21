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

    var body: some View {
        ZStack {
            if viewModel.filesList.isEmpty {
                Text("Please select files")
            } else {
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
                .background(.clear)
            }
        }
        .padding(0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.blue.opacity(0.2))
    }

    private func fileRowView(_ file: MediaFile) -> some View {
        VStack {
            HStack {
                Image(systemName: file.format == .mp3 ? "music.note" : "film")
                    .foregroundStyle(.blue)

                Text(file.url.lastPathComponent)
                    .lineLimit(1)

                Spacer()
            }
            .padding(.vertical, 4)

            Divider()
        }
    }
}

#Preview {
    FilesView(viewModel: AppViewModel())
}
