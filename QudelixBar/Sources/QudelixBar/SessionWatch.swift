import Foundation

struct SessionCurves {
    static let gainTolerance = 0.11
    static let preGainTolerance = 0.11
    static let qTolerance = 0.02

    private var curves: [[QxEqBandValue]] = []
    private var preGains: [Double] = []

    mutating func note(_ bands: [QxEqBandValue]) {
        if !curves.contains(bands) { curves.append(bands) }
    }

    mutating func note(preGain: Double) {
        if !preGains.contains(preGain) { preGains.append(preGain) }
    }

    static func same(_ a: QxEqBandValue, _ b: QxEqBandValue) -> Bool {
        a.filter == b.filter && a.freq == b.freq
            && abs(a.gain - b.gain) <= gainTolerance && abs(a.q - b.q) <= qTolerance
    }

    static func same(_ a: [QxEqBandValue], _ b: [QxEqBandValue]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { same($0, $1) }
    }

    static func same(preGain a: Double, _ b: Double) -> Bool {
        abs(a - b) <= preGainTolerance
    }

    func explains(_ bands: [QxEqBandValue], preGain: Double) -> Bool {
        preGains.contains { Self.same(preGain: $0, preGain) }
            && bands.indices.allSatisfy { i in
                curves.contains { $0.indices.contains(i) && Self.same($0[i], bands[i]) }
            }
    }
}

@MainActor
final class SessionWatch {
    private static var current: SessionWatch?

    private weak var host: (any TuneHost)?
    private let readback: (([QxEqBandValue], Double) -> Void)?
    private let event: ((EqBaseEvent) -> Void)?

    private init(_ host: any TuneHost) {
        self.host = host
        readback = host.onReadback
        event = host.onBaseEvent
    }

    static func attach(_ host: any TuneHost,
                       readBack: @escaping () -> Void,
                       slotChanged: @escaping () -> Void) -> SessionWatch {
        current?.detach()
        let watch = SessionWatch(host)
        let readback = watch.readback
        let event = watch.event
        host.onReadback = { bands, preGain in
            readback?(bands, preGain)
            readBack()
        }
        host.onBaseEvent = { change in
            if change == .deviceSlot { slotChanged() }
            event?(change)
        }
        current = watch
        return watch
    }

    func detach() {
        guard Self.current === self else { return }
        Self.current = nil
        host?.onReadback = readback
        host?.onBaseEvent = event
    }
}
