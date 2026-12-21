//
//  RightToolbar.swift
//  AP3Tag
//
//  Created by Aviran Dabush on 26/11/2025.
//

import AP3TagApplication
import SwiftUI

struct RightToolbar: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        HStack {
            Button {
                viewModel.deleteFields()
            } label: {
                Image(systemName: "delete.backward.fill")
                    .foregroundStyle(.blue)
            }
            .padding(0)
            .padding(.trailing, 10)
            .help("Delete all fields")
            .buttonStyle(.glass)
            .disabled(viewModel.selectedFileIDs.isEmpty || viewModel.isSaving)

            Button {
                viewModel.cancelChanges()
            } label: {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.blue)
            }
            .padding(0)
            .padding(.trailing, 10)
            .help("Cancel changes")
            .buttonStyle(.glass)
            .disabled(!viewModel.hasUnsavedChanges || viewModel.isSaving)

            Button {
                viewModel.undo()
            } label: {
                Image(systemName: "arrow.uturn.backward.circle.fill")
                    .foregroundStyle(.blue)
            }
            .padding(0)
            .padding(.trailing, 10)
            .help("Undo")
            .buttonStyle(.glass)
            .disabled(!viewModel.canUndo || viewModel.isSaving)

            Button {
                viewModel.redo()
            } label: {
                Image(systemName: "arrow.uturn.forward.circle.fill")
                    .foregroundStyle(.blue)
            }
            .padding(0)
            .padding(.trailing, 10)
            .help("Redo")
            .buttonStyle(.glass)
            .disabled(!viewModel.canRedo || viewModel.isSaving)

            Button {
                Task { await viewModel.saveChanges() }
            } label: {
                Image(systemName: "square.and.arrow.down.fill")
                    .foregroundStyle(.blue)
            }
            .padding(0)
            .help("Save changes")
            .buttonStyle(.glass)
            .disabled(!viewModel.hasUnsavedChanges || viewModel.isSaving)
        }
    }
}

#Preview {
    RightToolbar(viewModel: AppViewModel())
}
