import XCTest
@testable import QudelixBar

@MainActor
final class FlatSlotTests: XCTestCase {
    private var sent: [(QxCmd, [UInt8])] = []

    override func tearDown() async throws { DeviceRig.cleanUp() }

    private func rig(name: String? = "Jazz") async -> DeviceRig {
        let rig = DeviceRig()
        await rig.connect(group: .b20, bands: DeviceRig.curve(.b20, gain: 2), preGain: -2, slot: 255)
        rig.controller.presetNames = name.map { [0: $0] } ?? [:]
        sent = []
        rig.controller.debugWire = { [weak self] cmd, data in self?.sent.append((cmd, data)) }
        return rig
    }

    private func load(_ rig: DeviceRig, gain: Double, preGain: Double = 0, automatic: Bool = false) {
        rig.controller.loadPreset(0, automatic: automatic)
        rig.ingest([Wire.presetChanged(group: 2, slot: 0)])
        let packets = Wire.presetPackets(group: .b20, bands: DeviceRig.curve(.b20, gain: gain), preGain: preGain)
        rig.ingest(packets)
        rig.ingest(packets)
    }

    func testANamedFlatSlotSaysSo() async {
        let rig = await rig()
        load(rig, gain: 0)
        XCTAssertEqual(rig.controller.activePreset, 0)
        XCTAssertEqual(rig.controller.lastImportSummary, QudelixController.flatText(0))
        let message = BarMessage.choose(ShellFacts(controller: rig.controller))
        XCTAssertEqual(message?.text, "Slot 1 loaded, but its curve is flat.")
        XCTAssertFalse(message?.detail.isEmpty ?? true)
        load(rig, gain: 3)
        XCTAssertNil(rig.controller.lastImportSummary, "the next load clears it")
    }

    func testSlotsThatAreNotSuspiciousStayQuiet() async {
        for (name, gain, preGain, automatic) in [("Jazz", 3.0, 0.0, false), ("Jazz", 0, -4, false),
                                                 ("Flat", 0, 0, false), (nil, 0, 0, false),
                                                 ("Jazz", 0, 0, true)] as [(String?, Double, Double, Bool)] {
            let rig = await rig(name: name)
            load(rig, gain: gain, preGain: preGain, automatic: automatic)
            XCTAssertNil(rig.controller.lastImportSummary, "\(name ?? "unnamed") \(gain) \(preGain) \(automatic)")
        }
    }

    func testAPassFilterIsNotFlat() {
        var bands = DeviceRig.curve(.b20)
        XCTAssertTrue(QudelixController.isFlat(bands, preGain: 0))
        bands[0].filter = .bypass
        XCTAssertTrue(QudelixController.isFlat(bands, preGain: 0))
        bands[1].filter = .hpf
        XCTAssertFalse(QudelixController.isFlat(bands, preGain: 0))
    }

    func testTheOldCurveArrivingFirstDoesNotLeaveAWarning() async {
        let rig = await rig()
        rig.controller.loadPreset(0)
        rig.ingest([Wire.presetChanged(group: 2, slot: 0)])
        rig.ingest(Wire.presetPackets(group: .b20, bands: DeviceRig.curve(.b20), preGain: 0))
        rig.ingest(Wire.presetPackets(group: .b20, bands: DeviceRig.curve(.b20, gain: 3), preGain: -3))
        XCTAssertNil(rig.controller.lastImportSummary)
    }

    func testLoadingASlotWithAnUnusedSecondPreGainWritesNothing() async {
        let rig = await rig()
        rig.controller.loadPreset(0)
        rig.ingest([Wire.presetChanged(group: 2, slot: 0)])
        sent = []
        var packets = Wire.presetPackets(group: .b20, bands: DeviceRig.curve(.b20, gain: 3), preGain: -3.9)
        packets[0][3 + 6 + 6] = 0
        packets[0][3 + 6 + 7] = 0
        rig.ingest(packets)
        XCTAssertEqual(rig.controller.preGain, -3.9, accuracy: 0.01)
        XCTAssertFalse(sent.contains { $0.0 == .setEqPreGain }, "\(sent)")
        XCTAssertEqual(rig.controller.activePreset, 0)
        rig.controller.setPreGain(-5)
        XCTAssertEqual(sent.filter { $0.0 == .setEqPreGain }.map { $0.1[1] }, [1, 2])
    }
}
