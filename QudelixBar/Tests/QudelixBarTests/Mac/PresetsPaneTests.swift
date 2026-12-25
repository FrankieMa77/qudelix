import AppKit
import CoreAudio
import SwiftUI
import XCTest
@testable import QudelixBar

@MainActor
private struct PaneProbe {
    let controller = QudelixController()
    let library = PresetLibrary()
    let apps = AppAssignments()
    let profiles = ProfileRules()
    let find: FindForm
    let ai = AIForm()
    let slots = SlotForm()
    let libraryForm = LibraryForm()
    let index = AutoEqIndex(fetcher: { _, _ in throw URLError(.notConnectedToInternet) })
    let optimizer = AutoEqService()
    let studio: AIPresetStudio
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("presets-pane-\(UUID().uuidString)")

    init() {
        studio = AIPresetStudio(
            research: AIResearchStore(directory: directory),
            keychain: AIKeychain(store: FakeKeychainStore()),
            transport: StubAITransport { Data() },
            defaults: InMemoryDefaults())
        find = FindForm(autoEq: index, optimizer: optimizer)
        library.previewSet(presets: [], headphoneName: "Alder AR-5")
    }

    func connect() {
        controller.connection = .connected(name: "Qudelix-5K USB DAC")
        controller.compatibility = .ok
        controller.presetNames = [0: "Harman", 2: "Alder AR-5"]
        controller.activePreset = 2
    }

    func host(_ view: some View) -> some View {
        view
            .environmentObject(controller)
            .environmentObject(StageState())
            .environmentObject(EqAutomation(controller: controller,
                                            url: directory.appendingPathComponent("automation.json")))
            .environmentObject(profiles)
            .environmentObject(library)
            .environmentObject(apps)
            .environmentObject(studio)
            .environmentObject(HeadphoneSuggestions(library: library, catalogue: index,
                                                    optimizer: optimizer))
            .environmentObject(ABTuner())
            .environmentObject(ToneTester())
            .environmentObject(BlindTuner())
            .environmentObject(find)
            .environmentObject(ai)
            .environmentObject(slots)
            .environmentObject(libraryForm)
    }

    func height(_ view: some View) -> CGFloat {
        let host = NSHostingView(rootView: AnyView(self.host(view).frame(width: Metric.content)))
        host.layoutSubtreeIfNeeded()
        return host.fittingSize.height
    }
}

final class PresetsPaneTests: XCTestCase {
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
    func testEverySlotControlIsRefusedWithTheDeviceAway() {
        let probe = PaneProbe()
        probe.controller.connection = .disconnected
        XCTAssertFalse(probe.controller.canWriteNow)
        XCTAssertFalse(probe.controller.canEditEqNow)

        let screen = ScreenReader(probe.host(PresetsView()))
        defer { screen.close() }
        let controls = screen.controls
        let loads = controls.filter { $0.name.hasPrefix("Load ") }
        let saves = controls.filter { $0.name.hasPrefix("Save the current EQ to ") }
        let menus = controls.filter { $0.name.hasPrefix("More actions for ") }
        XCTAssertEqual(loads.count, QudelixController.presetCount)
        XCTAssertEqual(saves.count, QudelixController.presetCount)
        XCTAssertEqual(menus.count, QudelixController.presetCount)
        for control in loads + saves + menus {
            XCTAssertFalse(control.enabled, control.name)
        }
        XCTAssertEqual(controls.first { $0.name == "Link this output" }?.enabled, false)
    }

    @MainActor
    func testAnUnnamedSlotSavesAtOnceAndANamedOneAsksFirst() {
        let probe = PaneProbe()
        probe.connect()
        let screen = ScreenReader(probe.host(PresetsView()))
        defer { screen.close() }

        probe.controller.clearSendTrace()
        XCTAssertTrue(screen.press("Save the current EQ to Harman"))
        XCTAssertEqual(probe.controller.sendTrace, [])

        XCTAssertTrue(screen.press("Save the current EQ to Preset 2"))
        XCTAssertTrue(probe.controller.sendTrace.contains("saveEqPreset"),
                      "\(probe.controller.sendTrace)")
    }

    @MainActor
    func testOpeningSlotsLibraryAndAppsLoadsNothingFromTheNetwork() {
        for part in [0, 1, 4] {
            let probe = PaneProbe()
            probe.connect()
            let screen = ScreenReader(probe.host(PresetsView(part: .constant(part))))
            screen.settle(0.2)
            XCTAssertEqual(probe.index.state, .idle, "part \(part)")
            XCTAssertEqual(probe.optimizer.state, .idle, "part \(part)")
            screen.close()
        }
    }

    func testWithNoAssignedAppsTheRowSaysNothingAboutThem() {
        var stage = StageSettings()
        stage.enabled = true
        let row = SignalPath.rows(SignalPath.Inputs(engineMode: .insert, stage: stage))
            .first { $0.id == "app" }
        XCTAssertFalse(row?.state.contains("per-app") ?? true)
    }
    @MainActor
    func testTheAppsSectionFitsWithTwoAppsAndWantsMoreWithEight() {
        let probe = PaneProbe()
        probe.connect()
        let ten = QxEqGroup.user.defaultFreqs.map {
            QxEqBandValue(filter: .peak, freq: $0, gain: 0, q: 1)
        }
        let presets = (0..<4).map {
            LibraryPreset(name: "Preset \($0)", group: .user, bands: ten, preGain: -3)
        }
        probe.apps.libraryPresets = { presets }

        func measure(_ count: Int) -> CGFloat {
            probe.apps.previewSet(assignments: [], enabled: true, running: (0..<count).map {
                RunningAudioProcess(bundleID: "com.running.\($0)", pid: pid_t(10 + $0),
                                    object: AudioObjectID(10 + $0), playing: true)
            })
            return probe.height(AppsSection())
        }

        let two = measure(2)
        let eight = measure(8)
        XCTAssertLessThanOrEqual(two, 460)
        XCTAssertGreaterThan(eight, two)
    }

    @MainActor
    func testTheAIPartIsHigherWithADraftThanWithout() {
        let probe = PaneProbe()
        probe.connect()
        probe.controller.activePreset = nil
        let folded = probe.height(AIPresetSection().fixedSize(horizontal: false, vertical: true))

        let bands = QxEqGroup.user.defaultFreqs.map {
            QxEqBandValue(filter: .peak, freq: $0, gain: 2, q: 1)
        }
        probe.studio.previewSetDossier(confidence: "medium", researchedAt: Date())
        probe.studio.previewSet(
            draft: AIDraft(name: "Alder AR-5 \u{00B7} Clarity", bands: bands, preGain: -2,
                           rationale: String(repeating: "reasoning ", count: 12)),
            grounded: true,
            context: AIPresetStudio.DraftContext(headphone: "Alder AR-5", kind: "Clarity", bands: 10),
            error: "The provider returned an error (500).")

        let open = probe.height(AIPresetSection().fixedSize(horizontal: false, vertical: true))
        XCTAssertGreaterThan(open, folded)
    }
}
