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
    private func popover(_ metrics: PopoverMetrics) -> some View {
        PopoverView()
            .environmentObject(QudelixController())
            .environmentObject(StageState())
            .environmentObject(ProfileRules())
            .environmentObject(metrics)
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
        assertTargets(ShellBar().environmentObject(controller(connected: true)), atLeast: 1)
    }

    @MainActor
    func testTheFooterIsTheSameHeightConnectedOrNot() {
        let bar = settledHeight(ShellBar().environmentObject(controller(connected: true)))
        XCTAssertEqual(bar, settledHeight(ShellBar().environmentObject(controller(connected: false))), accuracy: 0.5)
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
