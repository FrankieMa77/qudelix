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

struct CurveStamp {
    let slot: Int?
    let group: QxEqGroup
    let bandCount: Int
    let bands: [QxEqBandValue]
    let source: String?
    let requested: [QxEqBandValue]?
    let requestedPreGain: Double?
}

private extension QxEqBandValue {
    func keeps(_ shown: QxEqBandValue, in wanted: QxEqBandValue) -> Bool {
        (wanted.filter == filter || filter == shown.filter)
            && (wanted.freq == freq || freq == shown.freq)
            && (wanted.gain == gain || abs(gain - shown.gain) <= 0.06)
            && (wanted.q == q || abs(q - shown.q) <= 0.02)
    }
}

extension QudelixController {
    static let typedValueDropped = "The typed value was not applied \u{2014} the curve changed."

    var curveStamp: CurveStamp {
        CurveStamp(slot: activePreset, group: eqGroup, bandCount: bandCount, bands: bands,
                   source: currentSourceName, requested: requestedCorrection?.bands,
                   requestedPreGain: requestedCorrection?.preamp)
    }

    private func stillShows(_ stamp: CurveStamp) -> Bool {
        isReady && !eqSettling && eqGroup == stamp.group && bandCount == stamp.bandCount
            && (activePreset == nil || activePreset == stamp.slot)
            && currentSourceName == stamp.source
            && requestedCorrection?.bands == stamp.requested
            && requestedCorrection?.preamp == stamp.requestedPreGain
    }

    func typedCommit(_ index: Int, _ change: @escaping (inout QxEqBandValue, Double) -> Void) -> (Double) -> Void {
        let stamp = curveStamp
        let ready = isReady && !eqSettling
        return { [weak self] value in
            guard let self, self.bands.indices.contains(index) else { return }
            var wanted = self.bands[index]
            change(&wanted, value)
            guard wanted != self.bands[index] else { return }
            guard ready, self.stillShows(stamp), stamp.bands.indices.contains(index),
                  self.bands[index].keeps(stamp.bands[index], in: wanted) else {
                if self.lastImportSummary?.contains(Self.typedValueDropped) != true {
                    self.announce(Self.typedValueDropped)
                }
                return
            }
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
