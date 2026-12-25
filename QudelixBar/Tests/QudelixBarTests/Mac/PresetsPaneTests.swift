import AppKit
import CoreAudio
import SwiftUI
import XCTest
@testable import QudelixBar

enum PaneProbe {
    static func foldedDefaults(suite: String) -> UserDefaults {
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.set(false, forKey: PresetSectionStorage.slotsOpen)
        defaults.set(false, forKey: PresetSectionStorage.libraryOpen)
        return defaults
    }

    static func openDefaults(suite: String) -> UserDefaults {
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.set(true, forKey: PresetSectionStorage.slotsOpen)
        defaults.set(true, forKey: PresetSectionStorage.libraryOpen)
        return defaults
    }
}

final class PresetsPaneTests: XCTestCase {
    static let presetsCeiling: CGFloat = 675

    func testTheOfflinePresetsNoteSaysWhatStillWorks() {
        XCTAssertTrue(PresetsView.offlineNote.contains("organise presets"))
        XCTAssertTrue(PresetsView.offlineNote.contains("needs the device"))
    }

    func testTheSlotOverwriteWarningNamesTheSlotAndSaysNothingIsKept() {
        let message = PresetsView.overwriteMessage(slot: 2, name: "Alder AR-5")
        XCTAssertTrue(message.hasPrefix("Slot 3, "), message)
        XCTAssertTrue(message.contains("Alder AR-5"))
        XCTAssertTrue(message.contains("the device keeps no copy"))
    }

    func testTheSlotAndLibraryVocabularyIsSeparate() {
        XCTAssertEqual(PresetsView.saveHereLabel, "Save here")
        XCTAssertEqual(PresetLibraryView.saveButtonLabel, "Save to library\u{2026}")
        XCTAssertEqual(PresetLibraryView.applyLinkLabel, "Apply")
    }

    func testDeletingALibraryPresetIsWordedAsUnrecoverable() {
        XCTAssertEqual(PresetLibraryView.deleteTitle("Late night"),
                       "Delete \u{201C}Late night\u{201D}?")
        XCTAssertTrue(PresetLibraryView.deleteMessage.contains("only on this Mac"))
        XCTAssertTrue(PresetLibraryView.deleteMessage.contains("can\u{2019}t be recovered"))
    }

    @MainActor
    func testThePresetsPaneRendersWithTheDeviceAwayAndEveryWriteRefused() {
        let controller = QudelixController()
        controller.connection = .disconnected
        XCTAssertFalse(controller.canWriteNow)
        XCTAssertFalse(controller.canEditEqNow)

        let library = PresetLibrary()
        library.previewSet(presets: [], headphoneName: "Alder AR-5")
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("offline-presets-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let studio = AIPresetStudio(
            research: AIResearchStore(directory: directory),
            defaults: UserDefaults(suiteName: "qudelixbar.tests.offline") ?? .standard)

        let root = PresetsView()
            .environmentObject(controller)
            .environmentObject(StageState())
            .environmentObject(ProfileRules())
            .environmentObject(library)
            .environmentObject(AppAssignments())
            .environmentObject(studio)
            .environmentObject(HeadphoneSuggestions(library: library))
            .environmentObject(ABTuner())
            .environmentObject(ToneTester())
            .environmentObject(BlindTuner())
            .environmentObject(FindForm())
            .defaultAppStorage(PaneProbe.openDefaults(
                suite: "qudelixbar.tests.offline.open"))
            .frame(width: 372)
        let host = NSHostingView(rootView: AnyView(root))
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.height, 0)
    }

    func testWithNoAssignedAppsTheRowSaysNothingAboutThem() {
        var stage = StageSettings()
        stage.enabled = true
        let row = SignalPath.rows(SignalPath.Inputs(engineMode: .insert, stage: stage))
            .first { $0.id == "app" }
        XCTAssertFalse(row?.state.contains("per-app") ?? true)
    }
    @MainActor
    func testThePresetsPaneFitsFoldedAndGrowsWhenTheAppsSectionOpens() {
        let controller = QudelixController()
        controller.connection = .connected(name: "Qudelix-5K USB DAC")
        controller.compatibility = .ok
        controller.presetNames = [0: "Harman", 2: "Alder AR-5"]

        let ten = QxEqGroup.user.defaultFreqs.map {
            QxEqBandValue(filter: .peak, freq: $0, gain: 0, q: 1)
        }
        let presets = (0..<4).map {
            LibraryPreset(name: "Preset \($0)", group: .user, bands: ten, preGain: -3)
        }
        let library = PresetLibrary()
        library.previewSet(presets: presets, headphoneName: "Alder AR-5")

        let apps = AppAssignments()
        apps.libraryPresets = { presets }
        apps.previewSet(
            assignments: (0..<AppAssignments.maxAssignments).map {
                AppAssignment(bundleID: "com.app.\($0)", displayName: "App \($0)",
                              presetID: presets[$0 % presets.count].id)
            },
            enabled: true,
            running: (0..<8).map {
                RunningAudioProcess(bundleID: "com.running.\($0)", pid: pid_t(10 + $0),
                                    object: AudioObjectID(10 + $0), playing: true)
            })

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("apps-pane-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let studio = AIPresetStudio(
            research: AIResearchStore(directory: directory),
            defaults: UserDefaults(suiteName: "qudelixbar.tests.apps") ?? .standard)

        func measure(appsOpen: Bool) -> CGFloat {
            apps.previewExpanded = appsOpen
            let root = PresetsView(part: .constant(4))
                .environmentObject(controller)
                .environmentObject(StageState())
                .environmentObject(ProfileRules())
                .environmentObject(library)
                .environmentObject(apps)
                .environmentObject(studio)
                .environmentObject(HeadphoneSuggestions(library: library))
                .environmentObject(ABTuner())
                .environmentObject(ToneTester())
                .environmentObject(BlindTuner())
                .environmentObject(FindForm())
                .defaultAppStorage(PaneProbe.foldedDefaults(
                    suite: "qudelixbar.tests.apps.folded"))
                .frame(width: 372)
            let host = NSHostingView(rootView: AnyView(root))
            host.layoutSubtreeIfNeeded()
            return host.fittingSize.height
        }

        let folded = measure(appsOpen: false)
        let open = measure(appsOpen: true)
        print(String(format: "presets: folded %.1f pt, apps open %.1f pt, pane %.0f pt",
                     folded, open, Self.presetsCeiling))
        XCTAssertLessThanOrEqual(
            folded, Self.presetsCeiling,
            "the Presets pane overflows with every section folded: \(folded) pt")
        XCTAssertGreaterThan(
            open, folded,
            "the Apps section is still clipped to a fixed body instead of laying "
                + "out at its natural height inside the pane's own scroller")
    }

    @MainActor
    func testThePresetsPaneFitsFoldedAndGrowsWhenTheStudioOpens() {
        var heights: [CGFloat] = []
        for open in [false, true] {
            let controller = QudelixController()
            controller.connection = .connected(name: "Qudelix-5K USB DAC")
            controller.compatibility = .ok
            controller.activePreset = nil
            controller.presetNames = [0: "Harman", 2: "Alder AR-5"]

            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("ai-pane-test-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: directory) }
            let studio = AIPresetStudio(
                research: AIResearchStore(directory: directory),
                keychain: AIKeychain(store: FakeKeychainStore()),
                transport: StubAITransport { Data() },
                defaults: InMemoryDefaults())
            if open {
                let bands = QxEqGroup.user.defaultFreqs.map {
                    QxEqBandValue(filter: .peak, freq: $0, gain: 2, q: 1)
                }
                studio.previewSetDossier(confidence: "medium", researchedAt: Date())
                studio.previewSet(
                    draft: AIDraft(name: "Alder AR-5 · Clarity", bands: bands,
                                   preGain: -2,
                                   rationale: String(repeating: "reasoning ", count: 12)),
                    grounded: true,
                    context: AIPresetStudio.DraftContext(headphone: "Alder AR-5",
                                                         kind: "Clarity", bands: 10),
                    error: "The provider returned an error (500).")
            }

            let library = PresetLibrary()
            library.previewSet(presets: [], headphoneName: "Alder AR-5")

            let root = PresetsView(part: .constant(3))
                .environmentObject(controller)
                .environmentObject(StageState())
                .environmentObject(ProfileRules())
                .environmentObject(library)
                .environmentObject(AppAssignments())
                .environmentObject(studio)
                .environmentObject(HeadphoneSuggestions(library: library))
                .environmentObject(ABTuner())
                .environmentObject(ToneTester())
                .environmentObject(BlindTuner())
                .environmentObject(FindForm())
                .defaultAppStorage(PaneProbe.foldedDefaults(
                    suite: "qudelixbar.tests.pane.folded"))
                .frame(width: 372)

            let host = NSHostingView(rootView: AnyView(root))
            host.layoutSubtreeIfNeeded()
            let wanted = host.fittingSize.height
            print(String(format: "presets (studio %@, everything folded): %.1f pt "
                         + "vs %.0f pt pane", open ? "open" : "folded", wanted,
                         Self.presetsCeiling))
            if open {
                heights.append(wanted)
            } else {
                heights.append(wanted)
                XCTAssertLessThanOrEqual(
                    wanted, Self.presetsCeiling,
                    "the Presets pane overflows with every section folded: "
                        + "\(wanted) pt")
            }
        }
        XCTAssertGreaterThan(
            heights[1], heights[0],
            "the studio is still clipped to a fixed body instead of laying out at "
                + "its natural height inside the pane's own scroller")
    }
}
