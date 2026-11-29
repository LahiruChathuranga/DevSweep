import SwiftUI
import DevSweepKit

struct HistoryView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var confirmClear = false

    var body: some View {
        let model = environment.history
        Group {
            if model.records.isEmpty {
                ContentUnavailableView("No cleanups yet", systemImage: "clock.arrow.circlepath",
                                       description: Text("Cleanups you run will be listed here."))
            } else {
                List {
                    Section {
                        HStack {
                            Text("Total recovered").foregroundStyle(.secondary)
                            Spacer()
                            Text(ByteFormat.string(model.totalBytes)).font(.headline).monospacedDigit()
                        }
                    }
                    Section("Cleanups") {
                        ForEach(model.records) { record in
                            DisclosureGroup {
                                ForEach(record.paths, id: \.self) { path in
                                    Text((path as NSString).abbreviatingWithTildeInPath)
                                        .font(.caption).foregroundStyle(.secondary)
                                        .lineLimit(1).truncationMode(.middle)
                                }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(record.categoryNames.joined(separator: ", "))
                                        Text(record.date.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text(ByteFormat.string(record.bytesRecovered)).monospacedDigit()
                                        Text("\(record.itemCount) items" + (record.failedCount > 0 ? " · \(record.failedCount) failed" : ""))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Cleanup History")
        .toolbar {
            ToolbarItem {
                Button("Clear History", role: .destructive) { confirmClear = true }
                    .disabled(model.records.isEmpty)
            }
        }
        .confirmationDialog("Clear cleanup history?", isPresented: $confirmClear) {
            Button("Clear History", role: .destructive) { Task { await model.clear() } }
        } message: {
            Text("This only removes the log. It doesn't restore or delete any files.")
        }
        .task { await model.load() }
    }
}
