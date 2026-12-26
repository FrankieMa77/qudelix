import XCTest
@testable import QudelixBar

@MainActor
final class SameDeviceTests: XCTestCase {
    private static let pin = "BLEPinnedPeripheral"
    private let one = "11111111-1111-1111-1111-111111111111"
    private let two = "22222222-2222-2222-2222-222222222222"
    private var before: String?

    override func setUp() async throws { before = UserDefaults.standard.string(forKey: Self.pin) }

    override func tearDown() async throws {
        UserDefaults.standard.set(before, forKey: Self.pin)
        DeviceRig.cleanUp()
    }

    private func pinned(_ id: String) { UserDefaults.standard.set(id, forKey: Self.pin) }

    private func from(_ saved: String?, paired: String? = nil, remembered: String? = "ble:1", now: String?) -> Bool {
        EqSnapshot(groupRaw: 0, bands: [], preGain: 0, enabled: true, deviceIdentity: saved,
                   bluetoothIdentity: paired).isFrom(now, remembered: remembered) { $0 }
    }

    func testWhichSavedCurveBelongsToThisDevice() {
        XCTAssertTrue(from("usb:5K", now: "ble:1"))
        XCTAssertTrue(from("usb:5K", paired: "ble:1", now: "ble:1"))
        XCTAssertFalse(from("usb:5K", paired: "ble:1", now: "ble:2"))
        XCTAssertTrue(from("ble:1", now: "usb:5K"))
        XCTAssertFalse(from("ble:1", remembered: "ble:2", now: "usb:5K"))
        XCTAssertFalse(from("ble:1", remembered: nil, now: "usb:5K"))
        XCTAssertTrue(from("ble:1", now: "ble:1"))
        XCTAssertFalse(from("ble:1", now: "ble:2"))
        XCTAssertFalse(from("usb:5K", now: "usb:Other"))
        XCTAssertFalse(from(nil, now: "ble:1"))
        XCTAssertFalse(from("ble:1", now: nil))
    }

    func testTheCurveSurvivesTheChangeFromCableToBluetoothAndBack() async {
        pinned(one)
        let rig = DeviceRig()
        await rig.connect(bands: DeviceRig.curve(first: 5))
        rig.controller.flushEqSnapshot()
        await rig.detachUSB()

        await rig.connectBluetooth(bands: DeviceRig.curve(first: 4.4))
        XCTAssertEqual(rig.controller.bands.first?.gain, 5)
        rig.controller.flushEqSnapshot()
        XCTAssertEqual(rig.savedSnapshots[0]?.deviceIdentity, "ble:" + one)
        await rig.detachBluetooth()

        await rig.connect(bands: DeviceRig.curve(first: 4.7))
        XCTAssertEqual(rig.controller.bands.first?.gain, 5)
        rig.controller.flushEqSnapshot()
        XCTAssertEqual(rig.savedSnapshots[0]?.bluetoothIdentity, "ble:" + one)
    }

    func testAnother5KKeepsItsOwnCurve() async {
        pinned(one)
        let rig = DeviceRig()
        await rig.connectBluetooth(bands: DeviceRig.curve(first: 5))
        rig.controller.flushEqSnapshot()
        await rig.detachBluetooth()
        await rig.connect(bands: DeviceRig.curve(first: 5))
        rig.controller.flushEqSnapshot()
        await rig.detachUSB()

        pinned(two)
        await rig.connectBluetooth(bands: DeviceRig.curve(first: 2))
        XCTAssertEqual(rig.controller.bands.first?.gain, 2)
    }

    func testAFileFromAnOlderVersionStillLoads() throws {
        let old = #"{"groups":{"0":{"groupRaw":0,"bands":[],"preGain":-1,"enabled":true,"deviceIdentity":"usb:Qudelix-5K"}}}"#
        let store = try JSONDecoder().decode(EqSnapshotStore.self, from: Data(old.utf8))
        XCTAssertNil(store[0]?.bluetoothIdentity)
        XCTAssertEqual(store[0]?.deviceIdentity, "usb:Qudelix-5K")
    }

    func testTheSearchReportsRarely() {
        XCTAssertEqual((0...3000).filter(BLETransport.countWorthLogging), [25, 1000, 2000, 3000])
    }

    func testTheAdviceNamesAMinute() {
        XCTAssertTrue(DeviceAbsence.asleepMessage.contains("about a minute"))
    }
}
