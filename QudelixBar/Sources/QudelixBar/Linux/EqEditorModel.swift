import Foundation

package enum EqLoadState: Equatable {
    case loading
    case ready
    case failed
}

package struct EqHeadroomAdvice: Equatable {
    package var peakBoost = 0.0
    package var suggestion: Double?
    package var shortfall = 0.0

    package init() {}

    init(_ advice: EQHeadroom.Advice) {
        peakBoost = advice.peakBoost
        suggestion = advice.suggestion
        shortfall = advice.shortfall
    }

    package var text: String {
        guard peakBoost >= 0.05 else { return "No band boost to offset." }
        let boost = String(format: "Bands boost by up to %.1f dB", peakBoost)
        if shortfall >= 0.05 {
            return boost + String(format: " \u{2014} %.1f dB more than pre-gain can take back.", shortfall)
        }
        return suggestion == nil ? boost + "; pre-gain covers it." : boost + "."
    }

    package var buttonTitle: String? {
        suggestion.map { String(format: "Set %.1f dB", $0) }
    }
}

package struct EqDivergence: Equatable {
    package var spans: [ClosedRange<Int>]
    package var peak: Double
    package var peakIndex: Int
}

package struct EqEditorState: Equatable {
    package var ready = false
    package var loadState = EqLoadState.loading
    package var groupLabel = ""
    package var bands: [EqBand] = []
    package var preGain = 0.0
    package var enabled = true
    package var muted: [Int: EqFilterKind] = [:]
    package var selected: Int?
    package var isGraphic = false
    package var canEdit = false
    package var canStepHistory = false
    package var canUndo = false
    package var canRedo = false
    package var readOnlyReason: String?
    package var undoLabel: String?
    package var redoLabel: String?
    package var sourceName: String?
    package var requested: [EqBand]?
    package var comparable: [EqBand] = []
    package var headroom = EqHeadroomAdvice()
    package var activeSlot: Int?
    package var isTwentyBand = false
    package var modeChanging = false
    package var canSwitchMode = false

    package init() {}

    package func divergence(count: Int = 220) -> EqDivergence? {
        guard let requested else { return nil }
        let asked = EqCurveGeometry.response(bands: requested, count: count)
        let applied = EqCurveGeometry.response(bands: comparable, count: count)
        guard let reading = EQDivergence.reading(requested: asked, applied: applied) else { return nil }
        return EqDivergence(spans: reading.spans, peak: reading.peak, peakIndex: reading.peakIndex)
    }

    package var bandCount: Int { bands.count }

    package func isMuted(_ index: Int) -> Bool {
        guard muted[index] != nil, bands.indices.contains(index) else { return false }
        return bands[index].filter == .bypass
    }
}

package struct EqImportResult: Equatable {
    package var accepted: Bool
    package var summary: String

    package init(accepted: Bool, summary: String) {
        self.accepted = accepted
        self.summary = summary
    }
}

@MainActor
package final class EqEditorModel {
    package static let undoDepth = 40
    package static let burstWindow: TimeInterval = 0.7
    package static let sessionRefusal = "A tuning session is running \u{2014} finish or stop it first."
    package static let followRefusal = "Auto-fit or Auto-trim is moving the gains \u{2014} "
        + "press Keep, or turn them off, to edit."

    private struct SourceMemo {
        var name: String?
        var requested: ParametricEQFile?
        var curve: [QxEqBandValue]?
        var preGain: Double?
        var slotEdited = true
        var sourceSlot: Int?
    }

    private var slotEdited = false
    private var wroteOnOurOwn = false
    private var savedSlot: Int?
    private(set) var sourceSlot: Int?

    private struct BeforeLoad {
        var activeSlot: Int?
        var memo: SourceMemo
        var muted: [Int: QxFilter]
        var undo: [EqHistoryEntry]
        var undoMemos: [SourceMemo]
        var redo: [EqHistoryEntry]
        var redoMemos: [SourceMemo]
        var wroteOnOurOwn: Bool
        var savedSlot: Int?
    }

    private var pendingLoads: [BeforeLoad] = []
    private var loadLanded = false
    var loadPending: Bool { !pendingLoads.isEmpty }
    private var sessionStart: (bands: [QxEqBandValue], preGain: Double)?

    private enum WriteKey: Hashable {
        case band(Int)
        case preGain
    }

    private enum WriteValue {
        case band(QxEqBandValue)
        case preGain(Double)
    }

    private unowned let host: AppModel

    private var observers: [Int: (EqEditorState) -> Void] = [:]
    private var nextObserverID = 0
    package private(set) var state = EqEditorState()

    private var group: QxEqGroup = .user
    private var identity: String?
    private var activeSlot: Int?
    private var activeName: String?
    private var bands: [QxEqBandValue] = []
    private var preGain = 0.0
    private var enabled = true
    private var muted: [Int: QxFilter] = [:] {
        didSet {
            if muted.isEmpty, !oldValue.isEmpty {
                host.mutesCleared()
            } else if oldValue.isEmpty, !muted.isEmpty {
                host.parkSaveForMute()
            }
        }
    }
    private var selected: Int?
    private var isGraphic = false
    private var ready = false
    private var readFailed = false
    private var recheck = false
    private var sourceName: String?
    private var requested: ParametricEQFile?
    private var sourceCurve: [QxEqBandValue]?
    private var sourcePreGain: Double?
    private var undoMemos: [SourceMemo] = []
    private var redoMemos: [SourceMemo] = []
    private var headroomMemo: (bands: [QxEqBandValue], preGain: Double, advice: EqHeadroomAdvice)?
    private var modeSwitchPending = false
    private var lastModeRequest = Date.distantPast
    package var modeRetryDelays: [TimeInterval] = [1, 2, 2]
    private(set) var sessionActive = false
    private(set) var following = false
    private var flashHolds = 0
    private var modeChanging = false

    private var undoStack: [EqHistoryEntry] = []
    private var redoStack: [EqHistoryEntry] = []
    private var suppressUndo = false
    private var lastEditLabel = ""
    private var lastEditAt = Date.distantPast

    private var pending: [WriteKey: WriteValue] = [:]
    private var order: [WriteKey] = []
    private var operations: [() async -> Void] = []
    private var worker: Task<Void, Never>?
    private var running = false
    private var generation = 0

    init(host: AppModel) {
        self.host = host
    }

    @discardableResult
    package func addObserver(_ observer: @escaping (EqEditorState) -> Void) -> Int {
        nextObserverID += 1
        observers[nextObserverID] = observer
        observer(state)
        return nextObserverID
    }

    package func removeObserver(_ id: Int) {
        observers[id] = nil
    }

    var hasMutes: Bool { !muted.isEmpty }

    func writeRealShapes(_ session: QxSession) async -> [Int: QxFilter] {
        let held = muted
        for index in held.keys.sorted() where bands.indices.contains(index) && bands[index].filter == .bypass {
            var real = bands[index]
            real.filter = held[index] ?? .peak
            try? await session.writeBand(index: index, real)
        }
        return held
    }

    func writeMutedShapes(_ held: [Int: QxFilter], _ session: QxSession) async {
        for index in held.keys.sorted() where bands.indices.contains(index) && muted[index] != nil {
            try? await session.writeBand(index: index, bands[index])
        }
    }

    private var linkedAndRead: Bool { ready && host.state.connection.isConnected && host.session != nil }

    var canWriteBands: Bool {
        linkedAndRead && !operationInFlight && !modeChanging
            && (host.state.status?.eqGroup ?? group) == group
    }

    var readOnly: Bool { sessionActive || following }

    package var canEdit: Bool { canWriteBands && !readOnly }

    var isFlashing: Bool { flashHolds > 0 }

    var isModeChanging: Bool { modeChanging }

    var isSettling: Bool { operationInFlight || flashHolds > 0 || modeChanging }

    var isReady: Bool { ready }

    var liveBands: [QxEqBandValue] { bands }

    var livePreGain: Double { preGain }

    var liveEnabled: Bool { enabled }

    func setSessionActive(_ on: Bool) {
        guard on != sessionActive else { return }
        sessionActive = on
        if on {
            sessionStart = (bands, preGain)
        } else if let start = sessionStart {
            sessionStart = nil
            if !ReferenceFollower.sameQuantized(bands, start.bands) || abs(preGain - start.preGain) > 0.05 {
                slotEdited = true
            }
        }
        publish()
    }

    func setFollowing(_ on: Bool) {
        guard on != following else { return }
        following = on
        publish()
    }

    private var operationInFlight: Bool { running || !operations.isEmpty }

    package var bandCapacity: Int { group.bandCount }

    var currentGroup: QxEqGroup { group }

    package var writeRefusal: String? { writeRefusal(attempted: true) }

    package func writeRefusal(attempted: Bool) -> String? {
        if canWriteBands, !sessionActive { return nil }
        if host.state.connection.isConnected, sessionActive { return Self.sessionRefusal }
        switch host.state.connection {
        case .connected:
            return "The 5K is busy \u{2014} try again in a moment."
        case .unsupported:
            return attempted ? "Not applied \u{2014} this device isn\u{2019}t supported."
                : "This device isn\u{2019}t supported."
        default:
            return attempted ? "Connect the 5K first \u{2014} nothing was applied." : "Connect the 5K to apply."
        }
    }

    func markedSlot(reported: Int?) -> Int? {
        if let reported { return reported }
        return !slotEdited && wroteOnOurOwn ? activeSlot : nil
    }

    var markedName: String? { activeName }

    func savedToSlot(_ index: Int) {
        savedSlot = index
        sourceSlot = index
        if activeSlot == index { slotEdited = false }
    }

    func liveCurve() -> PresetLibrary.LiveCurve? {
        guard linkedAndRead else { return nil }
        var live = bands
        for (index, shape) in muted where live.indices.contains(index) && live[index].filter == .bypass {
            live[index].filter = shape
        }
        return PresetLibrary.LiveCurve(bands: live, preGain: preGain, group: group,
                                       sourceName: sourceName)
    }

    @discardableResult
    func apply(_ file: ParametricEQFile, named name: String? = nil,
               undoLabel: String = "import", headphoneFit: Bool = false) -> EqImportResult {
        if let refusal = writeRefusal {
            return EqImportResult(accepted: false, summary: refusal)
        }
        let capacity = group.bandCount
        let fitted = file.fitted(toBandCount: capacity)
        checkpoint(undoLabel, discrete: true)
        muted = [:]
        sourceName = name
        sourceSlot = nil
        requested = file
        sourceCurve = nil
        sourcePreGain = nil
        let preamp = max(-12, min(12, fitted.preamp))
        var request = ParametricEQFile()
        request.preamp = preamp
        request.bands = fitted.bands
        let dropped = fitted.droppedBands
        let summary = (["Applied \(Self.bandCount(fitted.bands.count)), pre-gain "
            + DisplayFormat.decibels(preamp)
            + (dropped > 0 ? " \u{00B7} \(Self.bandCount(dropped)) dropped"
                + (file.bands.count > capacity && group != .b20 ? " (fit in 20-band mode)" : "")
                : "")] + fitted.notes).joined(separator: " \u{00B7} ")
        DebugLog.shared.log("import: \(summary)")
        host.armSave()
        enqueueOperation { [weak self] in
            guard let self, let session = self.host.session else { return }
            do {
                let applied = try await session.applyParametric(request, expecting: self.group,
                                                                recording: nil)
                let snapshot = await session.snapshot()
                self.adoptDeviceState(applied, snapshot: snapshot)
                self.sourceCurve = self.bands
                self.sourcePreGain = self.preGain
                self.publish()
                self.host.eqHost.onBaseEvent?(headphoneFit ? .headphoneFit : .fit)
                await self.host.refreshStatus()
            } catch {
                DebugLog.shared.log("import failed: \(QudelixCLI.describe(error))")
                self.reloadFromDevice()
            }
        }
        return EqImportResult(accepted: true, summary: summary)
    }

    package static let exportFileName = "QudelixEQ.txt"
    package static let exportTitle = "Save the current EQ"
    package static let exportHelp = "Save the curve the 5K is running now as a parametric EQ text file."

    package var canExport: Bool { liveCurve() != nil }

    package func exportText() -> String? {
        liveCurve().map { QudelixController.exportText(bands: $0.bands, preGain: $0.preGain) }
    }

    @discardableResult
    package func exportFile(to url: URL) -> Bool {
        guard let text = exportText() else {
            host.notify(.failure, "Connect the 5K first \u{2014} there is no EQ to save.")
            return false
        }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            let name = QudelixController.displayName(url.lastPathComponent)
            host.notify(.failure, "Couldn\u{2019}t save \(name) \u{2014} check that the folder is writable "
                + "and the disk has room.")
            return false
        }
    }

    @discardableResult
    package func importFile(at url: URL) -> EqImportResult {
        let name = SafeText.scrubbed(url.lastPathComponent, limit: 64)
        guard let data = SafeFile.read(url, cap: CLI.maxImportBytes) else {
            return reported(EqImportResult(accepted: false,
                summary: "Couldn\u{2019}t read \(name) \u{2014} an EQ preset is a plain text file, and not a large one."))
        }
        guard let text = ParametricEQFile.decodeText(data) else {
            return reported(EqImportResult(accepted: false, summary: "Could not read \(name) as text."))
        }
        return importText(text, named: url.deletingPathExtension().lastPathComponent, fileName: name)
    }

    @discardableResult
    package func importText(_ text: String, named name: String, fileName: String? = nil) -> EqImportResult {
        guard let parsed = ParametricEQFile.parse(text) else {
            return reported(EqImportResult(accepted: false,
                                           summary: "No filters found in \(fileName ?? name)."))
        }
        return reported(apply(parsed, named: name))
    }

    private func reported(_ result: EqImportResult) -> EqImportResult {
        host.notify(result.accepted ? .success : .failure, result.summary)
        return result
    }

    package func response(count: Int = 220) -> [Double] {
        EqCurveGeometry.response(bands: state.bands, count: count)
    }

    package func waitForIdle() async {
        if let current = worker { await current.value }
    }

    func flushWrites() async {
        await waitForIdle()
    }

    static func bandCount(_ count: Int) -> String {
        count == 1 ? "1 band" : "\(count) bands"
    }

    package func select(_ index: Int?) {
        if let index, !bands.indices.contains(index) { return }
        guard selected != index else { return }
        selected = index
        publish()
    }

    package func setBand(_ index: Int, _ band: EqBand) {
        guard canEdit else { return }
        commitBand(index, band.raw, persist: true, record: true, force: false)
    }

    package func setPreGain(_ db: Double) {
        guard canEdit else { return }
        commitPreGain(db, persist: true, record: true, force: false)
    }

    package func zeroBand(_ index: Int) {
        guard canEdit, bands.indices.contains(index) else { return }
        var band = bands[index]
        if band.filter != .bypass, !band.filter.hasGain { band.filter = .peak }
        band.gain = 0
        guard band != bands[index] else { return }
        checkpoint("zero band \(index + 1)", discrete: true)
        suppressUndo = true
        defer { suppressUndo = false }
        commitBand(index, band, persist: true, record: false, force: false)
    }

    package func setBandMuted(_ index: Int, _ on: Bool) {
        guard canEdit, bands.indices.contains(index) else { return }
        checkpoint(on ? "mute band \(index + 1)" : "unmute band \(index + 1)", discrete: true)
        suppressUndo = true
        defer { suppressUndo = false }
        if on {
            let shape = bands[index].filter
            guard shape != .bypass else { return }
            var band = bands[index]
            band.filter = .bypass
            muted[index] = shape
            commitBand(index, band, persist: false, record: false, force: false)
            guard bands[index].filter == .bypass else {
                muted[index] = nil
                return
            }
        } else {
            guard state.isMuted(index), let shape = muted[index] else { return }
            var band = bands[index]
            band.filter = shape
            commitBand(index, band, persist: false, record: false, force: false)
        }
        publish()
    }

    package func flatten() {
        guard canEdit else { return }
        checkpoint("flatten", discrete: true)
        suppressUndo = true
        defer { suppressUndo = false }
        forgetSource()
        commitPreGain(0, persist: true, record: false, force: false)
        for index in bands.indices {
            var band = bands[index]
            guard band.gain != 0 else { continue }
            band.gain = 0
            commitBand(index, band, persist: true, record: false, force: false)
        }
        host.eqHost.onBaseEvent?(.cleared)
    }

    package func resetLayout() {
        guard canEdit else { return }
        checkpoint("reset band layout", discrete: true)
        suppressUndo = true
        defer { suppressUndo = false }
        forgetSource()
        commitPreGain(0, persist: true, record: false, force: false)
        let defaults = group.defaultFreqs
        for index in bands.indices where defaults.indices.contains(index) {
            commitBand(index, QxEqBandValue(filter: .peak, freq: defaults[index], gain: 0, q: 1),
                       persist: true, record: false, force: false)
        }
        host.eqHost.onBaseEvent?(.cleared)
    }

    private func forgetSource() {
        sourceName = nil
        requested = nil
        sourceCurve = nil
        sourcePreGain = nil
    }

    private var currentMemo: SourceMemo {
        SourceMemo(name: sourceName, requested: requested, curve: sourceCurve, preGain: sourcePreGain,
                   slotEdited: slotEdited, sourceSlot: sourceSlot)
    }

    private func restore(_ memo: SourceMemo) {
        sourceName = memo.name
        requested = memo.requested
        sourceCurve = memo.curve
        sourcePreGain = memo.preGain
        slotEdited = memo.slotEdited
        sourceSlot = memo.sourceSlot
    }

    package var curveMatchesSource: Bool {
        guard let curve = sourceCurve, let gain = sourcePreGain,
              curve.count == bands.count, abs(gain - preGain) < 0.06 else { return false }
        for (a, b) in zip(curve, bands) {
            if a.filter != b.filter || a.freq != b.freq { return false }
            if abs(a.gain - b.gain) > 0.06 || abs(a.q - b.q) > 0.02 { return false }
        }
        return true
    }

    package var currentSourceName: String? { sourceName }

    package func applySuggestedPreGain() {
        guard !sessionActive, !following, let db = state.headroom.suggestion else { return }
        setPreGain(db)
    }

    package func setEnabled(_ on: Bool) {
        guard !sessionActive else { return }
        host.setEqEnabled(on)
    }

    package func undo() { step(undo: true) }
    package func redo() { step(undo: false) }

    private func step(undo: Bool) {
        guard canWriteBands, !sessionActive else { return }
        guard let entry = undo ? undoStack.popLast() : redoStack.popLast() else { return }
        let entryMemo = (undo ? undoMemos.popLast() : redoMemos.popLast()) ?? SourceMemo()
        let here = makeEntry(entry.label)
        if undo {
            redoStack.append(here)
            redoMemos.append(currentMemo)
            if redoStack.count > Self.undoDepth {
                redoStack.removeFirst()
                redoMemos.removeFirst()
            }
            removeFromFile(entry)
        } else {
            undoStack.append(here)
            undoMemos.append(currentMemo)
            if undoStack.count > Self.undoDepth {
                undoStack.removeFirst()
                undoMemos.removeFirst()
            }
            EqHistoryFile.append(here)
        }
        suppressUndo = true
        defer {
            suppressUndo = false
            lastEditLabel = ""
            lastEditAt = .distantPast
        }
        let target = entry.snapshot
        restore(entryMemo)
        muted = target.mutedBands
        if enabled != target.enabled {
            enabled = target.enabled
            host.setEqEnabled(target.enabled, persist: false)
        }
        commitPreGain(target.preGain, persist: false, record: false, force: false)
        for (index, band) in target.bands.enumerated()
        where index < bands.count && bands[index] != band {
            commitBand(index, band, persist: false, record: false, force: false)
        }
        muted = target.mutedBands
        host.armSave()
        publish()
        host.eqHost.onBaseEvent?(.undoRedo)
    }

    func commitBand(_ index: Int, _ value: QxEqBandValue, persist: Bool,
                    record: Bool, force: Bool) {
        guard canWriteBands, bands.indices.contains(index) else { return }
        let band = QxSession.clamped(value)
        guard force || band != bands[index] else { return }
        guard QxPacket.bandParamPayload(group: group, band: index, band) != nil else { return }
        if record { checkpoint("band \(index + 1)") } else { wroteOnOurOwn = true }
        bands[index] = band
        if band.filter != .bypass, muted[index] != nil { muted[index] = nil }
        enqueue(.band(index), .band(band))
        if persist { host.armSave() }
        publish()
    }

    func commitPreGain(_ db: Double, persist: Bool, record: Bool, force: Bool) {
        guard canWriteBands, db.isFinite else { return }
        let clamped = EQHeadroom.clamp(db)
        guard force || clamped != preGain else { return }
        if record { checkpoint("pre-gain") } else { wroteOnOurOwn = true }
        preGain = clamped
        enqueue(.preGain, .preGain(clamped))
        if persist { host.armSave() }
        publish()
    }

    func checkpoint(_ label: String, discrete: Bool = false) {
        guard !suppressUndo else { return }
        defer { if !sessionActive { slotEdited = true } }
        let now = host.clock.now()
        let continuing = !discrete && label == lastEditLabel
            && now.timeIntervalSince(lastEditAt) < Self.burstWindow
        lastEditLabel = label
        lastEditAt = now
        guard !continuing else { return }
        let entry = makeEntry(label)
        if let top = undoStack.last,
           top.snapshot.bands == entry.snapshot.bands,
           top.snapshot.preGain == entry.snapshot.preGain,
           top.snapshot.mutedBands == entry.snapshot.mutedBands,
           top.snapshot.enabled == entry.snapshot.enabled { return }
        undoStack.append(entry)
        undoMemos.append(currentMemo)
        if undoStack.count > Self.undoDepth {
            undoStack.removeFirst()
            undoMemos.removeFirst()
        }
        redoStack.removeAll()
        redoMemos.removeAll()
        EqHistoryFile.append(entry)
    }

    private func makeEntry(_ label: String) -> EqHistoryEntry {
        let base = host.eqHost.baseProvider?()
        let snapshot = EqSnapshot(groupRaw: group.rawValue, bands: base?.bands ?? bands,
                                  preGain: base?.preGain ?? preGain,
                                  enabled: enabled, name: activeName, mutedBands: muted,
                                  deviceIdentity: identity, activePreset: activeSlot)
        return EqHistoryEntry(recordedAt: host.clock.now(), label: label, snapshot: snapshot)
    }

    private func removeFromFile(_ entry: EqHistoryEntry) {
        var history = EqHistoryFile.load()
        guard let position = history.entries.lastIndex(where: {
            $0.label == entry.label && $0.snapshot.bands == entry.snapshot.bands
                && $0.snapshot.preGain == entry.snapshot.preGain
                && $0.snapshot.groupRaw == entry.snapshot.groupRaw
        }) else { return }
        history.entries.remove(at: position)
        EqHistoryFile.save(history)
    }

    private func enqueue(_ key: WriteKey, _ value: WriteValue) {
        if pending[key] == nil { order.append(key) }
        pending[key] = value
        kick()
    }

    func enqueueOperation(_ operation: @escaping () async -> Void) {
        operations.append(operation)
        publish()
        kick()
    }

    private func kick() {
        guard worker == nil else { return }
        let current = generation
        worker = Task { @MainActor [weak self] in
            guard let self else { return }
            while self.generation == current, await self.runNext() {}
            guard self.generation == current else { return }
            self.worker = nil
            if self.recheck {
                self.recheck = false
                self.statusChanged(self.host.state.status)
            }
        }
    }

    private func runNext() async -> Bool {
        guard let session = host.session else {
            pending.removeAll()
            order.removeAll()
            operations.removeAll()
            return false
        }
        if let key = order.first {
            order.removeFirst()
            guard let value = pending.removeValue(forKey: key) else { return true }
            do {
                switch value {
                case .band(let band):
                    if case .band(let index) = key { try await session.writeBand(index: index, band) }
                case .preGain(let db):
                    try await session.writePreGain(db: db)
                }
            } catch {
                DebugLog.shared.log("EQ write failed: \(QudelixCLI.describe(error))")
            }
            return true
        }
        if !operations.isEmpty {
            let operation = operations.removeFirst()
            running = true
            let started = generation
            await operation()
            if generation == started {
                running = false
                publish()
            }
            return true
        }
        return false
    }

    var isBusy: Bool { running || !pending.isEmpty || !operations.isEmpty || modeSwitchPending }

    func followedDiff(_ target: [QxEqBandValue], preGain wanted: Double)
        -> (pre: Double, changed: [(Int, QxEqBandValue)]) {
        let wantPre = EQHeadroom.clamp(ReferenceFollower.quantized(wanted))
        var changed: [(Int, QxEqBandValue)] = []
        for index in target.indices where bands.indices.contains(index) {
            var want = target[index]
            want.gain = min(max(ReferenceFollower.quantized(want.gain), -12), 12)
            var have = bands[index]
            have.gain = ReferenceFollower.quantized(have.gain)
            if want != have { changed.append((index, want)) }
        }
        return (wantPre, changed)
    }

    private func writeBaseDirect(_ session: QxSession,
                                 _ base: (bands: [QxEqBandValue], preGain: Double)) async -> Bool {
        guard base.bands.count == bands.count else { return false }
        let diff = followedDiff(base.bands, preGain: base.preGain)
        let preFirst = diff.pre < preGain
        do {
            if preFirst { try await writePreGainDirect(session, diff.pre) }
            for (index, want) in diff.changed {
                let band = QxSession.clamped(want)
                try await session.writeBand(index: index, band)
                bands[index] = band
                if band.filter != .bypass, muted[index] != nil { muted[index] = nil }
            }
            if !preFirst { try await writePreGainDirect(session, diff.pre) }
        } catch {
            DebugLog.shared.log("base EQ write failed: \(QudelixCLI.describe(error))")
            publish()
            return false
        }
        publish()
        return ReferenceFollower.sameQuantized(bands, base.bands)
            && abs(ReferenceFollower.quantized(preGain) - ReferenceFollower.quantized(base.preGain)) < 0.05
    }

    private func writePreGainDirect(_ session: QxSession, _ db: Double) async throws {
        guard db != preGain else { return }
        try await session.writePreGain(db: db)
        preGain = db
    }

    func putBaseBack(_ session: QxSession, _ base: (bands: [QxEqBandValue], preGain: Double)) async -> Bool {
        await writeBaseDirect(session, base)
    }

    func committingToFlash(_ session: QxSession, _ send: () async -> Void) async -> Bool {
        flashHolds += 1
        defer { flashHolds -= 1 }
        let base = host.eqHost.baseProvider?()
        if let base, !(await writeBaseDirect(session, base)) { return false }
        await send()
        if base != nil { host.eqHost.onFlashCommitted?() }
        return true
    }

    func savingWhileSilent(_ session: QxSession) async -> Bool {
        guard !hasMutes, !sessionActive else { return false }
        flashHolds += 1
        defer { flashHolds -= 1 }
        let followed = (bands: bands, preGain: preGain)
        if let base = host.eqHost.baseProvider?(), !(await writeBaseDirect(session, base)) { return false }
        try? await session.saveAll()
        _ = await writeBaseDirect(session, followed)
        return true
    }

    func prepareModeChange(_ session: QxSession) async -> Bool {
        await flushWrites()
        modeChanging = true
        if let base = host.eqHost.baseProvider?() {
            guard await writeBaseDirect(session, base) else {
                modeChanging = false
                return false
            }
            host.eqHost.onFlashCommitted?()
        }
        return true
    }

    func finishModeChange() {
        modeChanging = false
        publish()
    }

    func sessionOpened(_ session: QxSession, snapshot: QxStatusSnapshot) async {
        host.eqHost.onBaseEvent?(.reset)
        generation += 1
        worker = nil
        pending.removeAll()
        order.removeAll()
        operations.removeAll()
        running = false
        recheck = false
        undoStack = []
        redoStack = []
        lastEditLabel = ""
        lastEditAt = .distantPast
        selected = nil
        muted = [:]
        forgetSource()
        undoMemos = []
        redoMemos = []
        modeSwitchPending = false
        slotEdited = false
        wroteOnOurOwn = false
        savedSlot = nil
        sessionStart = nil
        group = snapshot.eqGroup
        identity = snapshot.deviceIdentity
        activeSlot = snapshot.activePresetIndex
        sourceSlot = snapshot.activePresetIndex
        pendingLoads = []
        loadLanded = false
        activeName = snapshot.activePresetName
        enabled = snapshot.eqEnabled ?? true
        isGraphic = snapshot.eqType == "GEQ"
        ready = false
        readFailed = false
        bands = []
        preGain = 0
        publish()
        let opening = generation
        let live = await session.livePreset()
        guard generation == opening else { return }
        if let preset = live {
            bands = preset.bands
            preGain = EQHeadroom.clamp(preset.preGain)
            ready = true
            host.eqHost.onReadback?(bands, preGain)
        } else {
            readFailed = true
        }
        seedHistory()
        publish()
    }

    func sessionClosed() {
        wroteOnOurOwn = false
        sourceSlot = nil
        pendingLoads = []
        loadLanded = false
        host.eqHost.endEqSession()
        host.eqHost.onBaseEvent?(.reset)
        flashHolds = 0
        modeChanging = false
        generation += 1
        worker = nil
        pending.removeAll()
        order.removeAll()
        operations.removeAll()
        running = false
        recheck = false
        ready = false
        readFailed = false
        bands = []
        undoStack = []
        redoStack = []
        selected = nil
        muted = [:]
        forgetSource()
        undoMemos = []
        redoMemos = []
        modeSwitchPending = false
        publish()
    }

    private func seedHistory() {
        let wanted = bands.count
        let entries = EqHistoryFile.load().entries.filter {
            $0.snapshot.groupRaw == group.rawValue && $0.snapshot.bands.count == wanted
                && ($0.snapshot.deviceIdentity == nil || $0.snapshot.deviceIdentity == identity)
        }
        undoStack = Array(entries.suffix(Self.undoDepth))
        undoMemos = Array(repeating: SourceMemo(), count: undoStack.count)
        redoMemos = Array(repeating: SourceMemo(), count: redoStack.count)
    }

    func statusChanged(_ snapshot: QxStatusSnapshot?) {
        guard let snapshot, ready || snapshot.eqGroup != group else { return }
        var changed = false
        if let on = snapshot.eqEnabled, on != enabled {
            enabled = on
            changed = true
        }
        let graphic = snapshot.eqType == "GEQ"
        if graphic != isGraphic {
            isGraphic = graphic
            changed = true
        }
        activeName = snapshot.activePresetName
        if snapshot.slotIsForeign { sourceSlot = nil }
        let slotMoved = snapshot.activePresetIndex != activeSlot
        let groupMoved = snapshot.eqGroup != group
        if slotMoved || groupMoved {
            if isBusy {
                recheck = true
            } else {
                if groupMoved {
                    group = snapshot.eqGroup
                    forgetSource()
                    sourceSlot = nil
                    host.eqHost.onBaseEvent?(.group)
                }
                activeSlot = snapshot.activePresetIndex
                if let index = activeSlot, !groupMoved {
                    sourceSlot = index
                    slotEdited = false
                    wroteOnOurOwn = false
                    if index != savedSlot { host.eqHost.onBaseEvent?(.deviceSlot) }
                } else if groupMoved {
                    slotEdited = false
                    wroteOnOurOwn = false
                }
                reloadFromDevice()
            }
        }
        if changed { publish() }
    }

    func reloadFromDevice() {
        enqueueOperation { [weak self] in
            guard let self, let session = self.host.session else { return }
            guard let preset = try? await session.readPreset() else { return }
            let snapshot = await session.snapshot()
            self.adoptDeviceState(preset, snapshot: snapshot)
            self.seedHistory()
            self.publish()
        }
    }

    package func retryRead() {
        guard readFailed, host.state.connection.isConnected, host.session != nil else { return }
        readFailed = false
        publish()
        enqueueOperation { [weak self] in
            guard let self, let session = self.host.session else { return }
            do {
                let preset = try await session.readPreset()
                let snapshot = await session.snapshot()
                guard self.host.session === session else { return }
                self.adoptDeviceState(preset, snapshot: snapshot)
                self.seedHistory()
            } catch {
                DebugLog.shared.log("EQ read failed: \(QudelixCLI.describe(error))")
                if self.host.session === session { self.readFailed = true }
            }
            self.publish()
        }
    }

    func adopt(_ preset: QxUserEqPreset, snapshot: QxStatusSnapshot) {
        adoptDeviceState(preset, snapshot: snapshot)
        publish()
    }

    private func adoptDeviceState(_ preset: QxUserEqPreset, snapshot: QxStatusSnapshot) {
        group = snapshot.eqGroup
        activeSlot = markedSlot(reported: snapshot.activePresetIndex)
        activeName = snapshot.activePresetName
        bands = preset.bands
        preGain = EQHeadroom.clamp(preset.preGain)
        enabled = snapshot.eqEnabled ?? enabled
        isGraphic = snapshot.eqType == "GEQ"
        ready = true
        readFailed = false
        muted = muted.filter { bands.indices.contains($0.key) && bands[$0.key].filter == .bypass }
        if let selected, !bands.indices.contains(selected) { self.selected = nil }
        host.eqHost.onReadback?(bands, preGain)
    }

    func presetLoading(_ label: String, slot: Int) {
        let followed = host.eqHost.baseProvider?() != nil
        pendingLoads.append(BeforeLoad(activeSlot: activeSlot, memo: currentMemo, muted: muted,
                                       undo: undoStack, undoMemos: undoMemos,
                                       redo: redoStack, redoMemos: redoMemos,
                                       wroteOnOurOwn: wroteOnOurOwn, savedSlot: savedSlot))
        checkpoint("load " + label, discrete: true)
        slotEdited = false
        wroteOnOurOwn = followed
        savedSlot = nil
        muted = [:]
        forgetSource()
        activeSlot = slot
        sourceSlot = slot
    }

    func presetLoaded() {
        guard loadPending else { return }
        pendingLoads.removeFirst()
        loadLanded = true
        settleLoad()
    }

    func presetRefused() {
        guard loadPending else { return }
        let before = pendingLoads.removeFirst()
        if pendingLoads.isEmpty {
            activeSlot = before.activeSlot
            restore(before.memo)
            muted = before.muted
            undoStack = before.undo
            undoMemos = before.undoMemos
            redoStack = before.redo
            redoMemos = before.redoMemos
            wroteOnOurOwn = before.wroteOnOurOwn
            savedSlot = before.savedSlot
            lastEditLabel = ""
        } else {
            pendingLoads[0] = before
        }
        settleLoad()
        publish()
    }

    private func settleLoad() {
        guard !loadPending, loadLanded else { return }
        loadLanded = false
        host.eqHost.onBaseEvent?(.slotLoad)
    }

    func checkpointForImport(_ label: String) {
        checkpoint(label, discrete: true)
    }

    private func headroom() -> EqHeadroomAdvice {
        if let memo = headroomMemo, memo.preGain == preGain, memo.bands == bands { return memo.advice }
        let advice = EqHeadroomAdvice(EQHeadroom.advice(for: bands, preGain: preGain))
        headroomMemo = (bands, preGain, advice)
        return advice
    }

    var canSwitchMode: Bool {
        canWriteBands && !readOnly && !modeSwitchPending && !isFlashing
    }

    package func setEqMode(twentyBand: Bool) {
        guard host.state.connection.isConnected, host.session != nil, ready else { return }
        guard !sessionActive else { return host.notify(.failure, Self.sessionRefusal) }
        guard !following else { return host.notify(.failure, Self.followRefusal) }
        guard canSwitchMode else { return host.notify(.failure, "The 5K is busy \u{2014} try again in a moment.") }
        let desired: QxEqGroup = twentyBand ? .b20 : .user
        guard desired != group else { return }
        let now = host.clock.now()
        guard now.timeIntervalSince(lastModeRequest) > 0.3 else { return }
        lastModeRequest = now
        guard let session = host.session else { return }
        modeSwitchPending = true
        publish()
        let delays = modeRetryDelays
        let opened = generation
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard await self.prepareModeChange(session) else {
                self.modeSwitchPending = false
                self.publish()
                return self.host.notify(.failure,
                                        "Could not switch the EQ mode." + AppModel.retryAdvice)
            }
            guard self.generation == opened else { return }
            self.enqueueOperation { [weak self] in
                guard let self else { return }
                defer {
                    self.modeSwitchPending = false
                    self.finishModeChange()
                }
                guard let session = self.host.session else { return }
                do {
                    DebugLog.shared.log("requesting EQ mode: \(twentyBand ? "20-band" : "10-band")")
                    try await session.setEqMode(twentyBand: twentyBand, retryDelays: delays)
                    let preset = try await session.readPreset()
                    let snapshot = await session.snapshot()
                    guard self.host.session === session else { return }
                    self.muted = [:]
                    self.forgetSource()
                    self.adoptDeviceState(preset, snapshot: snapshot)
                    self.seedHistory()
                    self.host.eqHost.onBaseEvent?(.group)
                    await self.host.refreshStatus()
                } catch {
                    DebugLog.shared.log("EQ mode switch failed: \(QudelixCLI.describe(error))")
                    self.host.notify(.failure, "The 5K did not switch EQ mode." + AppModel.retryAdvice)
                    self.reloadFromDevice()
                }
            }
        }
    }

    private func publish() {
        var next = EqEditorState()
        next.ready = ready
        next.loadState = ready ? .ready : (readFailed ? .failed : .loading)
        next.groupLabel = QxFormat.groupLabel(group)
        next.bands = bands.map(EqBand.init)
        next.preGain = preGain
        next.enabled = enabled
        next.muted = muted.mapValues(EqFilterKind.init)
        next.selected = selected
        next.isGraphic = isGraphic
        next.canEdit = canEdit
        next.canStepHistory = canWriteBands && !sessionActive
        next.canUndo = !undoStack.isEmpty
        next.canRedo = !redoStack.isEmpty
        next.readOnlyReason = sessionActive ? Self.sessionRefusal : (following ? Self.followRefusal : nil)
        next.undoLabel = undoStack.last?.label
        next.redoLabel = redoStack.last?.label
        next.sourceName = sourceName
        next.requested = requested.map { $0.bands.map(EqBand.init) }
        var comparable = bands
        for (index, shape) in muted where comparable.indices.contains(index) && comparable[index].filter == .bypass {
            comparable[index].filter = shape
        }
        next.comparable = comparable.map(EqBand.init)
        next.headroom = headroom()
        next.activeSlot = activeSlot
        next.isTwentyBand = group == .b20
        next.modeChanging = modeChanging || modeSwitchPending
        next.canSwitchMode = canSwitchMode
        guard next != state else { return }
        state = next
        for observer in observers.values { observer(next) }
    }
}
