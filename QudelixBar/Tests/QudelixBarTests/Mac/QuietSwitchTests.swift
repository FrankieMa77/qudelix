import XCTest
@testable import QudelixBar

@MainActor
final class QuietSwitchTests: XCTestCase {
    private var sent: [(QxCmd, [UInt8])] = []

    override func tearDown() async throws { DeviceRig.cleanUp() }

    private func rig(_ group: QxEqGroup = .b20) async -> DeviceRig {
        let rig = DeviceRig()
        await rig.connect(group: group, bands: DeviceRig.curve(group), preGain: 0, slot: 255)
        rig.controller.settleQuiet = 0.15
        sent = []
        rig.controller.debugWire = { [weak self] cmd, data in self?.sent.append((cmd, data)) }
        return rig
    }

    private func settledRig() async throws -> DeviceRig {
        let rig = await rig()
        try await Task.sleep(for: .milliseconds(1050))
        sent = []
        return rig
    }

    private func payloads(_ cmd: QxCmd) -> [[UInt8]] { sent.filter { $0.0 == cmd }.map(\.1) }

    private func wait(_ seconds: Double = 5, until done: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !done(), Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(done())
    }

    private func sysConfig(_ eqMode: Int) -> [UInt8] {
        Wire.notification([0x0F, QxNotifyMask.config, QxConfigMask.sys] + Wire.sysBlock(eqMode: eqMode))
    }

    private func eqConfig(_ group: QxEqGroup, slot: Int, names: Int) -> [UInt8] {
        Wire.notification([0x11, QxNotifyMask.config, QxConfigMask.eq]
                          + Wire.eqConfigBlock(group: group.rawValue, slot: slot, nameMask: names))
    }

    func testNothingIsSentWhileTheDeviceSwitches() async throws {
        let rig = try await settledRig()
        let c = rig.controller
        c.setEqMode(twentyBand: false)
        sent = []
        rig.ingest([sysConfig(0)])
        XCTAssertEqual(c.eqGroup, .user)
        XCTAssertTrue(c.eqSettling)
        XCTAssertFalse(c.canEditEqNow)
        XCTAssertFalse(c.apply(ParametricEQFile()))
        try await Task.sleep(for: .milliseconds(60))
        rig.ingest([eqConfig(.user, slot: 3, names: 0b1001)])
        rig.ingest(Wire.presetPackets(group: .user, bands: DeviceRig.curve(gain: 2), preGain: -2))
        XCTAssertTrue(sent.isEmpty, "\(sent)")
        XCTAssertEqual(c.bands[4].gain, 2, accuracy: 0.01)

        try await wait { !c.eqSettling }
        XCTAssertTrue(c.canEditEqNow)
        XCTAssertEqual(payloads(.reqEqPresetName), [[0, 0], [0, 3]])
        XCTAssertEqual(c.activePreset, 3)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(payloads(.reqEqPreset).isEmpty, "the device pushed its curve")
        XCTAssertTrue(payloads(.reqDevConfig).isEmpty, "the device pushed its config")
    }

    func testWhatTheDeviceDidNotPushIsAskedForOneAtATimeAfterTheSwitch() async throws {
        let rig = try await settledRig()
        let c = rig.controller
        c.setEqMode(twentyBand: false)
        rig.ingest([sysConfig(0)])
        sent = []
        try await wait { !c.eqSettling }
        XCTAssertEqual(sent.map(\.0), [.reqEqPreset])
        try await wait { self.sent.count > 1 }
        XCTAssertEqual(payloads(.reqDevConfig), [[0xC0]])
    }

    func testALibraryPresetAppliesAfterASwitchBothWays() async throws {
        let rig = await rig()
        let c = rig.controller
        var file = ParametricEQFile()
        file.bands = [.init(filter: .peak, freq: 1000, gain: 4, q: 1)]
        for (twenty, group) in [(false, QxEqGroup.user), (true, .b20)] {
            try await Task.sleep(for: .milliseconds(1050))
            c.setEqMode(twentyBand: twenty)
            rig.ingest([sysConfig(twenty ? 1 : 0), eqConfig(group, slot: 255, names: 0)])
            rig.ingest(Wire.presetPackets(group: group, bands: DeviceRig.curve(group), preGain: 0))
            try await wait { !c.eqSettling }
            sent = []
            XCTAssertTrue(c.apply(file, named: "Library"))
            XCTAssertTrue(payloads(.setEqBandParam).contains { $0[0] == group.rawValue && $0[2] == 0 })
        }
    }

    func testASilentDeviceIsNoticedAndNothingMoreIsWritten() async throws {
        let rig = await rig()
        let c = rig.controller
        c.silenceWait = 0.1
        c.silentRetryWait = 0.1
        var band = c.bands[0]
        band.gain = 3
        c.updateBand(0, band)
        try await wait { c.deviceSilent }
        XCTAssertFalse(c.canWriteNow)
        XCTAssertFalse(c.canEditEqNow)
        XCTAssertEqual(BarMessage.choose(ShellFacts(controller: c))?.kind, .silent)
        sent = []
        XCTAssertFalse(c.apply(ParametricEQFile()))
        XCTAssertEqual(c.lastImportSummary, QudelixController.silentText)
        try await wait { self.sent.count > 1 }
        XCTAssertTrue(sent.allSatisfy { $0.0 == .reqDevStatus }, "\(sent)")

        sent = []
        rig.ingest([Wire.statusNotification(percent: 70)])
        XCTAssertFalse(c.deviceSilent)
        XCTAssertTrue(c.canWriteNow)
        XCTAssertFalse(payloads(.reqInitData).isEmpty, "the state is read again")
        XCTAssertFalse(payloads(.reqEqPreset).isEmpty)
    }

    func testADeviceThatAnswersIsNotCalledSilent() async throws {
        let rig = await rig()
        let c = rig.controller
        c.silenceWait = 0.1
        c.debugWire = { [weak rig] cmd, _ in
            guard cmd == .reqDevStatus else { return }
            Task { @MainActor in rig?.ingest([Wire.statusNotification(percent: 70)]) }
        }
        for gain in [1.0, 2, 3] {
            var band = c.bands[0]
            band.gain = gain
            c.updateBand(0, band)
            try await Task.sleep(for: .milliseconds(250))
            XCTAssertFalse(c.deviceSilent)
        }
    }

    func testReplugClearsTheSilence() async throws {
        let rig = await rig()
        let c = rig.controller
        c.silenceWait = 0.05
        c.requestCurve()
        c.setMute(true)
        try await wait { c.deviceSilent }
        await rig.detachUSB()
        XCTAssertFalse(c.deviceSilent)
        await rig.connect(group: .user)
        XCTAssertTrue(c.canEditEqNow)
    }

    func testAnUnansweredSwitchSaysSo() async throws {
        let rig = await rig()
        let c = rig.controller
        c.eqModeRetryDelays = [0.02, 0.02, 0.02]
        c.setEqMode(twentyBand: false)
        try await wait { !c.eqSettling }
        XCTAssertEqual(c.eqGroup, .b20)
        XCTAssertEqual(c.lastImportSummary, QudelixController.switchUnansweredText)
    }
}
