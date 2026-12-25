import AppKit
import SwiftUI

final class AppIconCache {
    static let limit = 64
    static let shared = AppIconCache()

    private var icons: [String: NSImage?] = [:]
    private var observers: [NSObjectProtocol] = []
    private let lookup: (String) -> NSImage?

    init(watchingWorkspace: Bool = true,
         lookup: @escaping (String) -> NSImage? = AppIconCache.runningIcon) {
        self.lookup = lookup
        guard watchingWorkspace else { return }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil,
                                                queue: .main) { [weak self] _ in
                self?.forget()
            })
        }
    }

    deinit {
        let center = NSWorkspace.shared.notificationCenter
        for token in observers { center.removeObserver(token) }
    }

    static func runningIcon(_ bundleID: String) -> NSImage? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.icon
    }

    var count: Int { icons.count }

    func forget() { icons.removeAll() }

    func icon(for bundleID: String) -> NSImage? {
        if let cached = icons[bundleID] { return cached }
        let found = lookup(bundleID)
        if icons.count >= Self.limit { icons.removeAll() }
        icons[bundleID] = found
        return found
    }
}

struct AppsSection: View {
    @EnvironmentObject var apps: AppAssignments
    @EnvironmentObject var library: PresetLibrary
    @EnvironmentObject var stageState: StageState

    static let noCurveLabel = "No curve"
    static let offNotice = "Per-app EQ is off \u{2014} these assignments aren\u{2019}t "
        + "being applied."
    static let emptyNotice = "No apps are playing. Start playback and the app will "
        + "appear here."
    static let missingPresetNotice = "That preset was deleted \u{2014} this app has no "
        + "curve now."
    static var fullNotice: String {
        "\(AppAssignments.maxAssignments) apps is the limit \u{2014} forget one to add "
            + "another."
    }

    var body: some View {
        let rows = apps.rows()
        let presets = sortedPresets
        let blockedByLimit = apps.isFull && rows.contains { !$0.assigned }
        return VStack(alignment: .leading, spacing: 8) {
            header
            if let problem = unavailable {
                NoteBlock(problem)
                Spacer(minLength: 0)
            } else {
                if !apps.enabled {
                    NoteBlock(Self.offNotice)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if rows.isEmpty {
                            Text(Self.emptyNotice)
                                .font(Face.body)
                                .foregroundStyle(Tone.muted)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.vertical, 8)
                        } else {
                            ForEach(rows) { row($0, presets: presets) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.never)
                .frame(maxHeight: .infinity, alignment: .top)
                if blockedByLimit {
                    NoteBlock(Self.fullNotice)
                }
            }
            Text("Applied on this Mac before the 5K\u{2019}s own EQ, so an "
                + "app\u{2019}s curve stacks on top of whatever the device "
                + "is running.")
                .font(Face.note)
                .foregroundStyle(Tone.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 10)
    }

    private var header: some View {
        HStack(spacing: 8) {
            BlockToggle("Per-app EQ", isOn: Binding(get: { apps.enabled },
                                                    set: { apps.setEnabled($0) }))
                .fixedSize()
                .help("Give one app a curve of its own on the Mac. It is only "
                      + "audible with the engine inserted, so switching this on "
                      + "with an app assigned starts the engine.")
            Spacer(minLength: 0)
            if apps.activeCount > 0 {
                Text(verbatim: "\(apps.activeCount) assigned".uppercased())
                    .font(Face.label)
                    .foregroundStyle(Tone.muted)
                    .accessibilityLabel(Text(verbatim: "\(apps.activeCount) assigned"))
            }
        }
    }

    private var unavailable: String? {
        if #unavailable(macOS 14.2) {
            return "Per-app EQ needs macOS 14.2 or newer \u{2014} that is where "
                + "process taps arrived."
        }
        guard let failure = stageState.engineFailure else { return nil }
        return failure.message
    }

    private func row(_ entry: AppAssignments.AppRow,
                     presets: [LibraryPreset]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                icon(for: entry.bundleID)
                Text(verbatim: entry.displayName)
                    .font(Face.body)
                    .foregroundStyle(Tone.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if entry.playing {
                    Rectangle()
                        .fill(Tone.text)
                        .frame(width: 8, height: 8)
                        .accessibilityElement()
                        .accessibilityLabel(Text(verbatim: "playing now"))
                }
                Spacer(minLength: 4)
                BlockMenu(title: "Curve for " + entry.displayName,
                          value: entry.preset?.name ?? Self.noCurveLabel,
                          height: 24, fills: true, caps: false) {
                    Button(Self.noCurveLabel) { assign(nil, to: entry) }
                    if !presets.isEmpty {
                        Divider()
                        ForEach(presets) { preset in
                            Button {
                                assign(preset.id, to: entry)
                            } label: {
                                Text(verbatim: preset.name + " \u{00B7} " + preset.groupLabel)
                            }
                        }
                    }
                    if entry.assigned {
                        Divider()
                        Button("Forget this app", role: .destructive) {
                            apps.forget(entry.bundleID)
                        }
                    }
                }
                .frame(width: 210)
                .disabled(!entry.assigned && apps.isFull)
                .help("This curve runs on the Mac and has its own band count, so a "
                      + "preset saved for either of the device\u{2019}s EQ banks can be "
                      + "used here.")
            }
            .frame(height: 36)
            if entry.missingPreset {
                Text(Self.missingPresetNotice)
                    .font(Face.note)
                    .foregroundStyle(Tone.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 26)
                    .padding(.bottom, 6)
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Tone.rule).frame(height: 1) }
        .help(Text(verbatim: entry.bundleID))
    }

    private var sortedPresets: [LibraryPreset] {
        library.presets.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private func assign(_ presetID: UUID?, to entry: AppAssignments.AppRow) {
        apps.assign(presetID, to: entry.bundleID, named: entry.displayName)
    }

    @ViewBuilder
    private func icon(for bundleID: String) -> some View {
        if let image = AppIconCache.shared.icon(for: bundleID) {
            Image(nsImage: image)
                .resizable()
                .frame(width: 18, height: 18)
                .accessibilityHidden(true)
        } else {
            Image(systemName: "app.dashed")
                .resizable()
                .foregroundStyle(Tone.muted)
                .frame(width: 18, height: 18)
                .accessibilityHidden(true)
        }
    }
}
