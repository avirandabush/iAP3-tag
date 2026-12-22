//
//  AP3TagApp.swift
//  AP3Tag
//
//  Created by Aviran Dabush on 25/11/2025.
//

import AP3TagApplication
import SwiftUI

@main
struct AP3TagApp: App {
    @State private var viewModel = AppViewModel()
    @State private var pickerService = FilePickerService()

    var body: some Scene {
        WindowGroup {
            HomeView(viewModel: viewModel)
                .frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1_120, height: 760)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Files…") {
                    importFiles()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Open Folder…") {
                    importFolder()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            }

            CommandGroup(replacing: .saveItem) {
                Button("Save Changes") {
                    Task { await viewModel.saveChanges() }
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(
                    !viewModel.hasUnsavedChanges || viewModel.isSaving || viewModel.isImporting)
            }

            CommandGroup(replacing: .undoRedo) {
                Button("Undo") {
                    viewModel.undo()
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!viewModel.canUndo || viewModel.isSaving || viewModel.isImporting)

                Button("Redo") {
                    viewModel.redo()
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!viewModel.canRedo || viewModel.isSaving || viewModel.isImporting)
            }

            CommandGroup(after: .undoRedo) {
                Button("Discard Changes") {
                    viewModel.cancelChanges()
                }
                .disabled(
                    !viewModel.hasUnsavedChanges || viewModel.isSaving || viewModel.isImporting)
            }
        }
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
