import XCTest
@testable import QudelixBar

struct SimCurve: Equatable {
    var bands: [QxEqBandValue]
    var preGain: Double

    var quantized: SimCurve {
        SimCurve(bands: bands.map { band in
            var out = band
            out.gain = (band.gain * 10).rounded() / 10 + 0
            out.q = (band.q * QxScale.q).rounded() / QxScale.q
            return out
        }, preGain: (preGain * 10).rounded() / 10 + 0)
    }

    func matches(_ other: SimCurve) -> Bool { quantized == other.quantized }
}

@MainActor
final class SimFiveK {
    static let slotCount = 20

    let rig: DeviceRig
    let group = QxEqGroup.user
    var reportsOnlyTransition = false
    var holdReadbacks = false
    var answersConfig = true
    var marksSavedSlot = false

    private(set) var live: SimCurve
    private(set) var slots: [Int: SimCurve]
    private(set) var current = 255
    private(set) var flash: SimCurve
    private(set) var saves: [SimCurve] = []
    private(set) var path: [SimCurve] = []

    private var outbox: [[UInt8]] = []
    private var held: [[UInt8]] = []

    var controller: QudelixController { rig.controller }

    init(live: SimCurve, slots: [Int: SimCurve], current: Int = 255, seed: EqSnapshotStore? = nil) {
        rig = DeviceRig(seed: seed)
        self.live = live
        self.slots = slots
        self.current = current
        flash = live
        rig.controller.debugWire = { [weak self] cmd, data in self?.receive(cmd, data) }
    }

    static func curve(_ gains: [Double], preGain: Double = 0) -> SimCurve {
        var bands = DeviceRig.curve()
        for (index, gain) in gains.enumerated() where bands.indices.contains(index) {
            bands[index].gain = gain
        }
        return SimCurve(bands: bands, preGain: preGain)
    }

    func connect() async {
        await rig.connect(bands: live.bands, preGain: live.preGain, slot: current)
        outbox.removeAll()
    }

    func plugIn() async {
        await rig.attachUSB()
        rig.controller.debugIngest(Wire.initData())
        rig.controller.debugIngest(Wire.deviceConfig(eqMode: 0, group: group.rawValue, slot: current))
    }

    func answerFirstCurveRequest() {
        rig.ingest(Wire.presetPackets(group: group, bands: live.bands, preGain: live.preGain))
    }

    func deliver() {
        var rounds = 0
        while !outbox.isEmpty, rounds < 200 {
            let batch = outbox
            outbox.removeAll()
            rig.ingest(batch)
            rounds += 1
        }
    }

    func releaseHeld() {
        let batch = held
        held.removeAll()
        rig.ingest(batch)
    }

    func forgetPath() { path = [live] }

    func pressSlot(_ index: Int) {
        load(index)
        if slots[index] != nil { readback(live) }
        deliver()
    }

    private func readback(_ curve: SimCurve) {
        let packets = Wire.presetPackets(group: group, bands: curve.bands, preGain: curve.preGain)
        if holdReadbacks { held += packets } else { outbox += packets }
    }

    private func report(_ first: Int, _ value: Int) {
        outbox.append(Wire.notification([129, UInt8(first), 0, 0, 0, Wire.slotByte(value)]))
    }

    private func load(_ index: Int) {
        if let slot = slots[index] {
            live = slot
            current = index
            path.append(live)
            report(Int(group.rawValue), index)
        }
    }

    private func edited() {
        path.append(live)
        if reportsOnlyTransition, current == 255 { return }
        current = 255
        report(Int(group.rawValue), 255)
    }

    private static func signed(_ data: [UInt8], _ at: Int) -> Int {
        Int(Int16(bitPattern: UInt16(data[at]) << 8 | UInt16(data[at + 1])))
    }

    private func receive(_ cmd: QxCmd, _ data: [UInt8]) {
        switch cmd {
        case .setEqBandParam:
            let index = Int(data[2])
            guard live.bands.indices.contains(index) else { return }
            live.bands[index] = QxEqBandValue(
                filter: QxFilter(rawValue: data[3]) ?? .peak,
                freq: Self.signed(data, 4),
                gain: Double(Self.signed(data, 6)) / QxScale.gain,
                q: Double(Self.signed(data, 8)) / QxScale.q)
            edited()
        case .setEqPreGain:
            live.preGain = Double(Self.signed(data, 3)) / QxScale.gain
            edited()
        case .loadEqPreset:
            guard data.count == 2, data[0] == group.rawValue, data[1] >= 22 else { return }
            load(Int(data[1]) - 22)
        case .saveEqPreset:
            guard data.count == 2, data[0] == group.rawValue, data[1] >= 22 else { return }
            let index = Int(data[1]) - 22
            slots[index] = live
            if marksSavedSlot {
                current = index
                report(Int(group.rawValue), current)
            }
        case .reqEqPreset:
            readback(live)
        case .reqDevConfig:
            guard data == [0xC0], answersConfig else { return }
            outbox.append(Wire.deviceConfig(eqMode: 0, group: group.rawValue, slot: current))
        case .saveAll:
            flash = live
            saves.append(live)
        default:
            break
        }
    }
}
