import AppKit
import SwiftUI
import XCTest
@testable import QudelixBar

final class PopoverShellTests: XCTestCase {
    private static let frameHeight = Metric.height - Metric.pane

    @MainActor
    private func hostInWindow<V: View>(_ view: V) -> (NSWindow, NSHostingController<AnyView>) {
        let controller = NSHostingController(rootView: AnyView(view))
        let window = NSWindow(contentViewController: controller)
        window.isReleasedWhenClosed = false
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFrontRegardless()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        return (window, controller)
    }

    @MainActor
    private func settledHeight<V: View>(_ view: V) -> CGFloat {
        let (window, controller) = hostInWindow(view)
        let height = controller.view.frame.height
        window.close()
        return height
    }

    @MainActor
    private func models(_ view: some View, controller: QudelixController) -> some View {
        view
            .environmentObject(controller)
            .environmentObject(StageState())
            .environmentObject(ProfileRules())
            .environmentObject(PresetLibrary())
            .environmentObject(AIPresetStudio())
            .environmentObject(EqAutomation(controller: controller, url: Self.scratch()))
            .environmentObject(ABTuner())
            .environmentObject(ToneTester())
            .environmentObject(BlindTuner())
            .environmentObject(A2dpGuard())
            .environmentObject(HeadphoneSuggestions(library: PresetLibrary()))
            .environmentObject(ShellForm())
            .environmentObject(DeviceForm())
    }

    private static func scratch() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("shell-\(UUID().uuidString).json")
    }

    @MainActor
    private func popover(_ metrics: PopoverMetrics) -> some View {
        models(PopoverView().environmentObject(metrics), controller: QudelixController())
    }

    @MainActor
    private func scrollViews(on visibleHeight: CGFloat) -> Int {
        let metrics = PopoverMetrics()
        metrics.fit(visibleHeight: visibleHeight)
        let (window, host) = hostInWindow(popover(metrics))
        defer { window.close() }
        var found = 0
        func walk(_ view: NSView) {
            if view is NSScrollView { found += 1 }
            view.subviews.forEach(walk)
        }
        walk(host.view)
        return found
    }

    func testThePaneLeavesRoomForTheArrowAndTheFrameOnALargeAndASmallScreen() {
        let metrics = PopoverMetrics()
        metrics.fit(visibleHeight: 1410)
        XCTAssertEqual(metrics.paneHeight, Metric.pane)
        metrics.fit(visibleHeight: 700)
        XCTAssertEqual(metrics.paneHeight, 700 - PopoverMetrics.arrow - Self.frameHeight)
        XCTAssertLessThanOrEqual(PopoverMetrics.arrow + Self.frameHeight + metrics.paneHeight, 700)
    }

    func testThePaneNeverDropsBelowAUsableMinimum() {
        let metrics = PopoverMetrics()
        metrics.fit(visibleHeight: 300)
        XCTAssertEqual(metrics.paneHeight, 240)
        metrics.fit(visibleHeight: 0)
        XCTAssertEqual(metrics.paneHeight, 240)
    }

    @MainActor
    func testWithoutALimitTheWindowHasExactlyItsHeight() {
        XCTAssertEqual(settledHeight(popover(PopoverMetrics())), Metric.height, accuracy: 0.5)
    }

    @MainActor
    func testThePaneKeepsItsFullHeightOnALargeScreen() {
        XCTAssertEqual(scrollViews(on: 1410), 0)
    }

    @MainActor
    func testThePaneScrollsOnASmallScreen() {
        XCTAssertGreaterThan(scrollViews(on: 700), 0)
    }

    @MainActor
    func testTheWindowIsTheFrameAndThePane() {
        let metrics = PopoverMetrics()
        metrics.fit(visibleHeight: 700)
        XCTAssertEqual(settledHeight(popover(metrics)), Self.frameHeight + metrics.paneHeight, accuracy: 0.5)
    }

    @MainActor
    func testAnotherScreenFitsTheWindowAgain() {
        let metrics = PopoverMetrics()
        metrics.fit(visibleHeight: 700)
        let (window, host) = hostInWindow(popover(metrics))
        defer { window.close() }
        metrics.fit(visibleHeight: 1410)
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        XCTAssertEqual(host.view.fittingSize.height, Metric.height, accuracy: 0.5)
    }

    @MainActor
    private func controller(connected: Bool) -> QudelixController {
        let controller = QudelixController()
        controller.connection = connected ? .connected(name: "Qudelix-5K USB DAC") : .disconnected
        return controller
    }

    @MainActor
    private func assertTargets(_ view: some View, atLeast count: Int, file: StaticString = #filePath, line: UInt = #line) {
        let reader = ScreenReader(view)
        defer { reader.close() }
        let controls = reader.controls
        XCTAssertGreaterThanOrEqual(controls.count, count, file: file, line: line)
        for control in controls {
            XCTAssertGreaterThanOrEqual(control.frame.width, 20, control.name, file: file, line: line)
            XCTAssertGreaterThanOrEqual(control.frame.height, 20, control.name, file: file, line: line)
        }
    }

    @MainActor
    func testTheVolumeMuteButtonIsATwentyPointTarget() {
        assertTargets(VolumeControl().environmentObject(controller(connected: true)).frame(width: Metric.width), atLeast: 2)
    }

    @MainActor
    func testEveryFooterButtonIsATwentyPointTarget() {
        assertTargets(models(ShellBar(), controller: controller(connected: true)), atLeast: 1)
    }

    @MainActor
    func testEveryButtonOfAMessageIsATwentyPointTarget() {
        let device = controller(connected: true)
        device.lastImportSummary = "Loaded slot 3. The pre-gain stayed at -6.1 dB."
        assertTargets(models(ShellBar(), controller: device), atLeast: 3)
    }

    @MainActor
    func testTheFooterIsTheSameHeightConnectedOrNot() {
        let bar = settledHeight(models(ShellBar(), controller: controller(connected: true)))
        XCTAssertEqual(bar, settledHeight(models(ShellBar(), controller: controller(connected: false))), accuracy: 0.5)
        XCTAssertLessThan(bar, 40)
        let volume = settledHeight(VolumeControl().environmentObject(controller(connected: true)).frame(width: Metric.width))
        XCTAssertEqual(volume,
                       settledHeight(VolumeControl().environmentObject(controller(connected: false)).frame(width: Metric.width)),
                       accuracy: 0.5)
    }

    func testTheStatusLineNamesTheLinkOnlyOnce() {
        let line = DeviceHeader.statusLine(connected: true, firmware: "3.1.8", codec: nil,
                                           sampleRate: "96 kHz", inputSource: "USB",
                                           battery: 81, charging: true)
        XCTAssertEqual(line, "FW 3.1.8 \u{00B7} charging \u{00B7} 96 kHz \u{00B7} USB")
        XCTAssertEqual(line.components(separatedBy: "USB").count - 1, 1)
    }

    func testABatteryWarningComesBeforeTheCodecDetailsThatWouldPushItOut() {
        let low = DeviceHeader.statusLine(connected: true, firmware: "3.1.8", codec: "aptX Adaptive",
                                          sampleRate: "48 kHz", inputSource: "A2DP 1",
                                          battery: 15, charging: false)
        XCTAssertEqual(low, "FW 3.1.8 \u{00B7} battery low \u{00B7} aptX Adaptive \u{00B7} 48 kHz \u{00B7} A2DP 1")
        let veryLow = DeviceHeader.statusLine(connected: true, firmware: nil, codec: "aptX",
                                              sampleRate: "48 kHz", inputSource: "A2DP 1",
                                              battery: 7, charging: false)
        XCTAssertTrue(veryLow.hasPrefix("battery very low"), veryLow)
        let healthy = DeviceHeader.statusLine(connected: true, firmware: nil, codec: nil,
                                              sampleRate: nil, inputSource: nil,
                                              battery: 80, charging: false)
        XCTAssertEqual(healthy, "idle")
    }

    func testAnIdleInputDropsTheRateAndSaysIdle() {
        let line = DeviceHeader.statusLine(connected: true, firmware: "3.1.8", codec: "None",
                                           sampleRate: "96 kHz", inputSource: "None",
                                           battery: nil, charging: false)
        XCTAssertEqual(line, "FW 3.1.8 \u{00B7} idle")
    }

    func testNotConnectedSaysSoWhateverElseIsKnown() {
        XCTAssertEqual(DeviceHeader.statusLine(connected: false, firmware: "3.1.8", codec: "aptX",
                                               sampleRate: "48 kHz", inputSource: "USB",
                                               battery: 5, charging: false),
                       "Not connected")
    }
}

@MainActor
final class StripContentTests: XCTestCase {
    private func facts(_ change: (inout ShellFacts) -> Void = { _ in }) -> ShellFacts {
        var facts = ShellFacts()
        facts.linked = true
        change(&facts)
        return facts
    }

    private func make(_ change: (inout ShellFacts) -> Void) -> StripContent {
        StripContent.make(facts(change))
    }

    private func slot(_ facts: inout ShellFacts) {
        facts.activeSlot = 2
        facts.sourceSlot = 2
        facts.activeLabel = "Alder AR-5"
    }

    func testNotConnectedComesBeforeEverythingElse() {
        let strip = make {
            $0.linked = false
            $0.following = true
            $0.sessionActive = true
        }
        XCTAssertEqual(strip, StripContent(headline: "No device", line: "Presets, Stage and Level still work"))
    }

    func testUnsupportedFirmware() {
        XCTAssertEqual(make { $0.supported = false },
                       StripContent(headline: "Not supported", line: "No settings have been changed"))
    }

    func testARunningTestNamesItsMethodAndStep() {
        let strip = make {
            $0.sessionActive = true
            $0.following = true
            $0.test = ShellFacts.Test(name: "Compare", done: 4, total: 20, finished: false)
        }
        XCTAssertEqual(strip, StripContent(headline: "Compare · 5 of 20", line: "Your EQ is locked during the test"))
    }

    func testAnOpenResult() {
        let strip = make {
            $0.sessionActive = true
            $0.test = ShellFacts.Test(name: "Compare", done: 20, total: 20, finished: true)
        }
        XCTAssertEqual(strip, StripContent(headline: "Compare · result", line: "Your EQ unlocks when you close this"))
    }

    func testALockWithoutAKnownTestStillSaysTheEqIsLocked() {
        XCTAssertEqual(make { $0.sessionActive = true }.line, "Your EQ is locked during the test")
    }

    func testFollowingSaysWhatMovesTheGains() {
        let line = make {
            slot(&$0)
            $0.following = true
            $0.referenceActive = true
            $0.autoFit = true
            $0.source = .catalog
        }
        XCTAssertEqual(line, StripContent(headline: "Alder AR-5", line: "Following the reference line",
                                          actions: [.keep], opensMenu: true))
        let listening = make {
            $0.following = true
            $0.autoFit = true
            $0.source = .listening
        }
        XCTAssertEqual(listening.line, "Following your listening")
        XCTAssertEqual(listening.headline, "Your curve")
        XCTAssertEqual(make {
            $0.following = true
            $0.source = .listening
        }.line, "Auto-trim is moving the gains")
    }

    func testPaused() {
        XCTAssertEqual(make {
            slot(&$0)
            $0.paused = true
        }, StripContent(headline: "Alder AR-5", line: "Auto-fit is paused", actions: [.resume], opensMenu: true))
    }

    func testAnAppliedCurveThatIsNotTheSlot() {
        XCTAssertEqual(make {
            slot(&$0)
            $0.matchesSource = true
            $0.appliedName = "Alder AR-5 · Harman"
        }, StripContent(headline: "Alder AR-5 · Harman", line: "Not saved to slot 3", actions: [.update, .save],
                        opensMenu: true))
        XCTAssertEqual(make {
            $0.matchesSource = true
            $0.appliedName = "Harman"
        }, StripContent(headline: "Harman", line: "Not saved to a slot", actions: [.save], opensMenu: true))
    }

    func testTheActiveSlotAlsoWhenItsOwnCurveIsUnchanged() {
        let expected = StripContent(headline: "Alder AR-5", line: "Slot 3 selected", actions: [.update, .save],
                                    opensMenu: true)
        XCTAssertEqual(make { slot(&$0) }, expected)
        XCTAssertEqual(make {
            slot(&$0)
            $0.matchesSource = true
            $0.appliedName = "Alder AR-5"
        }, expected)
    }

    func testOtherwiseYourCurve() {
        XCTAssertEqual(make { _ in },
                       StripContent(headline: "Your curve", line: "Not saved to a slot", actions: [.save],
                                    opensMenu: true))
    }
}

@MainActor
final class BarMessageTests: XCTestCase {
    private let entry = AutoEqEntry(title: "Alder AR-5", source: "oratory1990", path: "a/b/Alder%20AR-5")
    private let other = AutoEqEntry(title: "Alder AR-5", source: "crinacle", path: "c/d/Alder%20AR-5")

    private func offer(_ alternatives: [AutoEqEntry]) -> ShellFacts {
        var facts = ShellFacts()
        facts.suggestion = HeadphoneSuggestions.Suggestion(name: "Alder AR-5", entry: entry, alternatives: alternatives)
        return facts
    }

    func testTheMicrophoneComesFirstThenTheLastActionThenTheCorrection() {
        var facts = offer([entry])
        facts.summary = "Restored your last EQ"
        facts.hijack = ShellFacts.Hijack(name: "Desk Headset", reason: .asking, isTheDevice: false,
                                         deviceInputSource: nil)
        let first = BarMessage.choose(facts)
        XCTAssertEqual(first?.kind, .microphone)
        XCTAssertEqual(first?.text, "Microphone taken by Desk Headset")
        XCTAssertEqual(first?.action, .useBuiltInMic)
        XCTAssertFalse(first?.detail.isEmpty ?? true)
        facts.hijack = nil
        XCTAssertEqual(BarMessage.choose(facts)?.kind, .summary)
        facts.summary = nil
        XCTAssertEqual(BarMessage.choose(facts)?.kind, .correction)
        facts.suggestion = nil
        XCTAssertNil(BarMessage.choose(facts))
    }

    func testTheDeviceTakingItsOwnMicrophone() {
        var facts = ShellFacts()
        facts.hijack = ShellFacts.Hijack(name: "Qudelix-5K", reason: .asking, isTheDevice: true,
                                         deviceInputSource: "HFP 1")
        XCTAssertEqual(BarMessage.choose(facts)?.text, "The 5K switched to call mode")
    }

    func testAShortSentenceNeedsNoDetails() {
        var facts = ShellFacts()
        facts.summary = "Band gains zeroed"
        XCTAssertEqual(BarMessage.choose(facts)?.text, "Band gains zeroed")
        XCTAssertEqual(BarMessage.choose(facts)?.detail, "")
    }

    func testALongerActionTextShowsItsFirstSentenceAndKeepsTheWholeInTheDetails() {
        var facts = ShellFacts()
        facts.summary = "Loaded slot 3. The pre-gain stayed at -6.1 dB."
        let message = BarMessage.choose(facts)
        XCTAssertEqual(message?.text, "Loaded slot 3.")
        XCTAssertEqual(message?.detail, facts.summary)
        XCTAssertNil(message?.action)
    }

    func testOneMeasurement() {
        var facts = offer([entry])
        facts.bandCount = 10
        let message = BarMessage.choose(facts)
        XCTAssertEqual(message?.text, HeadphoneSuggestions.headline("Alder AR-5"))
        XCTAssertEqual(message?.action, .apply)
        XCTAssertEqual(message?.alternatives, [])
        XCTAssertEqual(message?.detail, HeadphoneSuggestions.bannerDetail(source: "oratory1990", bandCount: 10))
    }

    func testMoreMeasurementsAndAnUnsavedCurve() {
        var facts = offer([entry, other])
        facts.unsavedCurve = true
        let message = BarMessage.choose(facts)
        XCTAssertEqual(message?.alternatives.count, 2)
        XCTAssertTrue(message?.detail.contains("Also measured by crinacle.") ?? false)
        XCTAssertTrue(message?.detail.contains("applying this will replace it") ?? false)
    }

    func testABusySuggestionHasNothingToApply() {
        var facts = offer([entry, other])
        facts.suggestionBusy = true
        let message = BarMessage.choose(facts)
        XCTAssertEqual(message?.text, "Fitting Alder AR-5\u{2026}")
        XCTAssertNil(message?.action)
        XCTAssertEqual(message?.alternatives, [])
        XCTAssertTrue(message?.busy ?? false)
    }

    func testAFailedSuggestionSaysWhyAndCanBeTriedAgain() {
        var facts = offer([entry])
        facts.suggestionError = "The catalogue did not answer. Try again later."
        let message = BarMessage.choose(facts)
        XCTAssertEqual(message?.text, "The catalogue did not answer.")
        XCTAssertEqual(message?.action, .apply)
        XCTAssertTrue(message?.detail.contains("Try again later.") ?? false)
    }
}

@MainActor
final class HeaderFactsTests: XCTestCase {
    private func make(link: QudelixController.Link = .usb, input: String? = "USB", codec: String? = nil,
                      percent: Int? = 81, charging: Bool = false, plugged: Bool = false,
                      onCall: Bool = false, usbRate: Double? = nil, stream: String = "") -> HeaderFacts {
        HeaderFacts.make(linked: true, link: link, usbRate: usbRate, inputSource: input, codec: codec,
                         sampleRate: "96 kHz", percent: percent, charging: charging,
                         chargerConnected: plugged, onCall: onCall, stream: stream)
    }

    func testTheUsbOutputTakesTheRate() {
        let facts = make(usbRate: 96000, stream: "Lossless")
        XCTAssertEqual(facts.usbRate, "96 kHz")
        XCTAssertEqual(facts.words, [])
        XCTAssertEqual(facts.stream, "Lossless")
    }

    func testWithoutItTheWordsOfTheStatusLine() {
        XCTAssertEqual(make().line(short: false), "USB · 96 kHz")
        let bluetooth = make(link: .bluetooth, input: "A2DP 1", codec: "AAC")
        XCTAssertEqual(bluetooth.line(short: false), "Bluetooth · AAC · 96 kHz")
        XCTAssertEqual(bluetooth.line(short: true), "BT · AAC · 96 kHz")
        XCTAssertEqual(make(link: .bluetooth, input: "HFP 1", codec: "None").line(short: false), "Bluetooth · 96 kHz")
        XCTAssertEqual(make(link: .bluetooth, input: "None").line(short: false), "Bluetooth · Idle")
        XCTAssertEqual(make(link: .usb, input: nil).line(short: false), "USB · Idle")
    }

    func testAway() {
        let facts = HeaderFacts.make(linked: false, percent: 50, stream: "Lossy")
        XCTAssertEqual(facts, HeaderFacts(note: "Not connected"))
    }

    func testUnsupportedKeepsFirmwareAndBattery() {
        let facts = HeaderFacts.make(linked: true, supported: false, firmware: "2.4.1", percent: 50, stream: "Lossy")
        XCTAssertEqual(facts.note, "Firmware 2.4.1")
        XCTAssertEqual(facts.battery?.percent, 50)
        XCTAssertEqual(facts.stream, "")
    }

    func testACallReplacesTheStreamWord() {
        let facts = make(onCall: true, stream: "Lossy")
        XCTAssertTrue(facts.onCall)
        XCTAssertEqual(facts.stream, "")
    }

    func testBatteryWords() {
        func text(_ percent: Int, charging: Bool = false, plugged: Bool = false) -> String? {
            make(percent: percent, charging: charging, plugged: plugged).battery?.text(bare: false)
        }
        XCTAssertEqual(text(81, charging: true, plugged: true), "81% charging")
        XCTAssertEqual(text(80, plugged: true), "80% plugged in")
        XCTAssertEqual(text(BatteryAlerts.veryLowThreshold), "\(BatteryAlerts.veryLowThreshold)% very low")
        XCTAssertEqual(text(BatteryAlerts.lowThreshold), "\(BatteryAlerts.lowThreshold)% low")
        XCTAssertEqual(text(62), "62%")
        XCTAssertEqual(make(percent: 8).battery?.warns, true)
        XCTAssertEqual(make(percent: 8).battery?.text(bare: true), "8%")
        XCTAssertNil(make(percent: nil).battery)
    }
}
