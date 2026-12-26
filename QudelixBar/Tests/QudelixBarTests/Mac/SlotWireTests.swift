import XCTest
@testable import QudelixBar

@MainActor
final class SlotWireTests: XCTestCase {
    private var sent: [(QxCmd, [UInt8])] = []

    override func tearDown() async throws { DeviceRig.cleanUp() }

    private func rig(_ group: QxEqGroup) async -> DeviceRig {
        let rig = DeviceRig()
        await rig.connect(group: group, bands: DeviceRig.curve(group), preGain: 0, slot: 255)
        sent = []
        rig.controller.debugWire = { [weak self] cmd, data in self?.sent.append((cmd, data)) }
        return rig
    }

    private func payloads(_ cmd: QxCmd) -> [[UInt8]] { sent.filter { $0.0 == cmd }.map(\.1) }

    func testLoadAndSaveNameTheBankAndTheOwnSlot() async {
        for (group, bank) in [(QxEqGroup.user, UInt8(0)), (.b20, 2)] {
            let rig = await rig(group)
            for (slot, wire) in [(0, UInt8(22)), (2, 24), (5, 27), (19, 41)] {
                sent = []
                rig.controller.savePreset(slot)
                XCTAssertEqual(payloads(.saveEqPreset), [[bank, wire]])
                rig.controller.loadPreset(slot)
                XCTAssertEqual(payloads(.loadEqPreset), [[bank, wire]])
                rig.ingest([Wire.notification([129, bank, 0, 0, 0, wire])])
                XCTAssertEqual(rig.controller.activePreset, slot)
                XCTAssertFalse(rig.controller.loadPending)
            }
        }
    }

    func testTheReportOfTheRealDeviceIsSlotSix() async {
        let rig = await rig(.b20)
        rig.ingest([Wire.notification([0x81, 0x02, 0, 0, 0, 0x1B])])
        XCTAssertEqual(rig.controller.activePreset, 5)
    }

    func testAFactoryPresetIsNotShownAsASlot() async {
        let rig = await rig(.b20)
        for factory in 0..<22 {
            rig.ingest([Wire.notification([0x81, 0x02, 0, 0, 0, 0x1B])])
            rig.ingest([Wire.notification([0x81, 0x02, 0, 0, 0, UInt8(factory)])])
            XCTAssertNil(rig.controller.activePreset, "factory \(factory)")
        }
    }

    func testAFactoryPresetDoesNotAnswerALoad() async {
        let rig = await rig(.b20)
        rig.controller.loadPreset(2)
        rig.ingest([Wire.notification([0x81, 0x02, 0, 0, 0, 0x02])])
        XCTAssertTrue(rig.controller.loadPending)
        rig.ingest([Wire.notification([0x81, 0x02, 0, 0, 0, 0x18])])
        XCTAssertFalse(rig.controller.loadPending)
        XCTAssertEqual(rig.controller.activePreset, 2)
    }
}
