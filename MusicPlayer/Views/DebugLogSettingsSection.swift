import SwiftUI
import UIKit

/// Settings → "Debug Log": lets the user export one file describing what the app did
/// (imports, song identification, lyrics timing, shuffle) so bugs can be diagnosed.
struct DebugLogSettingsSection: View {
    @AppStorage(DebugLog.enabledDefaultsKey) private var isEnabled = true
    @State private var exportURL: ExportedLogFile?
    @State private var sizeText = DebugLog.currentSizeDescription
    @State private var showClearConfirm = false

    var body: some View {
        Section {
            Toggle(isOn: $isEnabled) {
                Label("Record Debug Log", systemImage: "doc.text.magnifyingglass")
            }
            .onChange(of: isEnabled) { _, newValue in
                if newValue {
                    DebugLog.log(.app, "Debug log turned on")
                }
            }

            Button {
                DebugLog.log(.app, "Debug log exported")
                // Give the background writer a moment to flush the line above.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    if let url = DebugLog.exportFile() {
                        exportURL = ExportedLogFile(url: url)
                    }
                }
            } label: {
                Label("Export Debug Log", systemImage: "square.and.arrow.up")
            }

            Button(role: .destructive) {
                showClearConfirm = true
            } label: {
                Label("Clear Debug Log", systemImage: "trash")
            }

            LabeledContent("Log Size", value: sizeText)
        } header: {
            Text("Debug Log")
        } footer: {
            Text("Records what imports, song identification, lyrics timing and shuffle are doing. Stays on this phone unless you export it.")
        }
        .onAppear { sizeText = DebugLog.currentSizeDescription }
        .confirmationDialog("Clear the debug log?", isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button("Clear Log", role: .destructive) {
                DebugLog.clear()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    sizeText = DebugLog.currentSizeDescription
                }
            }
        }
        .sheet(item: $exportURL) { file in
            ActivityShareSheet(items: [file.url])
        }
    }
}

struct ExportedLogFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
