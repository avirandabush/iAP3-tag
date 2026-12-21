import AP3TagApplication
import AP3TagDomain
import AP3TagLibrary
import SwiftUI

struct MetadataFormView: View {
    @Bindable var appVM: AppViewModel

    var body: some View {
        Group {
            if appVM.selectedFileIDs.isEmpty {
                Text("Choose file(s) to start.")
            } else {
                ScrollView {
                    VStack(alignment: .leading) {
                        if appVM.selectedFiles.count == 1, let file = appVM.selectedFiles.first {
                            Text(file.url.lastPathComponent)
                                .font(.title)
                                .padding(16)
                        } else {
                            Text("\(appVM.selectedFileIDs.count) files selected")
                                .font(.title)
                                .padding(16)
                        }

                        Divider()

                        if appVM.isLoadingMetadata {
                            ProgressView("Reading metadata…")
                                .frame(maxWidth: .infinity)
                                .padding()
                        }

                        metadataField(title: "Title", field: .title)
                        metadataField(title: "Artist", field: .artist)
                        metadataField(title: "Album", field: .album)
                        metadataField(title: "Album Artist", field: .albumArtist)
                        metadataField(title: "Composer", field: .composer)
                        metadataField(title: "Conductor", field: .conductor)
                        metadataField(title: "Content Grouping", field: .contentGrouping)
                        metadataField(title: "Lyricist", field: .lyricist)
                        metadataField(title: "Mix Artist", field: .mixArtist)
                        metadataField(title: "Publisher", field: .publisher)
                        metadataField(title: "Subtitle", field: .subtitle)
                        metadataField(title: "Genre", field: .genre)
                        metadataField(title: "Comment", field: .comment)
                        metadataField(title: "Initial Key", field: .initialKey)
                        metadataIntegerField(title: "Year", field: .year)
                        metadataIntegerField(title: "Beats Per Minute", field: .beatsPerMinute)
                        metadataPositionField(title: "Disc Position", field: .discPosition)
                        metadataPositionField(title: "Track Position", field: .trackPosition)
                        metadataField(title: "Original Filename", field: .originalFilename)
                        metadataField(title: "Encoded By", field: .encodedBy)
                        metadataField(title: "Copyright", field: .copyright)

                        if let validationMessage = appVM.validationMessage {
                            Text(validationMessage)
                                .foregroundStyle(.red)
                                .font(.caption)
                                .padding(.top, 8)
                        }

                        ForEach(appVM.selectedFiles) { file in
                            if let error = appVM.metadataError(for: file.id) {
                                Label(
                                    "\(file.url.lastPathComponent): \(error)",
                                    systemImage: "exclamationmark.triangle"
                                )
                                .foregroundStyle(.red)
                                .font(.caption)
                                .padding(.top, 8)
                            }
                        }

                        Divider()
                            .padding(.vertical, 12)

                        metadataStrictField(title: "Size In Bytes", value: appVM.fileSizeText())
                        metadataStrictField(
                            title: "Length In Milliseconds",
                            value: appVM.durationText()
                        )

                        Spacer()
                    }
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.blue.opacity(0.4))
        .disabled(appVM.isImporting || appVM.isSaving)
    }

    private func metadataField(title: String, field: MetadataField) -> some View {
        fieldRow(title: title) {
            TextField(
                title,
                text: Binding(
                    get: { appVM.text(for: field) },
                    set: { appVM.setText($0, for: field) }
                ),
                prompt: Text(appVM.placeholder(for: field))
            )
            .textFieldStyle(.roundedBorder)
        }
    }

    private func metadataIntegerField(title: String, field: MetadataField) -> some View {
        fieldRow(title: title) {
            TextField(
                title,
                text: Binding(
                    get: { appVM.text(for: field) },
                    set: { appVM.setInteger($0, for: field) }
                ),
                prompt: Text(appVM.placeholder(for: field))
            )
            .textFieldStyle(.roundedBorder)
        }
    }

    private func metadataPositionField(title: String, field: MetadataField) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
            HStack {
                TextField(
                    "Number",
                    text: Binding(
                        get: { appVM.positionText(for: field, isTotal: false) },
                        set: { appVM.setPosition($0, for: field, isTotal: false) }
                    ),
                    prompt: Text(appVM.positionPlaceholder(for: field, isTotal: false))
                )
                .textFieldStyle(.roundedBorder)

                Text("of")
                    .font(.caption)

                TextField(
                    "Total",
                    text: Binding(
                        get: { appVM.positionText(for: field, isTotal: true) },
                        set: { appVM.setPosition($0, for: field, isTotal: true) }
                    ),
                    prompt: Text(appVM.positionPlaceholder(for: field, isTotal: true))
                )
                .textFieldStyle(.roundedBorder)
            }
        }
        .padding(.top, 8)
    }

    private func fieldRow<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
            content()
        }
        .padding(.top, 8)
    }

    private func metadataStrictField(title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 4) {
            Text(title)
                .font(.headline)
            Spacer()
            Text(value)
                .font(.subheadline)
                .multilineTextAlignment(.trailing)
        }
        .padding(.top, 8)
    }
}

#Preview {
    MetadataFormView(appVM: AppViewModel())
}
