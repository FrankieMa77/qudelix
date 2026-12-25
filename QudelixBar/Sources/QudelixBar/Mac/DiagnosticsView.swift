import AppKit
import SwiftUI

struct DiagnosticsView: View {
    @ObservedObject var log = DebugLog.shared
    @EnvironmentObject private var form: DeviceForm
    @State private var copied = false

    private var lines: [String] { form.pinnedLines ?? log.lines }

    var body: some View {
        Fold(title: "Diagnostics", summary: "\(lines.count) lines", isOpen: $form.logOpen) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    BlockButton(copied ? "Copied" : "Copy", height: 22) { copy() }
                        .disabled(lines.isEmpty)
                        .help("Copy everything shown here to the clipboard")
                    if let url = log.fileURL {
                        BlockButton("Reveal log", height: 22) {
                            NSApp.activate(ignoringOtherApps: true)
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                        .help("Show the full log file in Finder. It records the names "
                              + "of your audio devices — worth a glance before sending it.")
                    }
                    Spacer()
                    Text(verbatim: "\(lines.count) lines")
                        .font(Face.data)
                        .foregroundStyle(Tone.muted)
                }
                transcript
            }
        }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { idx, line in
                        Text(verbatim: line)
                            .font(Face.data)
                            .foregroundStyle(Tone.secondary)
                            .textSelection(.enabled)
                            .id(idx)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }
            .frame(height: 200)
            .background { Rectangle().fill(Tone.panel) }
            .onAppear { proxy.scrollTo(lines.count - 1, anchor: .bottom) }
            .onChange(of: lines.count) { _, n in proxy.scrollTo(n - 1, anchor: .bottom) }
        }
    }
}
