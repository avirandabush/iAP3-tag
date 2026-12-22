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
                viewModel.undo()
            } label: {
                Label("Undo", systemImage: "arrow.uturn.backward")
            }
            .labelStyle(.iconOnly)
            .help("Undo")
            .disabled(!viewModel.canUndo || viewModel.isSaving || viewModel.isImporting)

            Button {
                viewModel.redo()
            } label: {
                Label("Redo", systemImage: "arrow.uturn.forward")
            }
            .labelStyle(.iconOnly)
            .help("Redo")
            .disabled(!viewModel.canRedo || viewModel.isSaving || viewModel.isImporting)

            Menu {
                Button("Clear Metadata Fields", systemImage: "delete.left") {
                    viewModel.deleteFields()
                }
                .disabled(viewModel.selectedFileIDs.isEmpty)

                Button(
                    "Discard Unsaved Changes",
                    systemImage: "arrow.uturn.backward",
                    role: .destructive
                ) {
                    viewModel.cancelChanges()
                }
                .disabled(!viewModel.hasUnsavedChanges)
            } label: {
                Label("Edit", systemImage: "slider.horizontal.3")
            }
            .help("Metadata editing actions")
            .disabled(viewModel.isSaving || viewModel.isImporting)

            Button {
                Task { await viewModel.saveChanges() }
            } label: {
                Label("Save", systemImage: "square.and.arrow.down")
            }
            .help("Save changes")
            .disabled(!viewModel.hasUnsavedChanges || viewModel.isSaving || viewModel.isImporting)
        }
    }
}

#Preview {
    RightToolbar(viewModel: AppViewModel())
}
