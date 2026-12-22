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
                    .frame(minWidth: 280, idealWidth: 380, maxWidth: .infinity)

                MetadataFormView(appVM: viewModel)
                    .frame(minWidth: 400, idealWidth: 500, maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                LeftToolbar(viewModel: viewModel)
            }

            ToolbarItem(placement: .principal) {
                Text("AP3Tag")
                    .font(.headline)
            }

            ToolbarItem(placement: .automatic) {
                RightToolbar(viewModel: viewModel)
            }
        }
        .navigationTitle("Metadata Editor")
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
        .alert(
            "Allow Possible Metadata Loss?",
            isPresented: $viewModel.isLossySaveConfirmationPresented
        ) {
            Button("Save Anyway", role: .destructive) {
                Task { await viewModel.resolveLossySaveConfirmation(true) }
            }
            Button("Cancel", role: .cancel) {
                Task { await viewModel.resolveLossySaveConfirmation(false) }
            }
        } message: {
            Text(viewModel.lossySaveConfirmationMessage)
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
