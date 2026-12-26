import XCTest
@testable import QudelixBar

@MainActor
final class TimedFiveK {
    struct Moment {
        var at: Int
        var curve: SimCurve
        var what: String
    }

    private struct Sent {
        var at: Int
        var key: String?
        var cmd: QxCmd
        var data: [UInt8]
    }

    let rig: DeviceRig
    let group = QxEqGroup.b20
    var controller: QudelixController { rig.controller }

    var configSilent = false
    var loadReportSilent = false
    var configBeforeLoad = false
    var losesReadbacks = false
    var pushesCurveAfterLoad = true

    private(set) var now = 0
    private(set) var live: SimCurve
    private(set) var slots: [Int: SimCurve]
    private(set) var current: Int
    private(set) var flash: SimCurve
    private(set) var saves: [Moment] = []
    private(set) var path: [Moment] = []
    private(set) var writes = 0
    private(set) var eqOn = true
    var saveStallMs = 130

    private var tx: [Sent] = []
    private var freeAt = 0
    private var rx: [(at: Int, packet: [UInt8])] = []

    static let packetMs = 27
    static let loadMs = 45

    init(live: SimCurve, slots: [Int: SimCurve], current: Int = 255, rig: DeviceRig? = nil) {
        self.rig = rig ?? DeviceRig()
        self.live = live
        self.slots = slots
        self.current = current
        flash = live
        path = [Moment(at: 0, curve: live, what: "start")]
        self.rig.controller.debugWire = { [weak self] cmd, data in self?.queue(cmd, data) }
        self.rig.controller.debugDrop = { [weak self] in self?.tx.removeAll { $0.key != nil } }
    }

    static func curve(_ rows: [(Int, Double)], preGain: Double, q: Double = 1.414) -> SimCurve {
        SimCurve(bands: rows.map { QxEqBandValue(filter: .peak, freq: $0.0, gain: $0.1, q: q) },
                 preGain: preGain)
    }

    func connect() async {
        await rig.attachUSB()
        try? await Task.sleep(for: .milliseconds(290))
        for _ in 0..<20 where tx.isEmpty { try? await Task.sleep(for: .milliseconds(20)) }
        advance(1000)
    }

    func replug() async {
        await rig.detachUSB()
        tx.removeAll()
        rx.removeAll()
        await connect()
    }

    func powerCycle(slot: Int = 255) {
        tx.removeAll()
        rx.removeAll()
        live = flash
        current = slot
    }

    func pressed(_ index: Int) {
        guard let slot = slots[index] else { return }
        live = slot
        current = index
        path.append(Moment(at: now, curve: live, what: "slot \(index + 1)"))
        answer(readback(), after: 6)
    }

    func loadedElsewhere(_ index: Int) {
        guard let slot = slots[index] else { return }
        live = slot
        current = index
        path.append(Moment(at: now, curve: live, what: "slot \(index + 1) from outside"))
        answer([Wire.presetChanged(group: 2, slot: index)] + readback(), after: 6)
    }

    var waitingEqWrites: Int { tx.filter { $0.key != nil }.count }

    func forgetPath() { path = [Moment(at: now, curve: live, what: "start")] }

    func advance(_ ms: Int) {
        let end = now + ms
        while true {
            let nextTx = tx.first.map { max($0.at, freeAt) } ?? Int.max
            let nextRx = rx.first?.at ?? Int.max
            let next = min(nextTx, nextRx)
            guard next <= end else { break }
            now = max(now, next)
            if nextRx <= nextTx {
                rig.controller.debugIngest(rx.removeFirst().packet)
            } else {
                let sent = tx.removeFirst()
                freeAt = now + Self.packetMs
                carryOut(sent.cmd, sent.data)
            }
        }
        now = end
    }

    private func queue(_ cmd: QxCmd, _ data: [UInt8]) {
        var key: String?
        if cmd == .setEqBandParam { key = "b\(data[2])" }
        if cmd == .setEqPreGain { key = "p\(data[1])" }
        if let key {
            let barrier = tx.lastIndex { $0.key == nil } ?? -1
            if let at = tx.indices.first(where: { $0 > barrier && tx[$0].key == key }) {
                tx[at].data = data
                return
            }
        }
        tx.append(Sent(at: now, key: key, cmd: cmd, data: data))
    }

    private func answer(_ packets: [[UInt8]], after ms: Int = 8) {
        for (index, packet) in packets.enumerated() {
            let at = max(now + ms + index * 9, rx.last?.at ?? 0)
            rx.append((at, packet))
        }
    }

    private func readback() -> [[UInt8]] {
        losesReadbacks ? [] : Wire.presetPackets(group: group, bands: live.bands, preGain: live.preGain)
    }

    private func config() -> [UInt8] {
        Wire.packet(.rspDevConfig, [0xC0] + [UInt8](repeating: 0, count: 32)
            + Wire.eqConfigBlock(group: 2, slot: current, nameMask: 0))
    }

    private func edited(_ what: String) {
        writes += 1
        if eqOn { path.append(Moment(at: now, curve: live, what: what)) }
        guard current != 255 else { return }
        current = 255
        answer([Wire.presetChanged(group: 2, slot: 255)])
    }

    private static func signed(_ data: [UInt8], _ at: Int) -> Int {
        Int(Int16(bitPattern: UInt16(data[at]) << 8 | UInt16(data[at + 1])))
    }

    private func carryOut(_ cmd: QxCmd, _ data: [UInt8]) {
        switch cmd {
        case .setEqEnable:
            eqOn = data[1] != 0
            if eqOn { path.append(Moment(at: now, curve: live, what: "eq on")) }
        case .setEqBandParam:
            let index = Int(data[2])
            guard live.bands.indices.contains(index) else { return }
            live.bands[index] = QxEqBandValue(
                filter: QxFilter(rawValue: data[3]) ?? .peak, freq: Self.signed(data, 4),
                gain: Double(Self.signed(data, 6)) / QxScale.gain,
                q: Double(Self.signed(data, 8)) / QxScale.q)
            edited("band \(index + 1)")
        case .setEqPreGain:
            guard data[1] == 1 else { return }
            live.preGain = Double(Self.signed(data, 3)) / QxScale.gain
            edited("pre-gain")
        case .loadEqPreset:
            guard data.count == 2, data[0] == group.rawValue, data[1] >= 22 else { return }
            let index = Int(data[1]) - 22
            if configBeforeLoad { answer([config()], after: 1) }
            now += Self.loadMs
            freeAt = max(freeAt, now)
            if let slot = slots[index] {
                live = slot
                current = index
                path.append(Moment(at: now, curve: live, what: "slot \(index + 1)"))
                if !loadReportSilent { answer([Wire.presetChanged(group: 2, slot: index)], after: 1) }
                if pushesCurveAfterLoad { answer(readback(), after: 6) }
            }
        case .saveEqPreset:
            guard data.count == 2, data[0] == group.rawValue, data[1] >= 22 else { return }
            current = Int(data[1]) - 22
            slots[current] = live
            answer([Wire.presetChanged(group: 2, slot: current)], after: 40)
        case .reqInitData:
            answer([Wire.initData()], after: 4)
        case .reqEqPreset:
            if data == [1] {
                answer(Wire.presetPackets(group: .user, bands: DeviceRig.curve(), preGain: 0))
            } else {
                answer(readback())
            }
        case .reqDevConfig:
            if data != [0xC0] {
                answer([Wire.packet(.rspDevConfig, [QxConfigMask.sys] + Wire.sysBlock(eqMode: 1))], after: 4)
                return
            }
            guard !configSilent, !configBeforeLoad else { return }
            answer([config()], after: 5)
        case .saveAll:
            flash = live
            saves.append(Moment(at: now, curve: live, what: "saveAll"))
            freeAt = now + saveStallMs
        default:
            break
        }
    }
}

@MainActor
enum Session {
    static let freqs = QxEqGroup.b20.defaultFreqs

    static let slot3 = TimedFiveK.curve(Array(zip(freqs, [5, 0, 4, 0, 3.5, 0, 2, 0, 1.5, 0,
                                                          0, 0, 0, 0, 0, 0, 0, 0, 0, 0])), preGain: 0)
    static let slot2 = TimedFiveK.curve(Array(zip(freqs, [-2, -1, 0, 0, 1, 1, 0, 0, -1, -1,
                                                          0, 0, 1, 2, 2, 1, 0, 0, -1, -2])), preGain: -3)
    static let own = TimedFiveK.curve(Array(zip(freqs, [1, 1, 0, 0, 0, 0, 0, 0, 0, 0,
                                                        0, 0, 0, 0, 0, 0, 1, 1, 0, 0])), preGain: -1.5)
    static let resolution = TimedFiveK.curve([
        (30, -1.5), (65, -0.5), (110, 0.5), (160, 1), (240, 0.6), (340, -0.7), (560, 0.6), (850, -0.4),
        (1300, 0.6), (2000, -0.8), (2900, -2), (4200, 0.8), (5200, -2.2), (6100, -2.2), (7000, -0.6),
        (7900, 0.5), (9200, 1.5), (11000, 0.6), (13200, -2.5), (15000, 1)], preGain: -2.5, q: 1.2)
    static let neutral = TimedFiveK.curve([
        (25, 3), (45, 1.2), (80, 1), (140, 0.5), (250, 0.7), (400, 0.8), (650, 1), (950, 1.2), (1400, 1.2),
        (2000, 0.8), (3000, 0.3), (3800, -1.8), (4800, -1), (6500, -2.8), (7800, -1.8), (9500, -1.5),
        (11200, -1.8), (13000, -1.5), (15500, -1), (17500, -1.8)], preGain: -3.3, q: 1.2)

    static func file(_ curve: SimCurve) -> ParametricEQFile {
        var out = ParametricEQFile()
        out.preamp = curve.preGain
        out.bands = curve.bands
        return out
    }

    static let fitted: SimCurve = {
        let rows: [(QxFilter, Int, Double, Double)] = [
            (.lowShelf, 105, -6.6, 0.7), (.peak, 45, -0.4, 1.44), (.peak, 249, -0.5, 2), (.peak, 256, -2.9, 0.69),
            (.peak, 414, 0.2, 1.39), (.peak, 598, 0.9, 1.68), (.peak, 918, 0.4, 4.97), (.peak, 968, -1.6, 1.75),
            (.peak, 976, 3.9, 1.07), (.peak, 1133, -1, 1.69), (.peak, 1572, -0.3, 4.52), (.peak, 2704, 0.7, 4.54),
            (.peak, 3284, -3, 2.16), (.peak, 8169, 0.6, 6), (.peak, 9277, -0.4, 6), (.peak, 11152, 5.8, 2.78),
            (.peak, 11311, -3, 4.79), (.peak, 13903, -0.9, 3.47), (.peak, 16000, 2.6, 4.5), (.highShelf, 10000, 2.1, 0.7)]
        return SimCurve(bands: rows.map { QxEqBandValue(filter: $0.0, freq: $0.1, gain: $0.2, q: $0.3) }, preGain: -4.7)
    }()

    static func reference() -> ReferenceCurve {
        ReferenceCurve(file: file(fitted), source: "optimizer", headphone: "Test Phone")
    }

    static func autofit(fit: Bool, trim: Bool, source: ReferenceSource = .auto, hasReference: Bool = true,
                        strength: Double = 0.33, mode: TrimMode = .clarity) -> PersistedAutofit {
        var out = PersistedAutofit()
        out.autoFit = fit
        out.autoTrimOn = trim
        out.autoTrimMode = mode
        out.autoTrimStrength = strength
        out.referenceSource = source
        var baseline = BalanceBaseline()
        baseline.bassDb = -6.1
        baseline.tiltDbPerOctave = -2.4
        baseline.presenceDb = 1.1
        baseline.readings = 32567
        out.balanceBaseline = baseline
        if hasReference { out.referenceByGroup = ["2": reference()] }
        return out
    }

    static let balance: [(Int, Double, Double, Double)] = [
        (0, -2.6, -2.4, 0.1), (15, -1.3, -1.8, 1.2), (31, -0.5, -1.4, 1.8), (45, 0, -1.4, 2.2), (61, 0.2, -1.2, 2.5),
        (76, 0.3, -1.1, 2.7), (90, 0.4, -1, 2.9), (106, 1, -0.9, 3.1), (121, 1.3, -0.8, 3.2), (136, 1, -0.8, 3.3),
        (166, 1.2, -0.8, 3.4), (195, 1.5, -1, 3.7), (210, 0.2, -2.4, 1.1), (240, 0.7, -1.5, 1), (300, 1.9, -1.1, 3.7)]

    static func music(at second: Int) -> BalanceFeatures {
        let row = balance.last { $0.0 <= second } ?? balance[0]
        return BalanceFeatures(bassDb: row.1, tiltDbPerOctave: row.2, presenceDb: row.3)
    }
}

@MainActor
enum Loud {
    static let freqs = EQCurve.logSweep(count: 60, from: 30, to: 16000)

    static func levels(_ curve: SimCurve) -> [Double] {
        EQCurve.response(bands: curve.bands, preGain: curve.preGain, at: freqs)
    }

    static func jump(_ path: [TimedFiveK.Moment]) -> (db: Double, hz: Double, ms: Int) {
        guard let first = path.first, let last = path.last else { return (0, 0, 0) }
        let a = levels(first.curve), b = levels(last.curve)
        var worst = 0.0, hz = 0.0, over = 0
        for (index, moment) in path.enumerated() {
            let l = levels(moment.curve)
            var here = 0.0
            for k in freqs.indices {
                let extra = l[k] - max(a[k], b[k])
                here = max(here, extra)
                if extra > worst { worst = extra; hz = freqs[k] }
            }
            if here > 1, index + 1 < path.count { over += path[index + 1].at - moment.at }
        }
        return (worst, hz, over)
    }

    static func peak(_ curve: SimCurve) -> Double { levels(curve).max() ?? 0 }
}

extension Double {
    func rounded(_ places: Int) -> Double {
        let p = pow(10.0, Double(places))
        return (self * p).rounded() / p + 0
    }
}
