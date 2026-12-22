import AP3TagApplication
import AP3TagDomain
import AP3TagLibrary
import SwiftUI

struct MetadataFormView: View {
    @Bindable var appVM: AppViewModel

    var body: some View {
        Group {
            if appVM.selectedFileIDs.isEmpty {
                ContentUnavailableView(
                    "No File Selected",
                    systemImage: "tag",
                    description: Text("Select one or more files to view and edit their metadata.")
                )
            } else {
                metadataForm
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var metadataForm: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    if appVM.selectedFiles.count == 1, let file = appVM.selectedFiles.first {
                        Text(file.url.lastPathComponent)
                            .font(.title2.weight(.semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else {
                        Text("\(appVM.selectedFileIDs.count) Files Selected")
                            .font(.title2.weight(.semibold))
                    }

                    HStack(spacing: 12) {
                        if appVM.hasUnsavedChanges {
                            Label("Unsaved Changes", systemImage: "circle.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                        if appVM.isLoadingMetadata {
                            ProgressView("Reading metadata…")
                                .controlSize(.small)
                        }
                        if appVM.isSaving {
                            ProgressView("Saving changes…")
                                .controlSize(.small)
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Common Metadata") {
                metadataField(title: "Title", field: .title)
                metadataField(title: "Artist", field: .artist)
                metadataField(title: "Album", field: .album)
                metadataField(title: "Album Artist", field: .albumArtist)
                metadataField(title: "Genre", field: .genre)
                metadataField(title: "Comment", field: .comment)
            }

            Section("Contributors") {
                metadataField(title: "Composer", field: .composer)
                metadataField(title: "Conductor", field: .conductor)
                metadataField(title: "Lyricist", field: .lyricist)
                metadataField(title: "Mix Artist", field: .mixArtist)
                metadataField(title: "Publisher", field: .publisher)
            }

            Section("Track and Release") {
                metadataPositionField(title: "Track", field: .trackPosition)
                metadataPositionField(title: "Disc", field: .discPosition)
                metadataIntegerField(title: "Year", field: .year)
                metadataIntegerField(title: "Beats Per Minute", field: .beatsPerMinute)
            }

            Section("Additional Tags") {
                metadataField(title: "Content Grouping", field: .contentGrouping)
                metadataField(title: "Subtitle", field: .subtitle)
                metadataField(title: "Initial Key", field: .initialKey)
                metadataField(title: "Original Filename", field: .originalFilename)
                metadataField(title: "Encoded By", field: .encodedBy)
                metadataField(title: "Copyright", field: .copyright)
            }

            Section("File Details") {
                LabeledContent("Size") {
                    Text(appVM.fileSizeText())
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                LabeledContent("Duration") {
                    Text(appVM.durationText())
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            if let validationMessage = appVM.validationMessage {
                Section("Input Issue") {
                    Label(validationMessage, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            }

            if appVM.selectedFiles.contains(where: {
                appVM.metadataError(for: $0.id) != nil || appVM.saveError(for: $0.id) != nil
            }) {
                Section("File Issues") {
                    ForEach(appVM.selectedFiles) { file in
                        if let error = appVM.metadataError(for: file.id) {
                            Label(
                                "\(file.url.lastPathComponent): \(error)",
                                systemImage: "exclamationmark.triangle"
                            )
                            .foregroundStyle(.red)
                        }
                        if let error = appVM.saveError(for: file.id) {
                            Label(
                                "\(file.url.lastPathComponent): Save failed: \(error)",
                                systemImage: "exclamationmark.triangle"
                            )
                            .foregroundStyle(.red)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .disabled(appVM.isImporting || appVM.isSaving)
    }

    private func metadataField(title: String, field: MetadataField) -> some View {
        TextField(
            title,
            text: Binding(
                get: { appVM.text(for: field) },
                set: { appVM.setText($0, for: field) }
            ),
            prompt: Text(appVM.placeholder(for: field))
        )
    }

    private func metadataIntegerField(title: String, field: MetadataField) -> some View {
        TextField(
            title,
            text: Binding(
                get: { appVM.text(for: field) },
                set: { appVM.setInteger($0, for: field) }
            ),
            prompt: Text(appVM.placeholder(for: field))
        )
    }

    private func metadataPositionField(title: String, field: MetadataField) -> some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                TextField(
                    "Number",
                    text: Binding(
                        get: { appVM.positionText(for: field, isTotal: false) },
                        set: { appVM.setPosition($0, for: field, isTotal: false) }
                    ),
                    prompt: Text(appVM.positionPlaceholder(for: field, isTotal: false))
                )
                .frame(minWidth: 60)

                Text("of")
                    .foregroundStyle(.secondary)

                TextField(
                    "Total",
                    text: Binding(
                        get: { appVM.positionText(for: field, isTotal: true) },
                        set: { appVM.setPosition($0, for: field, isTotal: true) }
                    ),
                    prompt: Text(appVM.positionPlaceholder(for: field, isTotal: true))
                )
                .frame(minWidth: 60)
            }
            .frame(maxWidth: 220)
        }
    }
}

#Preview {
    MetadataFormView(appVM: AppViewModel())
}
