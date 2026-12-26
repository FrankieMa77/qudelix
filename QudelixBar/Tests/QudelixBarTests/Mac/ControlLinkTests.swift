import XCTest
@testable import QudelixBar

@MainActor
final class ControlLinkTests: XCTestCase {
    override func tearDown() async throws { DeviceRig.cleanUp() }

    private func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }

    func testSoundWithoutControlIsReportedAfterTheGraceTime() async {
        let c = DeviceRig().controller
        c.controlGrace = 0.1
        c.setPlaysOverBluetooth(true)
        XCTAssertFalse(c.controlAsleep)
        await wait(600)
        XCTAssertTrue(c.controlAsleep)
        c.setPlaysOverBluetooth(false)
        XCTAssertFalse(c.controlAsleep)
    }

    func testAQuickLinkIsNeverReported() async {
        let c = DeviceRig().controller
        c.controlGrace = 0.4
        c.debugInstallHandlers()
        c.setPlaysOverBluetooth(true)
        c.debugFireBluetoothConnected()
        await wait(900)
        XCTAssertEqual(c.link, .bluetooth)
        XCTAssertFalse(c.controlAsleep)
    }

    func testALinkThatArrivesLateClearsTheReportAndALostOneBringsItBack() async {
        let c = DeviceRig().controller
        c.controlGrace = 0.1
        c.debugInstallHandlers()
        c.setPlaysOverBluetooth(true)
        await wait(600)
        XCTAssertTrue(c.controlAsleep)
        c.debugFireBluetoothConnected()
        await wait(200)
        XCTAssertFalse(c.controlAsleep)
        c.debugFireBluetoothDisconnected()
        await wait(700)
        XCTAssertTrue(c.controlAsleep)
    }

    func testOnlyA5KOverBluetoothCounts() async {
        let watcher = Outputs()
        let c = DeviceRig().controller
        c.controlGrace = 0.05
        c.followOutputs(watcher.$devices)
        watcher.devices = [AudioOutput(id: 3, uid: "usb", name: "Qudelix-5K USB DAC", sampleRate: 96000, isBluetooth: false),
                           AudioOutput(id: 4, uid: "other", name: "Px8", sampleRate: 44100, isBluetooth: true)]
        await wait(400)
        XCTAssertFalse(c.controlAsleep)
        watcher.devices.append(AudioOutput(id: 5, uid: "bt", name: "Qudelix-5K", sampleRate: 44100, isBluetooth: true))
        await wait(500)
        XCTAssertTrue(c.controlAsleep)
    }

    private final class Outputs: ObservableObject { @Published var devices: [AudioOutput] = [] }
}
