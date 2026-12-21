//
//  HomeView.swift
//  AP3Tag
//
//  Created by Aviran Dabush on 26/11/2025.
//

import AP3TagApplication
import AP3TagLibrary
import SwiftUI

struct HomeView: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        ZStack {
            HSplitView {
                FilesView(viewModel: viewModel)
                    .frame(minWidth: 400, idealWidth: 600, maxWidth: .infinity)

                MetadataFormView(appVM: viewModel)
                    .frame(width: 400)
            }
            .frame(minWidth: 1000, minHeight: 500)
        }

        .navigationTitle("")

        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                LeftToolbar(viewModel: viewModel)
            }

            ToolbarItem(placement: .principal) {
                Text("AP3Tag - Files Metadata Editor")
                    .padding()
            }

            ToolbarItem(placement: .automatic) {
                RightToolbar(viewModel: viewModel)
            }
        }
        .confirmationDialog(
            "Open files",
            isPresented: $viewModel.isImportChoicePresented,
            titleVisibility: .visible
        ) {
            Button("Replace current files", role: .destructive) {
                Task { await viewModel.resolveImportChoice(.replace) }
            }
            Button("Add to current files") {
                Task { await viewModel.resolveImportChoice(.add) }
            }
            Button("Cancel", role: .cancel) {
                Task { await viewModel.resolveImportChoice(.cancel) }
            }
        } message: {
            Text("Choose whether to replace the current library or add to it.")
        }
        .alert("Unsaved changes", isPresented: $viewModel.isUnsavedChangesPresented) {
            Button("Save") {
                Task { await viewModel.resolveUnsavedChanges(.save) }
            }
            Button("Discard", role: .destructive) {
                Task { await viewModel.resolveUnsavedChanges(.discard) }
            }
            Button("Cancel", role: .cancel) {
                Task { await viewModel.resolveUnsavedChanges(.cancel) }
            }
        } message: {
            Text(
                "Save or discard your edits before changing the selection or replacing the library."
            )
        }
        .alert(viewModel.statusTitle, isPresented: $viewModel.isStatusPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.statusMessage)
        }
    }
}

#Preview {
    HomeView(viewModel: AppViewModel())
}
