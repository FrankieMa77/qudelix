import Foundation

enum EQBands {
    static func order(_ bands: [QxEqBandValue]) -> [Int] {
        bands.indices.sorted { (bands[$0].freq, $0) < (bands[$1].freq, $1) }
    }

    static func shown(_ bands: [QxEqBandValue], selected: Int?, count: Int) -> Int? {
        let present = bands.indices.prefix(max(count, 0))
        if let selected, present.contains(selected) { return selected }
        func weight(_ i: Int) -> Double {
            bands[i].filter.hasGain ? abs(bands[i].gain) : 0
        }
        return present.max { weight($0) == weight($1) ? $0 > $1 : weight($0) < weight($1) }
    }

    static func gain(_ wanted: Double) -> Double {
        let limit = QxPacket.BandLimit.gain
        return (min(max(wanted, limit.lowerBound), limit.upperBound) * 10).rounded() / 10 + 0
    }

    static func q(_ wanted: Double) -> Double {
        let limit = QxPacket.BandLimit.q
        return (min(max(wanted, limit.lowerBound), limit.upperBound) * 100).rounded() / 100
    }

    static func shortHz(_ freq: Int) -> String {
        guard freq >= 1000 else { return String(freq) }
        let text = Num.plain(Double(freq) / 1000, 1)
        return (text.hasSuffix(".0") ? String(text.dropLast(2)) : text) + "K"
    }

    static func spokenHz(_ freq: Int) -> String {
        let parts = Num.hz(Double(freq))
        return parts.number + " " + parts.unit
    }
}

struct CurveStamp: Equatable {
    let slot: Int?
    let group: QxEqGroup
    let bands: [QxEqBandValue]
    let ready: Bool
    let settling: Bool
}

extension QudelixController {
    var curveStamp: CurveStamp {
        CurveStamp(slot: activePreset, group: eqGroup, bands: bands, ready: isReady, settling: eqSettling)
    }

    func typedCommit(_ index: Int, _ change: @escaping (inout QxEqBandValue, Double) -> Void) -> (Double) -> Void {
        let stamp = curveStamp
        return { [weak self] value in
            guard let self, self.curveStamp == stamp else { return }
            self.editBand(index) { change(&$0, value) }
        }
    }

    func editBand(_ index: Int, _ change: (inout QxEqBandValue) -> Void) {
        guard bands.indices.contains(index) else { return }
        var band = bands[index]
        change(&band)
        guard band != bands[index] else { return }
        updateBand(index, band)
    }
}
