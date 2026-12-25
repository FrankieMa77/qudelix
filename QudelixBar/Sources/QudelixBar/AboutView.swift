import AppKit
import SwiftUI

struct AboutView: View {
    @EnvironmentObject private var controller: QudelixController
    @EnvironmentObject private var micGuard: A2dpGuard
    @EnvironmentObject private var form: DeviceForm

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            microphone
            if controller.hasPinnedBluetoothDevice {
                bluetooth
            }
            about
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var microphone: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "Microphone guard")
            BlockMenu(title: "Microphone guard", value: micGuard.mode.label, fills: true) {
                ForEach(A2dpGuard.Mode.allCases) { mode in
                    Toggle(isOn: Binding(get: { micGuard.mode == mode },
                                         set: { if $0 { micGuard.setMode(mode) } })) {
                        Text(verbatim: mode.label)
                    }
                }
            }
            note("When something takes over your headphones' microphone, "
                 + "Bluetooth playback drops to voice quality — this can "
                 + "leave it alone, warn you, or put the Mac's built-in "
                 + "microphone back.")
        }
    }

    private var bluetooth: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "Bluetooth")
            BlockButton("Forget the remembered Bluetooth device") {
                controller.forgetBluetoothDevice()
            }
            .help("Forget the remembered Bluetooth device and look for another")
        }
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "About", trailing: Self.appName)
            Text(verbatim: "Version \(Self.versionLine)")
                .font(Face.caption)
                .foregroundStyle(Tone.text)
                .textSelection(.enabled)
            note("An unofficial menu bar companion for the Qudelix 5K. Not "
                 + "affiliated with, endorsed by, or supported by Qudelix, Inc.")
            row("Licence") {
                Text(verbatim: "MIT · \(Self.copyrightYear)")
                    .font(Face.caption)
                link(Self.siteDisplay, url: Self.siteURL)
            }
            row("Source") {
                link(Self.repoDisplay, url: Self.repoURL)
            }
            updates
        }
    }

    private var updates: some View {
        row("Updates") {
            if let result = form.updateResult, !form.checking {
                Text(verbatim: UpdateCheck.summary(result))
                    .font(Face.caption)
                    .foregroundStyle(Tone.text)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if isNewer(result), let url = UpdateCheck.releasesURL {
                    link("Get it", url: url)
                }
            }
            Spacer(minLength: 0)
            if form.checking {
                BusyMark()
                Text(verbatim: "Checking")
                    .font(Face.caption)
                    .foregroundStyle(Tone.muted)
            } else {
                BlockButton(form.updateResult == nil ? "Check" : "Again", height: 22) {
                    Task { await check() }
                }
                .fixedSize()
            }
        }
        .help("Asks the release list once, when you press it. Nothing is sent "
              + "but the request itself, and nothing is downloaded or installed.")
    }

    private func check() async {
        form.checking = true
        defer { form.checking = false }
        form.updateResult = await UpdateCheck.run(current: Self.rawVersion)
    }

    private func isNewer(_ result: UpdateCheck.Result) -> Bool {
        if case .available = result { return true }
        return false
    }

    private func row(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 10) {
            Text(verbatim: label.uppercased())
                .font(Face.label)
                .foregroundStyle(Tone.muted)
                .frame(width: 112, alignment: .leading)
                .accessibilityLabel(Text(verbatim: label))
            content()
        }
        .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
    }

    @ViewBuilder
    private func link(_ label: String, url: URL?) -> some View {
        if let url {
            BlockButton(label, .plain, height: 22) {
                NSApp.activate(ignoringOtherApps: true)
                NSWorkspace.shared.open(url)
            }
            .fixedSize()
        } else {
            Text(verbatim: label).font(Face.caption)
        }
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text)
            .font(Face.note)
            .foregroundStyle(Tone.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private static func info(_ key: String) -> String? {
        (Bundle.main.object(forInfoDictionaryKey: key) as? String)
            .flatMap { $0.isEmpty ? nil : $0 }
    }

    static var appName: String {
        info("CFBundleDisplayName") ?? info("CFBundleName") ?? "Qudelix"
    }

    static var rawVersion: String { info("CFBundleShortVersionString") ?? "0.0.0" }

    static var versionLine: String {
        let version = info("CFBundleShortVersionString") ?? "unreleased build"
        guard let rev = info("QBSourceRevision"), rev != "unknown" else { return version }
        return "\(version) (\(rev))"
    }

    static let repoDisplay = "GitHub"
    static let repoURL = URL(string: "https://github.com/FrankieMa77/qudelix")

    static let copyrightYear = "© 2026"
    static let siteDisplay = "wpmagic.pro"
    static let siteURL = URL(string: "https://wpmagic.pro")
}
