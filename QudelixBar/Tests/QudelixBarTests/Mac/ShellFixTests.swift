import AppKit
import SwiftUI
import XCTest
@testable import QudelixBar

@MainActor
final class ShellFixTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fix-\(UUID().uuidString)")
    private let entry = AutoEqEntry(title: "Alder AR-5", source: "oratory1990", path: "a/b/Alder%20AR-5")

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        DeviceRig.cleanUp()
        try? FileManager.default.removeItem(at: folder)
    }

    private func studio() -> AIPresetStudio {
        ShotRig.studio(in: folder, defaults: ShotRig.scratchDefaults(in: folder))
    }

    private func draft(_ studio: AIPresetStudio) {
        studio.previewSet(draft: AIDraft(name: "Draft", bands: ShotRig.bands, preGain: -4, rationale: nil),
                             grounded: false)
    }

    private func wait(_ seconds: TimeInterval = 0.2) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    func testAnAiDraftIsDroppedWhileTheAiPartIsNotOnScreen() async {
        let rig = DeviceRig()
        await rig.connect()
        let library = PresetLibrary()
        library.previewSet(presets: [], headphoneName: "Abc")
        let studio = studio()
        let forms = PopoverForms()
        let controller = rig.controller
        let view = PopoverView(forms: forms)
            .environmentObject(controller)
            .environmentObject(StageState(settingsURL: folder.appendingPathComponent("stage.json")))
            .environmentObject(ProfileRules())
            .environmentObject(library)
            .environmentObject(AppAssignments())
            .environmentObject(HeadphoneSuggestions(library: library))
            .environmentObject(studio)
            .environmentObject(ABTuner())
            .environmentObject(ToneTester())
            .environmentObject(BlindTuner())
            .environmentObject(EqAutomation(controller: controller, url: folder.appendingPathComponent("automation.json")))
            .environmentObject(A2dpGuard())
            .environmentObject(PopoverMetrics())
        let screen = ScreenReader(view)
        defer { screen.close() }

        draft(studio)
        forms.ai.slotChoice = 2
        screen.settle(0.2)
        XCTAssertNotNil(studio.draft)

        library.previewSet(presets: [], headphoneName: "Abd")
        screen.settle(0.2)
        XCTAssertNil(studio.draft)
        XCTAssertNil(forms.ai.slotChoice)
    }

    func testAChangeOfTheBandModeDropsTheDraftAndTheRunningGeneration() async {
        let rig = DeviceRig()
        await rig.connect()
        let library = PresetLibrary()
        library.previewSet(presets: [], headphoneName: "Abc")
        let studio = studio()
        let form = AIForm()
        form.watch(studio, library: library, controller: rig.controller)

        draft(studio)
        library.previewSet(presets: [], headphoneName: "Abc ")
        XCTAssertNotNil(studio.draft)
        XCTAssertTrue(studio.generate(kind: .clarity, bandCount: 10, headphoneName: "Abc", note: ""))
        XCTAssertTrue(studio.busy)
        form.refreshResearch = true
        rig.controller.applyPreviewGroup(.b20)
        await wait(0.5)
        XCTAssertFalse(studio.busy)
        XCTAssertFalse(form.refreshResearch)

        draft(studio)
        rig.controller.applyPreviewGroup(.user)
        XCTAssertNil(studio.draft)
    }

    func testASlotRenameIsDroppedWithTheBandModeAndTheDevice() async {
        let rig = DeviceRig()
        await rig.connect()
        let form = SlotForm()
        form.watch(rig.controller)
        form.renaming = 1
        form.draft = "Night"
        rig.controller.applyPreviewGroup(.b20)
        XCTAssertNil(form.renaming)
        form.renaming = 1
        await rig.detachUSB()
        XCTAssertNil(form.renaming)
    }

    func testOnlyTheVisibleMessageIsClearedOnClose() {
        let controller = QudelixController()
        controller.lastImportSummary = "Band gains zeroed"
        AppDelegate.clearSeenMessage(controller, micGuard: true)
        XCTAssertEqual(controller.lastImportSummary, "Band gains zeroed")
        AppDelegate.clearSeenMessage(controller, micGuard: false)
        XCTAssertNil(controller.lastImportSummary)
    }

    func testAMessageSaysThatAnotherOneWaits() {
        var facts = ShellFacts()
        facts.summary = "Band gains zeroed"
        facts.suggestion = HeadphoneSuggestions.Suggestion(name: "Alder AR-5", entry: entry, alternatives: [entry])
        XCTAssertEqual(BarMessage.choose(facts)?.waiting, 1)
        facts.hijack = ShellFacts.Hijack(name: "Desk Headset", reason: .asking, isTheDevice: false, deviceInputSource: nil)
        XCTAssertEqual(BarMessage.choose(facts)?.waiting, 2)
        facts.hijack = nil
        facts.suggestion = nil
        XCTAssertEqual(BarMessage.choose(facts)?.waiting, 0)
    }

    func testAMessageThatIsShownWholeHasNoDetails() {
        var facts = ShellFacts()
        facts.summary = "Couldn't read notes.txt \u{2014} an EQ preset is a plain text file, not a large one"
        XCTAssertEqual(BarMessage.choose(facts)?.text, facts.summary)
        XCTAssertEqual(BarMessage.choose(facts)?.detail, "")
    }

    func testALongAppliedSummaryKeepsThePreGainInTheBar() {
        var facts = ShellFacts()
        facts.summary = "Alder AR-5 with a rather long name \u{00B7} oratory1990 \u{2192} fitted by the optimizer "
            + "for the current band layout \u{00B7} Applied 10 band(s), pre-gain \u{2212}6.1 dB"
        XCTAssertEqual(BarMessage.choose(facts)?.text, "Applied 10 band(s), pre-gain \u{2212}6.1 dB")
        XCTAssertEqual(BarMessage.choose(facts)?.detail, facts.summary)
    }

    private func bar(slot: Int?) -> (ScreenReader, HeadphoneSuggestions, ShellForm) {
        let controller = QudelixController()
        controller.connection = .connected(name: "Qudelix-5K")
        controller.compatibility = .ok
        controller.activePreset = slot
        let suggestions = HeadphoneSuggestions(library: PresetLibrary(), catalogue: ShotRig.silentIndex(),
                                               optimizer: AutoEqService(transport: SilentTransport()))
        suggestions.limits = { .qudelix(bandCount: 10) }
        suggestions.previewSet(HeadphoneSuggestions.Suggestion(name: "Alder AR-5", entry: entry, alternatives: [entry]))
        let form = ShellForm()
        let screen = ScreenReader(ShellBar()
            .environmentObject(controller)
            .environmentObject(StageState(settingsURL: folder.appendingPathComponent("stage.json")))
            .environmentObject(A2dpGuard())
            .environmentObject(suggestions)
            .environmentObject(form)
            .environmentObject(DeviceForm())
            .frame(width: Metric.width))
        return (screen, suggestions, form)
    }

    func testApplyShowsTheWarningBeforeAnUnsavedCurveIsReplaced() {
        let (screen, suggestions, form) = bar(slot: nil)
        defer { screen.close() }
        XCTAssertTrue(screen.press("Apply"))
        XCTAssertFalse(suggestions.busy)
        XCTAssertTrue(form.messageOpen)
        screen.settle(0.2)
        XCTAssertTrue(screen.press("Apply and replace my curve"))
        XCTAssertTrue(suggestions.busy)
    }

    func testApplyWritesAtOnceWhenTheCurveIsInASlot() {
        let (screen, suggestions, form) = bar(slot: 1)
        defer { screen.close() }
        XCTAssertTrue(screen.press("Apply"))
        XCTAssertTrue(suggestions.busy)
        XCTAssertFalse(form.messageOpen)
    }

    func testACallIsShownWithoutAReadyDevice() {
        XCTAssertTrue(HeaderFacts.make(linked: false, onCall: true).onCall)
        XCTAssertTrue(HeaderFacts.make(linked: true, supported: false, onCall: true).onCall)
    }

    func testVolumeAndMuteWaitForTheDevice() {
        let controller = QudelixController()
        controller.connection = .connected(name: "Qudelix-5K")
        controller.compatibility = .checking
        let screen = ScreenReader(VolumeControl().environmentObject(controller).frame(width: Metric.width))
        defer { screen.close() }
        XCTAssertEqual(screen.item("Mute")?.enabled, false)
        XCTAssertEqual(screen.item("Volume in decibels")?.enabled, false)
    }
}
