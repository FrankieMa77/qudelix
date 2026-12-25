import AppKit
import SwiftUI

struct DiagnosticsView: View {
    @ObservedObject var log = DebugLog.shared
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button(copied ? "Copied" : "Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(log.lines.joined(separator: "\n"),
                                                   forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                }
                .disabled(log.lines.isEmpty)
                .help("Copy everything shown here to the clipboard")

                if let url = log.fileURL {
                    Button("Reveal log") {
                        NSApp.activate(ignoringOtherApps: true)
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                    .help("Show the full log file in Finder. It records the names "
                          + "of your audio devices — worth a glance before sending it.")
                }
                Spacer()
                Text("\(log.lines.count) lines")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .font(.system(size: 10))

            transcript
        }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(log.lines.enumerated()), id: \.offset) { idx, line in
                        Text(line)
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .id(idx)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(5)
            }
            .frame(height: 110)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
            .onChange(of: log.lines.count) { _, n in
                withAnimation { proxy.scrollTo(n - 1, anchor: .bottom) }
            }
        }
    }
}
