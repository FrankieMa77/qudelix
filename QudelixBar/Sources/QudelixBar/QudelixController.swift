import Combine
import Foundation
import SwiftUI

@MainActor
final class QudelixController: ObservableObject {
    enum ConnectionState: Equatable {
        case disconnected
        case connected(name: String)
    }

    enum Compatibility: Equatable {
        case checking
        case ok
        case unsupported(title: String, detail: String)

        var canWrite: Bool { self == .ok }
    }

    @Published var compatibility: Compatibility = .checking

    @Published var connection: ConnectionState = .disconnected
    @Published var usbWired = false
    @Published var firmwareVersion: String?
    @Published var batteryPercent: Int?
    @Published var charging = false
    @Published var chargerConnected = false
    @Published var batteryLow = false
    @Published var chargerState: Int?
    @Published var dacState: Int?
    @Published var chargerEnabled: Bool?
    @Published var batteryCare: Bool?
    @Published var sampleRate: String?
    @Published var inputSource: String?
    @Published var activeCall: Bool?
    @Published var receivingReports = false
    @Published private(set) var groupSettling = false
    @Published private(set) var deviceSilent = false

    @Published var volumeDb: Double = -30
    @Published var volumeMax: Double = 0
    @Published var muted = false
    var volumeRange: ClosedRange<Double> { (volumeMax - 60)...volumeMax }

    @Published var trimLeftDb: Double = 0
    @Published var trimRightDb: Double = 0

    @Published var volumeLimitDb: Double = 0

    @Published var dacFilterType: Int?

    @Published var crossfeedLevel: Int?

    @Published var codecLabel: String?
    @Published var outputHighGain: Bool?

    var chargeSummary: String? {
        guard chargerState != nil else { return nil }
        if !chargerConnected { return "On battery" }
        if charging { return "Plugged in, charging" }
        if chargerEnabled == false { return "Plugged in — charging is switched off" }
        return "Plugged in, not charging"
    }

    var dacFilterLabel: String? {
        guard let i = dacFilterType,
              QxStatusParser.dacFilters.indices.contains(i) else { return nil }
        return QxStatusParser.dacFilters[i]
    }

    @Published var usbFsMode: Int?

    @Published var eqEnabled = true
    @Published var preGain: Double = 0
    @Published var bands: [QxEqBandValue] = QxEq.defaultFreqs.map {
        QxEqBandValue(filter: .peak, freq: $0, gain: 0, q: 1.0)
    }
    @Published var presetNames: [Int: String] = [:]
    @Published var activePreset: Int?
    @Published var sourceSlot: Int?
    @Published var lastImportSummary: String?

    @Published private(set) var mutedBands: [Int: QxFilter] = [:] {
        didSet {
            guard !holdingMutes else { return }
            if mutedBands.isEmpty {
                if !oldValue.isEmpty { releaseParkedSave() }
            } else if let work = saveAllWork, !work.isCancelled {
                work.cancel()
                saveAllWork = nil
                saveWasPending = true
            }
        }
    }
    private var holdingMutes = false

    @Published private(set) var requestedCorrection: ParametricEQFile?

    var previewPane: PopoverView.Pane?
    private(set) var paneRequest: PopoverView.Pane?
    @Published private(set) var paneRequests = 0
    func requestPane(_ pane: PopoverView.Pane) {
        paneRequest = pane
        paneRequests &+= 1
    }
    @Published private(set) var eqGroup: QxEqGroup = .user
    var bandCount: Int { eqGroup.bandCount }

    @Published private(set) var byEarSessionActive = false

    private var sessionBase: (bands: [QxEqBandValue], preGain: Double,
                              enabled: Bool, muted: [Int: QxFilter])?
    private var saveWasPending = false
    private var curveCameFromDevice = false

    func setByEarSessionActive(_ active: Bool) {
        if active { beginEqSession() } else { endEqSession() }
    }

    func beginEqSession() {
        guard !byEarSessionActive else { return }
        if let work = saveAllWork, !work.isCancelled { saveWasPending = true }
        saveAllWork?.cancel()
        saveAllWork = nil
        let live = baseProvider?()
        sessionBase = (live?.bands ?? bands, live?.preGain ?? preGain, eqEnabled, mutedBands)
        curveCameFromDevice = false
        byEarSessionActive = true
        flushPendingEqSends()
        onSessionBegin?()
    }

    func endEqSession(observe: Bool = true) {
        let wasActive = byEarSessionActive
        byEarSessionActive = false
        if wasActive, !curveCameFromDevice, let before = sessionBase,
           !Self.sameQuantized(bands, before.bands) || abs(preGain - before.preGain) > 0.05 {
            noteUserEdit()
        }
        sessionBase = nil
        if wasActive {
            releaseParkedSave()
            if observe, presetRead { eqObserved() }
        }
        if lastImportSummary == Self.sessionRefusalText { lastImportSummary = nil }
        onSessionEnd?()
    }

    private static let sessionRefusalText = "A tuning session is running \u{2014} finish or stop it first."

    private func refuseDuringSession() -> Bool {
        guard byEarSessionActive else { return false }
        lastImportSummary = Self.sessionRefusalText
        return true
    }

    var baseProvider: (() -> (bands: [QxEqBandValue], preGain: Double)?)?
    var onReadback: (([QxEqBandValue], Double) -> Void)?
    var onBaseEvent: ((EqBaseEvent) -> Void)?
    var onFlashCommitted: (() -> Void)?
    var onSessionBegin: (() -> Void)?
    var onSessionEnd: (() -> Void)?
    var onUserPick: (() -> Void)?
    var followEngaged: (() -> Bool)?
    var slotReported: Bool { slotReportSeen }
    var onReferenceLanded: ((ReferenceCurve, QxEqGroup) -> Void)?

    var userBands: [QxEqBandValue] { baseProvider?()?.bands ?? bands }
    var userPreGain: Double { baseProvider?()?.preGain ?? preGain }
    var eqReadBack: Bool { presetRead }
    var eqRestoreDecided: Bool { restoreDecidedGroups.contains(eqGroup.rawValue) }
    var eqSettling: Bool { pendingGroup != nil || pendingEqMode != nil || groupSettling }

    func landReference(_ curve: ReferenceCurve) { onReferenceLanded?(curve, eqGroup) }

    private let hid = HIDTransport()
    private let ble = BLETransport()

    enum Link: String { case none, usb, bluetooth }
    @Published private(set) var link: Link = .none { didSet { if link != oldValue { judgeControlLink() } } }

    private func transportSend(_ cmd: QxCmd, _ data: [UInt8] = []) {
        #if DEBUG
        trace("\(cmd)")
        debugWire?(cmd, data)
        #endif
        if cmd == .reqEqPreset { noteCurveAsked() }
        watchForSilence()
        switch link {
        case .usb: hid.send(cmd, data)
        case .bluetooth: ble.send(cmd, data)
        case .none: DebugLog.shared.log("send dropped (no link): \(cmd)")
        }
    }

    private func transportSendCoalesced(_ cmd: QxCmd, _ data: [UInt8], key: String) {
        #if DEBUG
        trace("coalesced:\(cmd)")
        debugWire?(cmd, data)
        #endif
        if cmd.shapesTheCurve { curveWrittenAt = Date() }
        watchForSilence()
        switch link {
        case .usb: hid.sendCoalesced(cmd, data, key: key)
        case .bluetooth: ble.sendCoalesced(cmd, data, key: key)
        case .none: DebugLog.shared.log("coalesced send dropped (no link): \(cmd)")
        }
    }

    private var lastPacketAt = Date.distantPast
    private var silenceWatch: Task<Void, Never>?
    var silenceWait: TimeInterval = 3
    var silentRetryWait: TimeInterval = 10

    private func watchForSilence() {
        guard silenceWatch == nil, receivingReports, !deviceSilent else { return }
        let asked = Date()
        silenceWatch = Task { @MainActor [weak self] in
            for attempt in 0..<2 {
                try? await Task.sleep(for: .seconds(self?.silenceWait ?? 0))
                guard let self, !Task.isCancelled else { return }
                if self.lastPacketAt > asked {
                    self.silenceWatch = nil
                    return
                }
                if attempt == 0 { self.askForLife() }
            }
            self?.wentSilent()
        }
    }

    private func askForLife() {
        transportSend(.reqDevStatus, [QxStatusMask.audio | QxStatusMask.power
                                 | QxStatusMask.conn | QxStatusMask.vol])
    }

    private func wentSilent() {
        DebugLog.shared.log("the 5K stopped answering \u{2014} holding all writes")
        deviceSilent = true
        pendingEqMode = nil
        endSettling()
        silenceWatch = Task { @MainActor [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(self?.silentRetryWait ?? 0))
                guard let self, !Task.isCancelled, self.deviceSilent else { return }
                self.askForLife()
            }
        }
    }

    private func forgetSilence() {
        silenceWatch?.cancel()
        silenceWatch = nil
        if deviceSilent { deviceSilent = false }
    }

    private var settleTask: Task<Void, Never>?
    var settleQuiet: TimeInterval = 0.4
    var settleLimit: TimeInterval = 3

    private func beginSettling() {
        settleTask?.cancel()
        groupSettling = true
        let began = Date()
        settleTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                let quietSince = max(began, self.lastPacketAt)
                let left = min(self.settleQuiet - Date().timeIntervalSince(quietSince),
                               self.settleLimit - Date().timeIntervalSince(began))
                guard left > 0 else { break }
                try? await Task.sleep(for: .seconds(left))
            }
            guard let self, !Task.isCancelled else { return }
            self.settled()
            guard !self.slotReportSeen else { return }
            try? await Task.sleep(for: .seconds(self.settleQuiet))
            guard !Task.isCancelled, !self.slotReportSeen, !self.deviceSilent else { return }
            self.transportSend(.reqDevConfig, [QxConfigMask.sys2 | QxConfigMask.eq])
        }
    }

    private func settled() {
        groupSettling = false
        DebugLog.shared.log("EQ mode settled (curve \(presetRead ? "read" : "missing"), "
            + "slot \(slotReportSeen ? "reported" : "missing"))")
        if presetRead {
            restoreIfNeeded()
        } else {
            transportSend(.reqEqPreset, [eqGroup.requestMask])
        }
        requestNames()
    }

    private func endSettling() {
        settleTask?.cancel()
        settleTask = nil
        if groupSettling { groupSettling = false }
    }

    private var editSerial = 0
    private var askedCurves: [(serial: Int, at: Date)] = []
    private static let curveAnswerWait: TimeInterval = 3

    private func forgetStaleRequests() {
        let cutoff = Date().addingTimeInterval(-Self.curveAnswerWait)
        askedCurves.removeAll { $0.at < cutoff }
    }

    private func noteCurveAsked() {
        forgetStaleRequests()
        askedCurves.append((editSerial, Date()))
    }

    private func answersBeforeTheLastEdit() -> Bool {
        forgetStaleRequests()
        guard !askedCurves.isEmpty, askedCurves.removeFirst().serial < editSerial else { return false }
        if askedCurves.isEmpty { transportSend(.reqEqPreset, [eqGroup.requestMask]) }
        return true
    }

    private func dropWaitingEqSends() {
        #if DEBUG
        trace("drop")
        debugDrop?()
        #endif
        hid.dropWaitingEq()
        ble.dropWaitingEq()
    }

    func flushPendingEqSends() {
        #if DEBUG
        trace("flush")
        #endif
        switch link {
        case .usb: hid.flushPending()
        case .bluetooth: ble.flushPending()
        case .none: break
        }
    }

    func flushEqSendsBlocking(timeout: TimeInterval = 0.75) {
        #if DEBUG
        trace("flushBlocking")
        #endif
        switch link {
        case .usb: hid.flushPendingAndWait(timeout: timeout)
        case .bluetooth: ble.flushPending()
        case .none: break
        }
    }

    #if DEBUG
    private(set) var sendTrace: [String] = []
    var debugWire: ((QxCmd, [UInt8]) -> Void)?
    var debugDrop: (() -> Void)?
    private static let sendTraceDepth = 64
    private func trace(_ entry: String) {
        sendTrace.append(entry)
        if sendTrace.count > Self.sendTraceDepth { sendTrace.removeFirst() }
    }
    func clearSendTrace() { sendTrace.removeAll() }
    #endif

    private let batteryAlerts = BatteryAlerts()

    let batteryLog = BatteryLog()

    private var eqSnapshots: EqSnapshotStore
    private let eqSnapshotURL: URL

    init(eqSnapshotURL: URL = EqSnapshotFile.url) {
        self.eqSnapshotURL = eqSnapshotURL
        eqSnapshots = EqSnapshotFile.load(from: eqSnapshotURL)
    }

    private var eqSnapshot: EqSnapshot? { eqSnapshots[eqGroup.rawValue] }

    private var deviceIdentity: String? {
        switch link {
        case .bluetooth: return ble.pinnedIdentity.map { "ble:" + $0 }
        case .usb:
            if case .connected(let name) = connection {
                return "usb:" + A2dpGuard.deviceBaseName(name)
            }
            return nil
        default: return nil
        }
    }

    private static func canonicalIdentity(_ identity: String) -> String {
        guard identity.hasPrefix("usb:") else { return identity }
        return "usb:" + A2dpGuard.deviceBaseName(String(identity.dropFirst(4)))
    }

    struct EqEdit {
        var bands: [QxEqBandValue]
        var preGain: Double
        var mutedBands: [Int: QxFilter]
        var enabled: Bool
        var activePreset: Int?
        var slotEdited: Bool
        var sourceSlot: Int?
        var sourceName: String?
        var requested: ParametricEQFile?
        var sourceCurve: [QxEqBandValue]?
        var sourcePreGain: Double?
        var label: String
    }

    @Published private(set) var undoStack: [EqEdit] = []
    @Published private(set) var redoStack: [EqEdit] = []
    private static let undoDepth = 40
    private var suppressUndo = false
    private var lastEditLabel = ""
    private var lastEditAt = Date.distantPast
    private var undoHeldSince: Date?
    private static let undoBurst: TimeInterval = 0.7

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var undoLabel: String? { undoStack.last?.label }
    var redoLabel: String? { redoStack.last?.label }

    private var currentEqEdit: EqEdit {
        EqEdit(bands: userBands, preGain: userPreGain, mutedBands: mutedBands,
               enabled: eqEnabled, activePreset: activePreset, slotEdited: slotEdited,
               sourceSlot: sourceSlot,
               sourceName: eqSourceName, requested: requestedCorrection,
               sourceCurve: sourceCurve, sourcePreGain: sourcePreGain, label: "")
    }

    private func checkpoint(_ label: String, discrete: Bool = false) {
        guard !suppressUndo else { return }
        defer { noteUserEdit() }
        let now = Date()
        let held = undoHeldSince.map { lastEditAt >= $0.addingTimeInterval(-Self.undoBurst) } ?? false
        let continuing = !discrete && label == lastEditLabel
            && (held || now.timeIntervalSince(lastEditAt) < Self.undoBurst)
        lastEditLabel = label
        lastEditAt = now
        guard !continuing else { return }

        var entry = currentEqEdit
        entry.label = label
        if let top = undoStack.last,
           top.bands == entry.bands, top.preGain == entry.preGain,
           top.mutedBands == entry.mutedBands, top.enabled == entry.enabled { return }
        undoStack.append(entry)
        if undoStack.count > Self.undoDepth { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    func beginUndoStep(_ label: String) { checkpoint(label, discrete: true) }

    func holdUndoStep(_ held: Bool) {
        if held {
            if undoHeldSince == nil { undoHeldSince = Date() }
        } else if undoHeldSince != nil {
            undoHeldSince = nil
            lastEditLabel = ""
        }
    }

    private func noteUserEdit() {
        guard !byEarSessionActive else { return }
        slotEdited = true
        if deviceSlotCustom, activePreset != nil { activePreset = nil }
    }

    private func forgetSlotHistory() {
        slotEdited = false
        wroteOnOurOwn = false
        deviceSlotCustom = false
        awaitedSlots = []
        sourceSlot = nil
        foreignSlot = nil
        pendingLoads = []
        stopCleaning()
        curveWrittenAt = .distantPast
        loadLanded = false
        loadWait?.cancel()
        loadWait = nil
        forgetLoadDoubt()
        namedSlot = nil
        unanswered = nil
        trailingRefresh?.cancel()
        trailingRefresh = nil
    }

    private func awaitSlotEcho(_ slot: Int, marks: Bool) {
        let now = Date()
        awaitedSlots.removeAll { $0.until < now }
        awaitedSlots.append((slot, now.addingTimeInterval(Self.slotEchoWait), marks))
    }

    func undoEqEdit() { step(from: &undoStack, to: &redoStack) }
    func redoEqEdit() { step(from: &redoStack, to: &undoStack) }

    private func step(from source: inout [EqEdit], to destination: inout [EqEdit]) {
        guard canWriteEq, !byEarSessionActive, var entry = source.popLast() else { return }
        onUserPick?()
        lastImportSummary = nil
        var here = currentEqEdit
        here.label = entry.label
        destination.append(here)
        if destination.count > Self.undoDepth { destination.removeFirst() }

        suppressUndo = true
        defer { suppressUndo = false; lastEditLabel = ""; lastEditAt = .distantPast }
        slotEdited = entry.slotEdited
        sourceSlot = entry.sourceSlot
        activePreset = slotEdited && deviceSlotCustom ? nil : entry.activePreset
        eqSourceName = entry.sourceName
        requestedCorrection = entry.requested
        sourceCurve = entry.sourceCurve
        sourcePreGain = entry.sourcePreGain
        mutedBands = entry.mutedBands
        if eqEnabled != entry.enabled {
            setEqEnabled(entry.enabled, persistToFlash: false)
        }
        inPreGainOrder(entry.preGain) {
            setPreGain(entry.preGain, persistToFlash: false)
        } bands: {
            let writes = entry.bands.enumerated().filter { i, band in
                i < bandCount && bands.indices.contains(i) && bands[i] != band
            }
            for (i, band) in cutsFirst(writes.map { ($0.offset, $0.element) }) {
                updateBand(i, band, persistToFlash: false)
            }
        }
        mutedBands = entry.mutedBands
        requestSave()
        entry.label = ""
        onBaseEvent?(.undoRedo)
    }

    private func reclaimMutedBands() {
        guard mutedBands.isEmpty, let snap = eqSnapshot, !snap.mutedBands.isEmpty
        else { return }
        let usable = snap.mutedBands.filter { index, shape in
            shape != .bypass && bands.indices.contains(index)
                && bands[index].filter == .bypass
        }
        guard !usable.isEmpty else { return }
        mutedBands = usable
        DebugLog.shared.log("reclaimed \(usable.count) muted band(s) from the last session")
    }
    private var slotEdited = false
    private var wroteOnOurOwn = false
    private var deviceSlotCustom = false
    private var awaitedSlots: [(slot: Int, until: Date, marks: Bool)] = []
    private var trailingRefresh: Task<Void, Never>?
    private var foreignSlot: Int?

    private struct PendingLoad {
        var slot: Int
        var automatic: Bool
        var before: BeforeLoad
        var again = false
    }

    private struct BeforeLoad {
        var edit: EqEdit
        var undo: [EqEdit]
        var redo: [EqEdit]
        var wroteOnOurOwn: Bool
        var deviceSlotCustom: Bool
        var restoreOpen: Bool
        var bands: [QxEqBandValue]
        var preGain: Double
    }

    private var pendingLoads: [PendingLoad] = []
    private var loadLanded = false
    private var landedAutomatically = false
    private var loadWait: Task<Void, Never>?
    private var loadDoubt = LoadDoubt.none
    private var loadRecheck: Task<Void, Never>?
    private var namedSlot: Int?
    private var unanswered: (slot: Int, automatic: Bool, serial: Int)?
    private var readingAskedConfig = false
    var loadRecheckWait: TimeInterval = 0.3

    private enum LoadDoubt { case none, waiting, asked }

    static let unansweredText = "The 5K did not answer."
    var loadPending: Bool { !pendingLoads.isEmpty || cleaningSlot != nil }
    private var cleaningSlot: Int?
    private var cleaningTask: Task<Void, Never>?
    private var curveWrittenAt = Date.distantPast
    private static let recentWrite: TimeInterval = 1
    var slotQuiet: TimeInterval = 0.25
    private static let slotEchoWait: TimeInterval = 2
    private var snapshotWork: DispatchWorkItem?
    private var saveAllWork: DispatchWorkItem?
    private var restoreDecidedGroups: Set<UInt8> = []
    private var presetRead = false
    @Published private(set) var sawEqMode = false
    private var volumeKnown = false
    private var slotReportSeen = false
    private var slotWaitExpired = false
    private var slotWaitTask: Task<Void, Never>?
    var slotReportWait: TimeInterval = 2
    private var eqSourceName: String?
    private var sourceCurve: [QxEqBandValue]?
    private var sourcePreGain: Double?

    var curveMatchesSource: Bool { matchesSource(bands: bands, preGain: preGain) }

    var userCurveMatchesSource: Bool { matchesSource(bands: userBands, preGain: userPreGain) }

    private func matchesSource(bands: [QxEqBandValue], preGain: Double) -> Bool {
        guard let curve = sourceCurve, let gain = sourcePreGain,
              curve.count == bands.count, abs(gain - preGain) < 0.06 else { return false }
        for (a, b) in zip(curve, bands) {
            if a.filter != b.filter || a.freq != b.freq { return false }
            if abs(a.gain - b.gain) > 0.06 || abs(a.q - b.q) > 0.02 { return false }
        }
        return true
    }
    private var packetLogWindow = Date.distantPast
    private var packetsLoggedThisSecond = 0
    private var suppressedPackets = 0
    private var lastImplausibleDump = Date.distantPast
    private var lastStateLogLine = ""

    private func eqEdited(persistToFlash: Bool = true) {
        snapshotWork?.cancel()
        let snap = DispatchWorkItem { [weak self] in self?.snapshotNow() }
        snapshotWork = snap
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: snap)

        guard persistToFlash else { return }
        requestSave()
    }

    private func requestSave() {
        guard !byEarSessionActive, mutedBands.isEmpty else {
            saveAllWork?.cancel()
            saveAllWork = nil
            saveWasPending = true
            return
        }
        armSaveAll()
    }

    private func releaseParkedSave() {
        guard saveWasPending, !byEarSessionActive, mutedBands.isEmpty else { return }
        saveWasPending = false
        armSaveAll()
    }

    private func armSaveAll() {
        saveAllWork?.cancel()
        let persist = DispatchWorkItem { [weak self] in
            guard let self, self.canWrite else { return }
            self.saveAllWork = nil
            if self.eqSettling || (self.loadPending && self.baseProvider?() != nil) {
                self.armSaveAll()
                return
            }
            guard self.mutedBands.isEmpty, !self.byEarSessionActive else {
                self.saveWasPending = true
                return
            }
            DebugLog.shared.log("asking the device to persist settings")
            self.commitToFlash { self.transportSend(.saveAll) }
        }
        saveAllWork = persist
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: persist)
    }

    @discardableResult
    private func commitToFlash(_ send: () -> Void) -> Bool {
        flushPendingEqSends()
        let held = mutedBands
        holdingMutes = true
        defer { holdingMutes = false }
        let following = baseProvider?()
        if following != nil, loadPending { return false }
        if let base = following {
            writeFollowed(bands: base.bands, preGain: base.preGain)
            let restored = Self.sameQuantized(bands, base.bands)
                && abs(ReferenceFollower.quantized(preGain) - ReferenceFollower.quantized(base.preGain)) < 0.05
            guard restored else {
                DebugLog.shared.log("flash save skipped: could not put the base EQ back first")
                return false
            }
            flushPendingEqSends()
        }
        if !held.isEmpty {
            for (index, shape) in held where bands.indices.contains(index) && bands[index].filter == .bypass {
                var real = bands[index]
                real.filter = shape
                updateBand(index, real, persistToFlash: false, recordUndo: false)
            }
            flushPendingEqSends()
        }
        send()
        if !held.isEmpty {
            for (index, shape) in held where bands.indices.contains(index) && bands[index].filter == shape {
                var silent = bands[index]
                silent.filter = .bypass
                updateBand(index, silent, persistToFlash: false, recordUndo: false)
                if bands[index].filter == .bypass { mutedBands[index] = shape }
            }
            flushPendingEqSends()
        }
        if following != nil { onFlashCommitted?() }
        return true
    }

    func flushSaveForQuit() {
        let armed = saveAllWork.map { !$0.isCancelled } ?? false
        guard armed || saveWasPending, canWriteEq, !byEarSessionActive else { return }
        saveAllWork?.cancel()
        saveAllWork = nil
        saveWasPending = false
        commitToFlash { transportSend(.saveAll) }
        flushEqSendsBlocking()
        if link == .bluetooth {
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
    }

    func commitPendingSave() -> Bool {
        guard let work = saveAllWork, !work.isCancelled, canWrite,
              mutedBands.isEmpty, !byEarSessionActive else { return true }
        work.cancel()
        saveAllWork = nil
        flushPendingEqSends()
        DebugLog.shared.log("asking the device to persist settings before following")
        transportSend(.saveAll)
        return true
    }

    func announce(_ note: String) {
        lastImportSummary = lastImportSummary.map { $0 + " \u{00B7} " + note } ?? note
    }

    nonisolated static func sameQuantized(_ a: [QxEqBandValue], _ b: [QxEqBandValue]) -> Bool {
        ReferenceFollower.sameQuantized(a, b)
    }

    private func cutsFirst(_ writes: [(Int, QxEqBandValue)]) -> [(Int, QxEqBandValue)] {
        func level(_ band: QxEqBandValue) -> Double { band.filter.hasGain ? band.gain : 0 }
        func rise(_ write: (Int, QxEqBandValue)) -> Double {
            bands.indices.contains(write.0) ? level(write.1) - level(bands[write.0]) : 0
        }
        return writes.sorted { rise($0) < rise($1) }
    }

    private func inPreGainOrder(_ wanted: Double, setting set: () -> Void, bands write: () -> Void) {
        let target = EQHeadroom.clamp(wanted)
        let lowers = target < preGain
        if target != preGain { flushPendingEqSends() }
        if lowers { set() }
        write()
        if !lowers { set() }
    }

    @discardableResult
    func writeFollowed(bands target: [QxEqBandValue], preGain: Double,
                       persistToFlash: Bool = false, recordUndo: Bool = false) -> Int {
        guard canWriteEq, target.count == bands.count else { return 0 }
        let wantPre = EQHeadroom.clamp(ReferenceFollower.quantized(preGain))
        var changed: [(Int, QxEqBandValue)] = []
        for i in target.indices where i < bandCount {
            var want = target[i]
            want.gain = min(max(ReferenceFollower.quantized(want.gain), -12), 12)
            var have = bands[i]
            have.gain = ReferenceFollower.quantized(have.gain)
            if want != have { changed.append((i, want)) }
        }
        let preFirst = wantPre < self.preGain
        if preFirst {
            setPreGain(wantPre, persistToFlash: persistToFlash, recordUndo: recordUndo)
        }
        for (i, want) in cutsFirst(changed) {
            updateBand(i, want, persistToFlash: persistToFlash, recordUndo: recordUndo)
        }
        if !preFirst {
            setPreGain(wantPre, persistToFlash: persistToFlash, recordUndo: recordUndo)
        }
        return changed.count
    }

    @discardableResult
    func keepFollowed(base: (bands: [QxEqBandValue], preGain: Double),
                      followed: (bands: [QxEqBandValue], preGain: Double),
                      undoLabel: String) -> Bool {
        guard canWriteEq else { return false }
        writeFollowed(bands: base.bands, preGain: base.preGain)
        checkpoint(undoLabel, discrete: true)
        writeFollowed(bands: followed.bands, preGain: followed.preGain, persistToFlash: true)
        return true
    }

    #if DEBUG
    func debugFireFlashSave() {
        saveAllWork?.cancel()
        saveAllWork = nil
        commitToFlash { transportSend(.saveAll) }
    }
    #endif

    private func eqObserved() {
        snapshotWork?.cancel()
        let snap = DispatchWorkItem { [weak self] in self?.snapshotNow() }
        snapshotWork = snap
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: snap)
    }

    private func flushPendingSnapshot() {
        guard let work = snapshotWork, !work.isCancelled else { return }
        work.cancel()
        snapshotWork = nil
        snapshotNow()
    }

    func flushEqSnapshot() {
        snapshotWork?.cancel()
        snapshotNow()
    }

    private func snapshotNow() {
        guard presetRead, !loadPending, case .connected = connection else { return }
        let live = baseProvider?()
        let held = sessionBase
        let identity = deviceIdentity
        let bluetooth = identity.flatMap { EqSnapshot.isBluetooth($0) ? $0 : nil } ?? eqSnapshot?.knownBluetooth
        let snap = EqSnapshot(groupRaw: eqGroup.rawValue,
                              bands: held?.bands ?? live?.bands ?? bands,
                              preGain: held?.preGain ?? live?.preGain ?? preGain,
                              enabled: held?.enabled ?? eqEnabled,
                              name: eqSourceName, mutedBands: held?.muted ?? mutedBands,
                              deviceIdentity: identity, bluetoothIdentity: bluetooth,
                              activePreset: slotReportSeen ? activePreset ?? sourceSlot
                                                           : eqSnapshot?.activePreset,
                              slotIntact: slotReportSeen ? activePreset != nil : eqSnapshot?.slotIntact)
        guard snap != eqSnapshot else { return }
        eqSnapshots.set(snap)
        EqSnapshotFile.save(eqSnapshots, to: eqSnapshotURL)
    }

    @discardableResult
    private func restoreIfNeeded(readBackUnreadable: Bool = false) -> Bool {
        guard !restoreDecidedGroups.contains(eqGroup.rawValue),
              presetRead || readBackUnreadable,
              compatibility.canWrite, !deviceSilent, !eqSettling else { return false }
        if eqSnapshot == nil, !eqSnapshots.isEmpty, !sawEqMode {
            return false
        }
        if !slotReportSeen, !slotWaitExpired, !readBackUnreadable, eqSnapshot != nil {
            awaitSlotReport()
            return false
        }
        restoreDecidedGroups.insert(eqGroup.rawValue)
        if let snap = eqSnapshots[eqGroup.rawValue],
           !snap.isFrom(deviceIdentity, remembered: ble.pinnedIdentity.map { "ble:" + $0 },
                        canonical: Self.canonicalIdentity) {
            DebugLog.shared.log("not restoring: that curve was saved from a different device")
            return false
        }
        if activePreset == nil, presetRead, let snap = eqSnapshot, snap.bands.count == bandCount,
           snap.matches(bands: bands, preGain: preGain) {
            sourceSlot = snap.activePreset
            markSlotAgain(snap)
        }
        guard let snap = eqSnapshot,
              snap.bands.count == bandCount,
              readBackUnreadable || !snap.matches(bands: bands, preGain: preGain)
        else { return false }
        if let saved = snap.activePreset, let now = activePreset, saved != now {
            DebugLog.shared.log("not restoring: the device is on slot \(now + 1) now, "
                + "the saved curve was on slot \(saved + 1)")
            return false
        }
        DebugLog.shared.log("device EQ differs from last seen — restoring")
        if !readBackUnreadable { checkpoint("restore last EQ", discrete: true) }
        suppressUndo = true
        defer { suppressUndo = false }
        transportSend(.setEqType, [eqGroup.rawValue, 1])
        inPreGainOrder(snap.preGain) {
            setPreGain(snap.preGain, persistToFlash: false, force: readBackUnreadable)
        } bands: {
            for (i, band) in cutsFirst(snap.bands.enumerated().map { ($0.offset, $0.element) }) {
                updateBand(i, band, persistToFlash: false, force: readBackUnreadable)
            }
        }
        if eqEnabled != snap.enabled { setEqEnabled(snap.enabled, persistToFlash: false) }
        sourceSlot = snap.activePreset
        markSlotAgain(snap)
        lastImportSummary = "Restored your last EQ"
            + (snap.name.map { ": \($0)" } ?? "")
        onBaseEvent?(.restore)
        return true
    }

    private func markSlotAgain(_ snap: EqSnapshot) {
        guard snap.slotIntact == true, activePreset == nil, let slot = snap.activePreset else { return }
        activePreset = slot
        slotEdited = false
        deviceSlotCustom = true
        wroteOnOurOwn = true
    }

    private func awaitSlotReport() {
        guard slotWaitTask == nil else { return }
        let generation = handshakeGeneration
        let group = eqGroup
        slotWaitTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(self?.slotReportWait ?? 0))
            guard let self, !Task.isCancelled, generation == self.handshakeGeneration,
                  group == self.eqGroup else { return }
            self.slotWaitTask = nil
            self.slotWaitExpired = true
            self.restoreIfNeeded()
        }
    }

    private var assembler = QxPresetAssembler()
    private var state = QxDeviceState()
    private var requestedNames = false
    private var handshakeAttempt = 0
    private var handshakeGeneration = 0

    private func installTransportHandlers() {
        hid.onDeviceConnected = { [weak self] name in
            Task { @MainActor in
                guard let self else { return }
                self.flushPendingSnapshot()
                self.usbWired = true
                self.link = .usb
                self.ble.setScanSuspended(true)
                self.ble.clearPending()
                self.deviceConnected(name)
            }
        }
        hid.onDeviceRemoved = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.usbWired = false
                self.ble.setScanSuspended(false)
                guard self.link == .usb else { return }
                self.flushPendingSnapshot()
                self.link = .none
                self.connection = .disconnected
                self.resetDeviceState()
                if self.ble.isConnected { self.adoptBluetooth() }
            }
        }
        hid.onLinkUnusable = { [weak self] in
            Task { @MainActor in
                guard let self, self.link == .usb else { return }
                DebugLog.shared.log("USB stopped accepting reports — releasing the link")
                self.ble.setScanSuspended(false)
                self.flushPendingSnapshot()
                self.link = .none
                self.connection = .disconnected
                self.resetDeviceState()
                if self.ble.isConnected { self.adoptBluetooth() }
            }
        }
        hid.onInputReport = { [weak self] _, bytes in
            Task { @MainActor in
                guard let self, self.link == .usb else { return }
                self.handlePacket(bytes)
            }
        }

        ble.onConnected = { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.refreshBluetoothPinState()
                guard self.link != .usb else { return }
                self.flushPendingSnapshot()
                self.adoptBluetooth()
            }
        }
        ble.onDisconnected = { [weak self] in
            Task { @MainActor in
                guard let self, self.link == .bluetooth else { return }
                self.flushPendingSnapshot()
                self.link = .none
                self.connection = .disconnected
                self.resetDeviceState()
            }
        }
        ble.onPacket = { [weak self] bytes in
            Task { @MainActor in
                guard let self, self.link == .bluetooth else { return }
                self.handlePacket(bytes)
            }
        }
    }

    func start() {
        installTransportHandlers()
        hid.start()
        ble.start()
        hasPinnedBluetoothDevice = ble.hasPinnedDevice
    }

    #if DEBUG
    func previewSilent() { deviceSilent = true }
    func previewControlAsleep() { controlAsleep = true }
    func previewEmptyBank() {
        presetNames = [:]
        activePreset = nil
        slotReportSeen = true
    }
    func debugInstallHandlers() { installTransportHandlers() }
    func debugIngest(_ bytes: [UInt8]) { handlePacket(bytes) }
    func debugFireUSBAttached(_ name: String) { hid.onDeviceConnected?(name) }
    func debugFireUSBDetached() { hid.onDeviceRemoved?() }
    func debugFireUSBUnusable() { hid.onLinkUnusable?() }
    func debugFireBluetoothConnected() { ble.onConnected?("Qudelix-5K") }
    func debugFireBluetoothDisconnected() { ble.onDisconnected?() }
    var debugFlashSavePending: Bool { saveAllWork.map { !$0.isCancelled } ?? false }
    #endif

    private func resetDeviceState() {
        saveWasPending = false
        endEqSession(observe: false)
        onBaseEvent?(.reset)
        snapshotWork?.cancel()
        saveAllWork?.cancel()
        undoStack.removeAll()
        redoStack.removeAll()
        undoHeldSince = nil
        compatibility = .checking
        receivingReports = false
        lastPacketAt = .distantPast
        flatCheck = nil
        forgetSilence()
        endSettling()
        firmwareVersion = nil
        batteryLog.recordGap()
        batteryPercent = nil
        charging = false
        chargerConnected = false
        batteryLow = false
        chargerState = nil
        dacState = nil
        chargerEnabled = nil
        batteryCare = nil
        sampleRate = nil
        inputSource = nil
        activeCall = nil
        codecLabel = nil
        outputHighGain = nil
        muted = false
        activePreset = nil
        presetNames = [:]
        usbFsMode = nil
        lastImportSummary = nil
        requestedNames = false
        pendingGroup = nil
        pendingEqMode = nil
        restoreDecidedGroups = []
        presetRead = false
        if sawEqMode { sawEqMode = false }
        slotReportSeen = false
        slotWaitExpired = false
        slotWaitTask?.cancel()
        slotWaitTask = nil
        forgetSlotHistory()
        eqSourceName = nil
        sourceCurve = nil
        sourcePreGain = nil
        lastImportSummary = nil
        requestedCorrection = nil
        batteryAlerts.connectionReset()
        state = QxDeviceState()

        volumeDb = -30
        volumeKnown = false
        volumeMax = 0
        trimLeftDb = 0
        trimRightDb = 0
        volumeLimitDb = 0
        volumeFieldEditUntil = .distantPast
        levelEditUntil = .distantPast
        lastPresetRefresh = .distantPast
        eqEnableEditUntil = .distantPast
        dacFilterType = nil
        dacFilterEditUntil = .distantPast
        crossfeedLevel = nil
        eqGroup = .user
        assembler.group = .user
        assembler.reset()
        askedCurves = []
        lastGroupSwitch = .distantPast
        bands = QxEq.defaultFreqs.map { QxEqBandValue(filter: .peak, freq: $0, gain: 0, q: 1.0) }
        preGain = 0
        eqEnabled = true
        mutedBands = [:]
    }

    @Published private(set) var hasPinnedBluetoothDevice = false

    func refreshBluetoothPinState() {
        let pinned = ble.hasPinnedDevice
        if hasPinnedBluetoothDevice != pinned { hasPinnedBluetoothDevice = pinned }
    }

    @Published private(set) var controlAsleep = false
    private var playsOverBluetooth = false
    private var asleepTask: Task<Void, Never>?
    var controlGrace: TimeInterval = 15
    private var outputsFollower: AnyCancellable?

    func followOutputs(_ devices: Published<[AudioOutput]>.Publisher) {
        outputsFollower = devices.sink { [weak self] list in
            let own = StageState.qudelixOutput(in: list.filter(\.isBluetooth))?.uid
            self?.ble.setOtherSound(list.contains { $0.isBluetooth && $0.uid != own })
            self?.setPlaysOverBluetooth(StageState.qudelixOutput(in: list.filter(\.isBluetooth)) != nil)
        }
    }

    func setPlaysOverBluetooth(_ plays: Bool) {
        guard plays != playsOverBluetooth else { return }
        playsOverBluetooth = plays
        ble.setPlaysHere(plays)
        judgeControlLink()
    }

    private func judgeControlLink() {
        asleepTask?.cancel()
        asleepTask = nil
        guard playsOverBluetooth, link == .none else {
            if controlAsleep { controlAsleep = false }
            return
        }
        guard !controlAsleep else { return }
        asleepTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(self?.controlGrace ?? 0))
            guard let self, !Task.isCancelled, self.playsOverBluetooth, self.link == .none else { return }
            self.controlAsleep = true
        }
    }

    func forgetBluetoothDevice() {
        ble.forgetPinnedDevice()
        hasPinnedBluetoothDevice = ble.hasPinnedDevice
        if link == .bluetooth {
            flushPendingSnapshot()
            link = .none
            connection = .disconnected
            resetDeviceState()
        }
        ble.disconnectAndRescan()
    }

    private func adoptBluetooth() {
        link = .bluetooth
        hasPinnedBluetoothDevice = ble.hasPinnedDevice
        DebugLog.shared.log("link → bluetooth (vendor \(ble.vendor.label))")
        deviceConnected("Qudelix 5K")
    }

    private func deviceConnected(_ name: String) {
        connection = .connected(name: name)
        handshakeAttempt = 0
        handshakeGeneration += 1
        resetDeviceState()
        let generation = handshakeGeneration
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard let self, generation == self.handshakeGeneration,
                  case .connected = self.connection else { return }
            self.sendHandshake()
        }
    }

    private func sendHandshake() {
        handshakeAttempt += 1
        let generation = handshakeGeneration
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, generation == self.handshakeGeneration,
                  !self.receivingReports, self.handshakeAttempt < 3,
                  case .connected = self.connection else { return }
            DebugLog.shared.log("no response — retrying handshake (\(self.handshakeAttempt + 1))")
            self.sendHandshake()
        }

        transportSend(.reqInitData, QxInit.requestPayload)
        transportSend(.reqDevConfig, [QxConfigMask.sys | QxConfigMask.playTime
                                 | QxConfigMask.dac | QxConfigMask.mic | QxConfigMask.batt])
        transportSend(.reqDevConfig, [0xC0])
        transportSend(.reqDevStatus, [QxStatusMask.audio | QxStatusMask.power
                                 | QxStatusMask.conn | QxStatusMask.vol])
        transportSend(.reqEqPreset, [eqGroup.requestMask])
    }

    private func handlePacket(_ bytes: [UInt8]) {
        guard bytes.count >= 3 else { return }
        guard let (cmdId, data) = QxPacket.parseRx(bytes) else { return }
        if !receivingReports { receivingReports = true }
        lastPacketAt = Date()
        let back = deviceSilent
        if back { forgetSilence() }
        dispatch(cmdId, data)
        if back {
            DebugLog.shared.log("the 5K answers again \u{2014} reading its state")
            handshakeAttempt = 0
            sendHandshake()
        }
    }

    private func dispatch(_ cmdId: UInt16, _ data: [UInt8]) {
        if packetLogWindow.timeIntervalSinceNow < -1 {
            if suppressedPackets > 0 {
                DebugLog.shared.log("… \(suppressedPackets) further packets not logged")
            }
            packetLogWindow = Date()
            packetsLoggedThisSecond = 0
            suppressedPackets = 0
        }
        if packetsLoggedThisSecond < 40 {
            packetsLoggedThisSecond += 1
            DebugLog.shared.rx(cmdId, data)
        } else {
            suppressedPackets += 1
        }

        switch QxCmd(rawValue: cmdId) {
        case .rspInitData:
            if QxStatusParser.parseInitData(data, into: &state) { applyState() }
        case .rspDevStatus:
            _ = QxStatusParser.parseDevStatus(data, into: &state)
            applyState()
        case .rspDevConfig:
            _ = QxStatusParser.parseDevConfig(data, into: &state)
            readingAskedConfig = true
            applyState()
            readingAskedConfig = false
        case .rspEqPreset, .rspEqPresetL, .rspEqPresetH:
            if assembler.ingest(data) {
                let preset = QxUserEqPreset.decode(assembler.buffer, group: eqGroup)
                let raw = assembler.buffer
                assembler.reset()
                if !answersBeforeTheLastEdit() { applyPreset(preset, raw: raw) }
            }
        case .rspEqPresetName:
            parsePresetName(data)
        case .notification:
            parseNotification(data)
        default:
            break
        }
    }

    private func parseNotification(_ data: [UInt8]) {
        guard data.count >= 2 else { return }
        if data[0] >= 128 {
            let group = data[1]
        guard group == eqGroup.rawValue else { return }
            switch data[0] {
            case 129:
                guard let slot = QxPacket.notifiedValue(data).map(QxSlot.index) else { break }
                if cleaningSlot != nil {
                    if slot != 255 { setActivePreset(slot) }
                } else if loadPending {
                    if reloadOvertaken(by: slot) { setActivePreset(slot) } else { slotNamed(slot) }
                } else {
                    setActivePreset(slot)
                }
            case 130:
                if let value = QxPacket.notifiedValue(data), Date() >= eqEnableEditUntil,
                   eqEnabled != (value != 0) {
                    eqEnabled = value != 0
                }
            default: break
            }
        } else {
            let flags = data[1]
            var off = 2
            if flags & QxNotifyMask.status != 0 {
                off += QxStatusParser.parseDevStatus(data.tail(from: off), into: &state)
            }
            if flags & QxNotifyMask.config != 0 {
                _ = QxStatusParser.parseDevConfig(data.tail(from: off), into: &state)
            }
            applyState()
        }
    }

    private func parsePresetName(_ data: [UInt8]) {
        guard data.count >= 3, data[0] == eqGroup.rawValue else { return }
        let idx = Int(data[1])
        guard (0..<Self.presetCount).contains(idx) else { return }
        let end = min(Int(data[2]), data.count)
        guard end > 3 else {
            if presetNames[idx] != nil { presetNames[idx] = nil }
            return
        }
        let nameBytes = data[3..<end].prefix { $0 != 0 }
        guard let raw = QxPacket.wholeText(Array(nameBytes)) else { return }
        let name = Self.displayName(raw)
        let stored = name.isEmpty ? nil : name
        if presetNames[idx] != stored { presetNames[idx] = stored }
    }

    private func evaluateCompatibility() {
        if let format = state.initFormat, format != 3 {
            setCompatibility(.unsupported(
                title: "This firmware reports an unknown data format",
                detail: "The 5K answered in a format this app does not understand, "
                      + "so nothing will be written. Update with the official app, then reconnect."))
            return
        }
        guard state.deviceId != 0, let major = state.fwMajor else { return }

        if state.deviceId != QxDeviceModel.qudelix5K {
            let known = QxDeviceModel.name(for: state.deviceId)
            setCompatibility(.unsupported(
                title: "\(known) isn't supported",
                detail: "This app implements the original Qudelix 5K protocol. "
                      + "\(known) uses a different EQ command set, so nothing will be written."))
            return
        }
        if major < 2 {
            setCompatibility(.unsupported(
                title: "Firmware \(state.fwVersion ?? "?") is too old",
                detail: "Update the 5K with the official Qudelix app, then reconnect."))
            return
        }
        if major == 2 {
            setCompatibility(.unsupported(
                title: "Firmware \(state.fwVersion ?? "2.x") uses a different protocol",
                detail: "Qudelix changed the EQ command format in firmware 3. "
                      + "Update with the official app, then reconnect."))
            return
        }
        setCompatibility(.ok)
    }

    private func setCompatibility(_ value: Compatibility) {
        if compatibility != value { compatibility = value }
    }

    private func applyState() {
        evaluateCompatibility()
        if compatibility.canWrite { restoreIfNeeded() }
        if let mode = state.eqMode {
            let live = sawEqMode
            if !sawEqMode { sawEqMode = true }
            setEqGroup(mode == 1 ? .b20 : .user, live: live)
            state.eqMode = nil
        }
        if let fw = state.fwVersion, fw != firmwareVersion { firmwareVersion = fw }
        if let b = state.batteryPercent, b != batteryPercent { batteryPercent = b }
        if charging != state.charging { charging = state.charging }
        if chargerConnected != state.chargerConnected {
            chargerConnected = state.chargerConnected
        }
        if let low = state.batteryLow, low != batteryLow { batteryLow = low }
        if let cs = state.chargerState, cs != chargerState { chargerState = cs }
        if let ds = state.dacState, ds != dacState { dacState = ds }
        if let ce = state.chargerEnabled, ce != chargerEnabled { chargerEnabled = ce }
        if let bc = state.batteryCare, bc != batteryCare { batteryCare = bc }
        batteryAlerts.update(batteryPercent: batteryPercent, charging: charging,
                             deviceSaysLow: batteryLow ?? false)
        if let b = batteryPercent { batteryLog.record(percent: b, charging: charging, pluggedIn: chargerConnected) }
        if let sr = state.sampleRateLabel, sr != sampleRate { sampleRate = sr }
        if let src = state.inputSourceLabel, src != inputSource { inputSource = src }
        if let call = state.activeCall, call != activeCall { activeCall = call }
        let codec = link == .bluetooth ? state.codecLabel : nil
        if codec != codecLabel { codecLabel = codec }
        if let gain = state.outputHighGain, gain != outputHighGain {
            outputHighGain = gain
        }
        if let m = state.usbMute, m != muted, Date() >= levelEditUntil { muted = m }
        if let fs = state.usbFsMode, fs != usbFsMode { usbFsMode = fs }
        let eqCfgApplies = state.eqCfgGroup == Int(eqGroup.rawValue)
        if let en = state.eqEnabled, eqCfgApplies, Date() >= eqEnableEditUntil,
           en != eqEnabled {
            eqEnabled = en
        }
        if let idx = state.eqPresetIdx, eqCfgApplies {
            if loadPending {
                answerLoad(idx, asked: readingAskedConfig)
            } else {
                setActivePreset(idx)
            }
        }
        if let f = state.dacFilterType, Date() >= dacFilterEditUntil, f != dacFilterType {
            dacFilterType = f
        }
        if Date() >= volumeFieldEditUntil {
            if let l = state.trimLeftDb, l != trimLeftDb { trimLeftDb = l }
            if let r = state.trimRightDb, r != trimRightDb { trimRightDb = r }
            if let lim = state.volumeLimitDb, lim != volumeLimitDb { volumeLimitDb = lim }
        } else {
            state.volumeLimitDb = volumeLimitDb
        }
        recomputeVolumeMax()
        if let v = state.volumeDb, Date() >= levelEditUntil {
            let level = min(max(v, volumeRange.lowerBound), volumeRange.upperBound)
            if level != volumeDb { volumeDb = level }
            volumeKnown = true
        }

        state.volumeDb = nil
        state.usbMute = nil
        state.eqEnabled = nil
        state.eqPresetIdx = nil
        state.trimLeftDb = nil
        state.trimRightDb = nil

        let compat: String
        switch compatibility {
        case .checking: compat = "checking"
        case .ok: compat = "ok"
        case .unsupported(let t, _): compat = "UNSUPPORTED(\(t))"
        }
        let stateLine = "compat=\(compat) model=\(state.deviceId)"
            + " | fw=\(firmwareVersion ?? "?") batt=\(batteryPercent.map { "\($0)%" } ?? "?")"
            + (batteryLow ? " LOW" : "")
            + " chg=\(chargerConnected ? (charging ? "on" : "idle") : "off")"
            + "/\(chargerState.map(String.init) ?? "?")"
            + " chgEn=\(chargerEnabled.map { $0 ? "1" : "0" } ?? "?")"
            + " care=\(batteryCare.map { $0 ? "1" : "0" } ?? "?")"
            + " dacState=\(dacState.map(String.init) ?? "?")"
            + " vol=\(String(format: "%.1fdB", volumeDb))"
            + " max=\(String(format: "%.0f", volumeMax)) sr=\(sampleRate ?? "?") src=\(inputSource ?? "?")"
            + " eq=\(eqEnabled ? "on" : "off") preset=\(activePreset.map(String.init) ?? "?")"
            + " nameMask=\(String(state.presetNameMask, radix: 2))"
        if stateLine != lastStateLogLine {
            lastStateLogLine = stateLine
            DebugLog.shared.log(stateLine)
        }

        requestNames()
    }

    private func requestNames() {
        guard !requestedNames, pendingGroup == nil, !groupSettling,
              state.eqCfgGroup == Int(eqGroup.rawValue), state.presetNameMask != 0 else { return }
        requestedNames = true
        for i in 0..<Self.presetCount where state.presetNameMask & (1 << i) != 0 {
            transportSend(.reqEqPresetName, [eqGroup.rawValue, UInt8(i)])
        }
    }

    func applyPreset(_ p: QxUserEqPreset, raw: [UInt8] = []) {
        guard p.bands.count == bandCount else { return }
        guard p.looksPlausible else {
            DebugLog.shared.log("preset decode implausible for group \(eqGroup) — ignoring")
            if restoreIfNeeded(readBackUnreadable: true) { presetRead = true }
            if Date().timeIntervalSince(lastImplausibleDump) > 10 {
                lastImplausibleDump = Date()
                let hex = raw.map { String(format: "%02X", $0) }.joined(separator: " ")
                DebugLog.shared.log("raw preset buffer: \(hex)")
                let decoded = p.bands.map { String(format: "f%d g%.1f q%.2f %d",
                                                   $0.freq, $0.gain, $0.q, $0.filter.rawValue) }
                DebugLog.shared.log("decoded: preGain \(p.preGain) | " + decoded.joined(separator: " · "))
            }
            return
        }
        let readBackPreGain = EQHeadroom.clamp(p.preGain)
        let preGainBefore = preGain
        if preGain != readBackPreGain { preGain = readBackPreGain }
        if crossfeedLevel != p.crossfeedLevel { crossfeedLevel = p.crossfeedLevel }
        let readBackBands = p.bands.map { band in
            var v = band
            v.freq = max(20, min(20000, v.freq))
            v.gain = v.gain.isFinite ? max(-12, min(12, v.gain)) : 0
            v.q = v.q.isFinite ? max(0.1, min(10, v.q)) : 1.0
            return v
        }
        if byEarSessionActive, presetRead,
           !Self.sameQuantized(bands, readBackBands) || abs(preGainBefore - readBackPreGain) > 0.05 {
            curveCameFromDevice = true
        }
        if bands != readBackBands { bands = readBackBands }
        let surviving = mutedBands.filter { index, _ in
            bands.indices.contains(index) && bands[index].filter == .bypass
        }
        if surviving != mutedBands { mutedBands = surviving }
        reclaimMutedBands()
        presetRead = true
        warnIfFlat(readBackBands, preGain: readBackPreGain)
        onReadback?(readBackBands, readBackPreGain)
        restoreIfNeeded()
        eqObserved()
    }

    static func flatText(_ slot: Int) -> String {
        "Slot \(slot + 1) loaded, but its curve is flat. Every band on the 5K is at 0 dB. "
            + "If that is not what you saved, apply the preset from Library and save it to this slot again."
    }

    static func isFlat(_ bands: [QxEqBandValue], preGain: Double) -> Bool {
        abs(preGain) < 0.05 && bands.allSatisfy { band in
            band.filter == .bypass || (band.filter.hasGain && abs(band.gain) < 0.05)
        }
    }

    private struct FlatCheck {
        var slot: Int
        var serial: Int
        var until: Date
        var readings = 0
    }

    private var flatCheck: FlatCheck?

    private func warnIfFlat(_ bands: [QxEqBandValue], preGain: Double) {
        guard var check = flatCheck, !loadPending else { return }
        guard check.serial == editSerial, Date() < check.until, sourceSlot == check.slot,
              let name = presetNames[check.slot], !name.lowercased().contains("flat") else {
            flatCheck = nil
            return
        }
        let text = Self.flatText(check.slot)
        if Self.isFlat(bands, preGain: preGain) {
            DebugLog.shared.log("slot \(check.slot + 1) has a name but a flat curve")
            lastImportSummary = text
        } else if lastImportSummary == text {
            lastImportSummary = nil
        }
        check.readings += 1
        flatCheck = check.readings < 2 ? check : nil
    }

    #if DEBUG
    func previewSetLink(_ value: Link) { link = value }

    func applyPreviewGroup(_ group: QxEqGroup) {
        eqGroup = group
        assembler.group = group
    }
    #endif

    private func setActivePreset(_ idx: Int) {
        let alreadyReported = slotReportSeen
        slotReportSeen = true
        if let late = unanswered, late.slot == idx, late.serial == editSerial {
            landLate(idx, automatic: late.automatic)
            return
        }
        defer { restoreIfNeeded() }
        if idx == 255 {
            foreignSlot = nil
            if slotEdited || !wroteOnOurOwn {
                if activePreset != nil { activePreset = nil }
            } else if activePreset != nil {
                deviceSlotCustom = true
            }
            return
        }
        guard (0..<Self.presetCount).contains(idx) else {
            takeForeignSlot(idx, alreadyReported: alreadyReported)
            return
        }
        foreignSlot = nil
        let now = Date()
        if let echo = awaitedSlots.firstIndex(where: { $0.slot == idx && $0.until >= now }) {
            let marks = awaitedSlots.remove(at: echo).marks
            deviceSlotCustom = false
            if marks {
                slotEdited = false
                sourceSlot = idx
                if activePreset != idx { activePreset = idx }
            }
            return
        }
        guard activePreset != idx || deviceSlotCustom || cleaningSlot != nil else { return }
        activePreset = idx
        sourceSlot = idx
        slotEdited = false
        wroteOnOurOwn = false
        deviceSlotCustom = false
        followDeviceSlot(idx, alreadyReported: alreadyReported)
    }

    private func followDeviceSlot(_ idx: Int, alreadyReported: Bool) {
        if alreadyReported { deviceChangedTheCurve() }
        guard alreadyReported, presetRead else { return }
        if cleaningSlot != nil || Date().timeIntervalSince(curveWrittenAt) < Self.recentWrite {
            cleanSlot(idx)
        } else {
            refreshPresetFromDevice()
        }
        onBaseEvent?(.deviceSlot)
    }

    private func cleanSlot(_ idx: Int) {
        dropWaitingEqSends()
        cleaningTask?.cancel()
        cleaningSlot = idx
        let serial = editSerial
        cleaningTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(self?.slotQuiet ?? 0))
            guard let self, !Task.isCancelled else { return }
            self.stopCleaning()
            guard serial == self.editSerial, !self.byEarSessionActive,
                  self.loadPreset(idx, automatic: true, again: true) else {
                self.refreshPresetFromDevice()
                return
            }
            self.curveWrittenAt = .distantPast
            DebugLog.shared.log("slot \(idx + 1) changed while the EQ was being written, loading it again")
        }
    }

    private func stopCleaning() {
        cleaningTask?.cancel()
        cleaningTask = nil
        cleaningSlot = nil
    }

    private func reloadOvertaken(by slot: Int) -> Bool {
        guard let load = pendingLoads.last, load.again, slot != load.slot,
              (0..<Self.presetCount).contains(slot) else { return false }
        forgetLoadDoubt()
        loadWait?.cancel()
        loadWait = nil
        loadLanded = false
        pendingLoads = []
        awaitedSlots.removeAll { $0.slot == load.slot }
        curveWrittenAt = Date()
        return true
    }

    private func deviceChangedTheCurve() {
        if byEarSessionActive { curveCameFromDevice = true }
        unanswered = nil
        lastImportSummary = nil
        onUserPick?()
    }

    private func takeForeignSlot(_ idx: Int, alreadyReported: Bool) {
        guard foreignSlot != idx else { return }
        foreignSlot = idx
        activePreset = nil
        sourceSlot = nil
        slotEdited = false
        wroteOnOurOwn = false
        deviceSlotCustom = false
        followDeviceSlot(idx, alreadyReported: alreadyReported)
    }

    private func answerLoad(_ idx: Int, asked: Bool) {
        guard let load = pendingLoads.first else { return }
        if idx == load.slot || (idx == 255 && slotEdited && namedSlot == load.slot) {
            confirmLoad(at: 0)
        } else if let later = pendingLoads.firstIndex(where: { $0.slot == idx }) {
            confirmLoad(at: later)
        } else if asked {
            switch loadDoubt {
            case .none: askAboutTheLoadAgain()
            case .waiting: break
            case .asked: refuseLoad()
            }
        }
    }

    private func slotNamed(_ slot: Int) {
        guard let at = pendingLoads.firstIndex(where: { $0.slot == slot }) else { return }
        namedSlot = slot
        confirmLoad(at: at)
    }

    private func forgetLoadDoubt() {
        loadRecheck?.cancel()
        loadRecheck = nil
        loadDoubt = .none
    }

    private func askAboutTheLoadAgain() {
        loadDoubt = .waiting
        loadRecheck = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(self?.loadRecheckWait ?? 0))
            guard let self, !Task.isCancelled, self.loadPending else { return }
            self.loadDoubt = .asked
            self.transportSend(.reqDevConfig, [QxConfigMask.sys2 | QxConfigMask.eq])
        }
    }

    private func confirmLoad(at index: Int) {
        forgetLoadDoubt()
        loadLanded = true
        landedAutomatically = pendingLoads[index].automatic
        pendingLoads.removeFirst(index + 1)
        if pendingLoads.isEmpty { settleLoad() }
    }

    private func refuseLoad() {
        forgetLoadDoubt()
        let load = pendingLoads.removeFirst()
        if pendingLoads.isEmpty {
            putBack(load.before)
        } else {
            pendingLoads[0].before = load.before
        }
        awaitedSlots.removeAll { $0.slot == load.slot }
        lastImportSummary = "The 5K did not load slot \(load.slot + 1). Nothing was changed."
        if pendingLoads.isEmpty { settleLoad() }
    }

    private func giveUpOnLoad() {
        guard let first = pendingLoads.first, let last = pendingLoads.last else { return }
        if namedSlot == last.slot,
           !Self.sameQuantized(bands, last.before.bands) || abs(preGain - last.before.preGain) > 0.05 {
            confirmLoad(at: pendingLoads.count - 1)
            return
        }
        forgetLoadDoubt()
        pendingLoads = []
        awaitedSlots.removeAll { $0.slot == last.slot }
        restoreMarks(first.before)
        lastImportSummary = Self.unansweredText
        unanswered = (last.slot, last.automatic, editSerial)
        settleLoad()
        assembler.reset()
        transportSend(.reqEqPreset, [eqGroup.requestMask])
    }

    private func landLate(_ slot: Int, automatic: Bool) {
        unanswered = nil
        if lastImportSummary == Self.unansweredText { lastImportSummary = nil }
        if !automatic { onUserPick?() }
        activePreset = slot
        sourceSlot = slot
        foreignSlot = nil
        slotEdited = false
        wroteOnOurOwn = false
        deviceSlotCustom = false
        eqSourceName = presetLabel(slot)
        sourceCurve = nil
        sourcePreGain = nil
        mutedBands = [:]
        assembler.reset()
        transportSend(.reqEqPreset, [eqGroup.requestMask])
        onBaseEvent?(automatic ? .profileLoad : .slotLoad)
    }

    private func restoreMarks(_ before: BeforeLoad) {
        let edit = before.edit
        activePreset = edit.activePreset
        sourceSlot = edit.sourceSlot
        slotEdited = edit.slotEdited
        eqSourceName = edit.sourceName
        requestedCorrection = edit.requested
        sourceCurve = edit.sourceCurve
        sourcePreGain = edit.sourcePreGain
        mutedBands = edit.mutedBands
        wroteOnOurOwn = before.wroteOnOurOwn
        deviceSlotCustom = before.deviceSlotCustom
        lastEditLabel = ""
    }

    private func putBack(_ before: BeforeLoad) {
        restoreMarks(before)
        undoStack = before.undo
        redoStack = before.redo
        if before.restoreOpen {
            restoreDecidedGroups.remove(eqGroup.rawValue)
            restoreIfNeeded()
        }
    }

    private func settleLoad() {
        loadWait?.cancel()
        loadWait = nil
        guard loadLanded else { return }
        loadLanded = false
        assembler.reset()
        transportSend(.reqEqPreset, [eqGroup.requestMask])
        onBaseEvent?(landedAutomatically ? .profileLoad : .slotLoad)
    }

    private func awaitLoadAnswer() {
        loadWait?.cancel()
        loadWait = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.slotEchoWait))
            guard let self, !Task.isCancelled, self.loadPending else { return }
            self.giveUpOnLoad()
        }
    }

    func keptSessionResult() {
        onUserPick?()
        onBaseEvent?(.kept)
    }

    private var lastPresetRefresh = Date.distantPast

    func requestCurve() { refreshPresetFromDevice() }

    private func refreshPresetFromDevice() {
        guard canWrite, !eqSettling else { return }
        let wait = 1 - Date().timeIntervalSince(lastPresetRefresh)
        guard wait <= 0 else {
            guard trailingRefresh == nil else { return }
            trailingRefresh = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                guard let self, !Task.isCancelled else { return }
                self.trailingRefresh = nil
                self.refreshPresetFromDevice()
            }
            return
        }
        lastPresetRefresh = Date()
        assembler.reset()
        transportSend(.reqEqPreset, [eqGroup.requestMask])
    }

    private var lastGroupSwitch = Date.distantPast
    private var pendingGroup: QxEqGroup?
    private static let groupSwitchInterval: TimeInterval = 1

    private func setEqGroup(_ group: QxEqGroup, live: Bool) {
        pendingEqMode = nil
        guard group != eqGroup else { pendingGroup = nil; return }
        flushPendingSnapshot()
        let wait = Self.groupSwitchInterval - Date().timeIntervalSince(lastGroupSwitch)
        if wait > 0 {
            guard pendingGroup != group else { return }
            pendingGroup = group
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                guard let self, let queued = self.pendingGroup else { return }
                self.pendingGroup = nil
                self.setEqGroup(queued, live: live)
            }
            return
        }
        pendingGroup = nil
        lastGroupSwitch = Date()
        saveWasPending = false
        endEqSession(observe: false)
        DebugLog.shared.log("EQ group → \(group) (\(group.bandCount) bands)")
        undoStack.removeAll()
        redoStack.removeAll()
        eqGroup = group
        assembler.group = group
        assembler.reset()
        bands = group.defaultFreqs.map {
            QxEqBandValue(filter: .peak, freq: $0, gain: 0, q: 1.0)
        }
        requestedNames = false
        presetNames = [:]
        activePreset = nil
        forgetSlotHistory()
        slotReportSeen = false
        slotWaitExpired = false
        slotWaitTask?.cancel()
        slotWaitTask = nil
        eqSourceName = nil
        sourceCurve = nil
        sourcePreGain = nil
        lastImportSummary = nil
        requestedCorrection = nil
        crossfeedLevel = nil
        mutedBands = [:]
        presetRead = false
        onBaseEvent?(.group)
        askedCurves = []
        guard !live else { return beginSettling() }
        transportSend(.reqEqPreset, [group.requestMask])
        transportSend(.reqDevConfig, [0xC0])
    }

    var reportedVolumeDb: Double? {
        guard case .connected = connection, receivingReports, volumeKnown, !muted,
              volumeDb.isFinite else { return nil }
        return min(max(volumeDb, volumeRange.lowerBound), volumeRange.upperBound)
    }

    private var canWrite: Bool {
        if case .connected = connection { return compatibility.canWrite && !deviceSilent }
        return false
    }

    private var canWriteEq: Bool {
        guard canWrite else { return false }
        guard !eqSettling else {
            DebugLog.shared.log("EQ write dropped: group switch in progress")
            return false
        }
        return true
    }

    func setVolume(_ db: Double) {
        guard canWrite, db.isFinite else { return }
        let clamped = max(volumeMax - 60, min(volumeMax, db))
        volumeDb = clamped
        levelEditUntil = Date().addingTimeInterval(Self.volumeEchoWindow)
        let scaled = Int((clamped * QxScale.volume).rounded())
        transportSendCoalesced(.setVolume,
                          [QxVolumeParam.sink.rawValue] + QxPacket.int16BE(scaled),
                          key: "volume")
    }

    func setMute(_ on: Bool) {
        guard canWrite else { return }
        muted = on
        levelEditUntil = Date().addingTimeInterval(Self.volumeEchoWindow)
        transportSend(.setVolume, [QxVolumeParam.mute.rawValue, 0, on ? 1 : 0])
    }

    private static let volumeEchoWindow: TimeInterval = 1.5
    private var volumeFieldEditUntil = Date.distantPast
    private var levelEditUntil = Date.distantPast

    var canWriteNow: Bool { canWrite }

    var canEditEqNow: Bool { canWrite && !eqSettling }

    var trimRange: ClosedRange<Double> { QxVolumeRange.trim }
    var volumeLimitRange: ClosedRange<Double> { QxVolumeRange.limit }

    func setTrimLeft(_ db: Double) { setTrim(.sysTrimL, db) }
    func setTrimRight(_ db: Double) { setTrim(.sysTrimR, db) }

    private func setTrim(_ param: QxVolumeParam, _ db: Double) {
        guard canWrite, let payload = QxPacket.volumePayload(param, db: db) else { return }
        let clamped = param.clamp(db)
        if param == .sysTrimL { trimLeftDb = clamped } else { trimRightDb = clamped }
        volumeFieldEditUntil = Date().addingTimeInterval(Self.volumeEchoWindow)
        transportSendCoalesced(.setVolume, payload, key: "trim\(param.rawValue)")
    }

    func setVolumeLimit(_ db: Double) {
        guard canWrite,
              let payload = QxPacket.volumePayload(.sysLimit, db: db) else { return }
        let clamped = QxVolumeParam.sysLimit.clamp(db)
        volumeLimitDb = clamped
        state.volumeLimitDb = clamped
        volumeFieldEditUntil = Date().addingTimeInterval(Self.volumeEchoWindow)
        recomputeVolumeMax()
        transportSendCoalesced(.setVolume, payload, key: "volumeLimit")
    }

    private func recomputeVolumeMax() {
        let ceiling = state.dacOutPwr2Vrms ? min(state.volumeLimitDb ?? 6, 6)
                                           : min(state.volumeLimitDb ?? 0, 0)
        if volumeMax != ceiling { volumeMax = ceiling }
        let level = min(max(volumeDb, volumeRange.lowerBound), volumeRange.upperBound)
        if level != volumeDb { volumeDb = level }
    }

    static let usbFsModeLabels = ["96 kHz only", "88.2 kHz only", "48 kHz only",
                                  "44.1 kHz only", "All rates",
                                  "48 kHz + mic", "44.1 kHz + mic"]

    func setUsbFsMode(_ idx: Int) {
        guard canWrite, (0...6).contains(idx), idx != usbFsMode else { return }
        DebugLog.shared.log("requesting USB FS mode → \(Self.usbFsModeLabels[idx])")
        usbFsMode = idx
        transportSend(.setUsbFsMode, [UInt8(idx)])
    }

    private var dacFilterEditUntil = Date.distantPast

    func setDacFilter(_ index: Int) {
        guard canWrite, let payload = QxPacket.dacFilterPayload(index) else { return }
        dacFilterType = index
        dacFilterEditUntil = Date().addingTimeInterval(1.5)
        transportSend(.setDacFilter, payload)
    }

    private var eqEnableEditUntil = Date.distantPast

    func followSwitched() {
        if !byEarSessionActive { lastImportSummary = nil }
    }

    func setEqEnabled(_ on: Bool, persistToFlash: Bool = true, duringSession: Bool = false) {
        guard canWriteEq else { return }
        if !duringSession, refuseDuringSession() { return }
        eqEnabled = on
        eqEnableEditUntil = Date().addingTimeInterval(1.5)
        transportSend(.setEqEnable, [eqGroup.rawValue, on ? 1 : 0])
        guard persistToFlash, !duringSession, followEngaged?() == true else {
            eqEdited(persistToFlash: persistToFlash)
            return
        }
        eqEdited(persistToFlash: false)
        saveAllWork?.cancel()
        saveAllWork = nil
        saveWasPending = true
    }

    static let switchUnansweredText = "The 5K did not switch its EQ mode. Try again."
    static let silentText = "The 5K stopped answering."

    private var pendingEqMode: QxEqGroup?
    private var lastEqModeSend = Date.distantPast
    private var eqModeSerial = 0
    var eqModeRetryDelays: [TimeInterval] = [1, 2, 2]

    func setEqMode(twentyBand: Bool) {
        guard canWrite, !groupSettling, !refuseDuringSession() else { return }
        let desired: QxEqGroup = twentyBand ? .b20 : .user
        guard desired != (pendingEqMode ?? eqGroup) else { return }
        guard Date().timeIntervalSince(lastEqModeSend) > 0.3 else { return }
        lastEqModeSend = Date()
        flushPendingEqSends()
        if !loadPending, let base = baseProvider?() {
            writeFollowed(bands: base.bands, preGain: base.preGain)
            flushPendingEqSends()
            onFlashCommitted?()
        }
        eqModeSerial += 1
        let serial = eqModeSerial
        let delays = eqModeRetryDelays
        pendingEqMode = desired == eqGroup ? nil : desired
        DebugLog.shared.log("requesting EQ mode → \(twentyBand ? "20-band" : "10-band")")
        transportSend(.setEqMode, [twentyBand ? 1 : 0])
        Task { @MainActor [weak self] in
            for (index, delay) in delays.enumerated() {
                try? await Task.sleep(for: .seconds(delay))
                guard let self, self.pendingEqMode != nil, self.eqModeSerial == serial else { return }
                if index < delays.count - 1 {
                    self.transportSend(.reqDevConfig, [QxConfigMask.sys])
                } else {
                    DebugLog.shared.log("EQ mode switch went unanswered — unlocking EQ writes")
                    self.pendingEqMode = nil
                    self.lastImportSummary = Self.switchUnansweredText
                }
            }
        }
    }

    @discardableResult
    func loadPreset(_ index: Int, automatic: Bool = false, again: Bool = false) -> Bool {
        guard canWriteEq, !refuseDuringSession(),
              (0..<Self.presetCount).contains(index) else { return false }
        if !automatic { onUserPick?() }
        stopCleaning()
        editSerial += 1
        flushPendingEqSends()
        lastImportSummary = nil
        unanswered = nil
        namedSlot = nil
        if !loadPending { forgetLoadDoubt() }
        let before = BeforeLoad(edit: currentEqEdit, undo: undoStack, redo: redoStack,
                                wroteOnOurOwn: wroteOnOurOwn, deviceSlotCustom: deviceSlotCustom,
                                restoreOpen: !restoreDecidedGroups.contains(eqGroup.rawValue),
                                bands: bands, preGain: preGain)
        restoreDecidedGroups.insert(eqGroup.rawValue)
        if presetRead, !again { checkpoint("load \(presetLabel(index))", discrete: true) }
        eqSourceName = presetLabel(index)
        requestedCorrection = nil
        sourceCurve = nil
        sourcePreGain = nil
        activePreset = index
        sourceSlot = index
        foreignSlot = nil
        slotEdited = false
        wroteOnOurOwn = false
        deviceSlotCustom = false
        awaitSlotEcho(index, marks: false)
        mutedBands = [:]
        pendingLoads.append(PendingLoad(slot: index, automatic: automatic, before: before, again: again))
        awaitLoadAnswer()
        flatCheck = automatic ? nil : FlatCheck(slot: index, serial: editSerial,
                                                until: Date().addingTimeInterval(Self.slotEchoWait + 1))
        transportSend(.loadEqPreset, QxSlot.payload(index, group: eqGroup))
        transportSend(.reqDevConfig, [QxConfigMask.sys2 | QxConfigMask.eq])
        return true
    }

    func presetLabel(_ index: Int) -> String {
        presetNames[index] ?? "Preset \(index + 1)"
    }

    func flatten() {
        guard canWriteEq, !refuseDuringSession() else { return }
        onUserPick?()
        checkpoint("flatten", discrete: true)
        suppressUndo = true
        defer { suppressUndo = false }
        forgetSource()
        inPreGainOrder(0) {
            setPreGain(0)
        } bands: {
            for i in 0..<bandCount where bands.indices.contains(i) {
                var b = bands[i]
                guard b.gain != 0 else { continue }
                b.gain = 0
                updateBand(i, b)
            }
        }
        lastImportSummary = "Band gains zeroed"
        onBaseEvent?(.cleared)
    }

    func resetBandLayout() {
        guard canWriteEq, !refuseDuringSession() else { return }
        onUserPick?()
        checkpoint("reset band layout", discrete: true)
        suppressUndo = true
        defer { suppressUndo = false }
        forgetSource()
        let defaults = eqGroup.defaultFreqs
        inPreGainOrder(0) {
            setPreGain(0)
        } bands: {
            for i in 0..<bandCount where defaults.indices.contains(i) {
                updateBand(i, QxEqBandValue(filter: .peak, freq: defaults[i], gain: 0, q: 1.0))
            }
        }
        lastImportSummary = "Band layout reset"
        onBaseEvent?(.cleared)
    }

    func zeroBand(_ index: Int) {
        guard canWriteEq, !refuseDuringSession(), bands.indices.contains(index), index < bandCount else { return }
        var b = bands[index]
        if b.filter != .bypass, !b.filter.hasGain { b.filter = .peak }
        b.gain = 0
        guard b != bands[index] else { return }
        checkpoint("zero band \(index + 1)", discrete: true)
        suppressUndo = true
        defer { suppressUndo = false }
        updateBand(index, b)
    }

    private func forgetSource() {
        eqSourceName = nil
        sourceCurve = nil
        sourcePreGain = nil
        lastImportSummary = nil
        requestedCorrection = nil
    }

    func savePreset(_ index: Int) {
        guard canWriteEq, !refuseDuringSession(),
              (0..<Self.presetCount).contains(index) else { return }
        let saved = commitToFlash { transportSend(.saveEqPreset, QxSlot.payload(index, group: eqGroup)) }
        guard saved else { return }
        activePreset = index
        sourceSlot = index
        foreignSlot = nil
        slotEdited = false
        deviceSlotCustom = false
        awaitSlotEcho(index, marks: true)
        if let name = Self.nameToWrite(source: eqSourceName,
                                       existing: presetNames[index],
                                       unchangedSinceSource: curveMatchesSource, index: index) {
            setPresetName(index, name)
        }
    }

    func setPresetName(_ index: Int, _ name: String) {
        guard canWriteEq,
              let payload = QxPacket.presetNamePayload(
                  group: eqGroup, index: index,
                  name: Self.displayName(name)) else { return }

        let stored = QxPacket.truncatingUTF8(Self.displayName(name),
                                             to: QxPacket.maxPresetNameBytes)
        if stored.isEmpty { presetNames[index] = nil } else { presetNames[index] = stored }

        transportSend(.setEqPresetName, payload)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, self.canWriteEq else { return }
            self.transportSend(.reqEqPresetName, [self.eqGroup.rawValue, UInt8(index)])
        }
    }

    func setPreGain(_ db: Double, persistToFlash: Bool = true, recordUndo: Bool = true,
                    force: Bool = false) {
        guard canWriteEq, db.isFinite else { return }
        let clamped = EQHeadroom.clamp(db)
        guard force || clamped != preGain else { return }
        if recordUndo {
            editSerial += 1
            checkpoint("pre-gain")
        } else {
            wroteOnOurOwn = true
        }
        preGain = clamped
        sendPreGain(Int((clamped * QxScale.gain).rounded()))
        eqEdited(persistToFlash: persistToFlash)
    }

    var eqHeadroom: EQHeadroom.Advice {
        if let memo = headroomMemo, memo.preGain == preGain, memo.bands == bands {
            return memo.advice
        }
        let advice = EQHeadroom.advice(for: bands, preGain: preGain)
        headroomComputations += 1
        headroomMemo = HeadroomMemo(bands: bands, preGain: preGain, advice: advice)
        return advice
    }

    private struct HeadroomMemo {
        var bands: [QxEqBandValue]
        var preGain: Double
        var advice: EQHeadroom.Advice
    }

    private var headroomMemo: HeadroomMemo?

    private(set) var headroomComputations = 0

    func applySuggestedPreGain() {
        guard !refuseDuringSession(), let db = eqHeadroom.suggestion else { return }
        setPreGain(db)
    }

    func updateBand(_ index: Int, _ value: QxEqBandValue,
                    persistToFlash: Bool = true, recordUndo: Bool = true,
                    force: Bool = false) {
        guard canWriteEq, bands.indices.contains(index), index < bandCount else { return }
        var v = value
        v.freq = max(20, min(20000, v.freq))
        v.gain = v.gain.isFinite ? max(-12, min(12, v.gain)) : 0
        v.q = v.q.isFinite ? max(0.1, min(10, v.q)) : 1.0
        guard force || v != bands[index] else { return }
        guard let payload = QxPacket.bandParamPayload(group: eqGroup, band: index, v) else { return }
        if recordUndo {
            editSerial += 1
            checkpoint("band \(index + 1)")
        } else {
            wroteOnOurOwn = true
        }
        bands[index] = v
        if v.filter != .bypass, mutedBands[index] != nil { mutedBands[index] = nil }

        transportSendCoalesced(.setEqBandParam, payload, key: "band\(index)")
        eqEdited(persistToFlash: persistToFlash)
    }

    func isBandMuted(_ index: Int) -> Bool {
        guard mutedBands[index] != nil, bands.indices.contains(index) else { return false }
        return bands[index].filter == .bypass
    }

    func setBandMuted(_ index: Int, _ muted: Bool) {
        guard canWriteEq, !refuseDuringSession(), bands.indices.contains(index), index < bandCount else { return }
        checkpoint(muted ? "mute band \(index + 1)" : "unmute band \(index + 1)",
                   discrete: true)
        suppressUndo = true
        defer { suppressUndo = false }
        if muted {
            let shape = bands[index].filter
            guard shape != .bypass else { return }
            var b = bands[index]
            b.filter = .bypass
            updateBand(index, b, persistToFlash: false)
            guard bands[index].filter == .bypass else { return }
            mutedBands[index] = shape
        } else {
            guard isBandMuted(index), let shape = mutedBands[index] else { return }
            var b = bands[index]
            b.filter = shape
            updateBand(index, b, persistToFlash: false)
        }
    }

    @discardableResult
    func apply(_ file: ParametricEQFile, named name: String? = nil,
               undoLabel: String = "import", headphoneFit: Bool = false) -> Bool {
        guard canWriteEq, !byEarSessionActive else {
            if byEarSessionActive {
                _ = refuseDuringSession()
            } else if case .connected = connection {
                lastImportSummary = deviceSilent ? Self.silentText : compatibility.canWrite
                    ? "The 5K is switching EQ mode \u{2014} try again in a moment."
                    : "Not applied — this device isn't supported."
            } else {
                lastImportSummary = "Connect the 5K first — nothing was applied."
            }
            return false
        }
        let fitted = file.fitted(toBandCount: bandCount)
        onUserPick?()
        checkpoint(undoLabel, discrete: true)
        suppressUndo = true
        defer { suppressUndo = false }
        eqSourceName = name
        sourceSlot = nil
        requestedCorrection = file
        mutedBands = [:]
        if !eqEnabled { setEqEnabled(true) }
        transportSend(.setEqType, [eqGroup.rawValue, 1])
        let preamp = max(-12, min(12, fitted.preamp))
        inPreGainOrder(preamp) {
            setPreGain(preamp)
        } bands: {
            var writes: [(Int, QxEqBandValue)] = []
            for i in 0..<bandCount {
                guard bands.indices.contains(i) else { break }
                if i < fitted.bands.count {
                    var b = fitted.bands[i]
                    b.gain = max(-12, min(12, b.gain))
                    b.q = max(0.1, min(10, b.q))
                    b.freq = max(20, min(20000, b.freq))
                    writes.append((i, b))
                } else {
                    var b = bands[i]
                    b.filter = .bypass
                    writes.append((i, b))
                }
            }
            for (i, band) in cutsFirst(writes) { updateBand(i, band) }
        }
        let applied = fitted.bands.count
        let dropped = fitted.droppedBands
        lastImportSummary = (["Applied \(applied) band(s), pre-gain "
            + DisplayFormat.decibels(preamp)
            + (dropped > 0 ? " · \(dropped) band(s) dropped"
                + (file.bands.count > bandCount && eqGroup != .b20
                   ? " (fit in 20-band mode)" : "") : "")]
            + fitted.notes).joined(separator: " · ")
        DebugLog.shared.log("import: \(lastImportSummary ?? "")")
        sourceCurve = bands
        sourcePreGain = preGain
        onBaseEvent?(headphoneFit ? .headphoneFit : .fit)
        return true
    }

    @discardableResult
    func applyLibraryPreset(_ preset: LibraryPreset) -> Bool {
        guard preset.group == eqGroup else { return false }
        var file = ParametricEQFile()
        file.preamp = preset.preGain
        file.bands = preset.bands
        return apply(file, named: preset.name, undoLabel: "apply \(preset.name)")
    }

    var currentSourceName: String? { eqSourceName }

    func importText(_ text: String, named: String? = nil) {
        guard text.utf8.count <= Self.maxImportBytes else {
            lastImportSummary = "That is too much text to be an EQ preset."
            return
        }
        guard let parsed = ParametricEQFile.parse(text) else {
            lastImportSummary = "No EQ filters found in what was pasted."
            return
        }
        apply(parsed, named: named)
    }

    func importFile(at url: URL) {
        let name = SafeText.scrubbed(url.lastPathComponent, limit: 64)
        guard let data = SafeFile.read(url, cap: Self.maxImportBytes) else {
            lastImportSummary = "Couldn't read \(name) — an EQ preset is a plain "
                + "text file, and not a large one."
            return
        }
        guard let text = ParametricEQFile.decodeText(data) else {
            lastImportSummary = "Could not read \(name) as text."
            return
        }
        guard let parsed = ParametricEQFile.parse(text) else {
            lastImportSummary = "No filters found in \(name)"
            return
        }
        apply(parsed, named: url.deletingPathExtension().lastPathComponent)
    }

    func exportText() -> String {
        Self.exportText(bands: userBands, preGain: userPreGain, mutedBands: mutedBands)
    }

    @discardableResult
    func exportFile(to url: URL) -> Bool {
        do {
            try exportText().write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            lastImportSummary = "Couldn't save \(Self.displayName(url.lastPathComponent)) — "
                + "check that the folder is writable and the disk has room."
            return false
        }
    }

    func refreshStatus() {
        guard case .connected = connection else { return }
        transportSend(.reqDevStatus, [QxStatusMask.audio | QxStatusMask.power
                                 | QxStatusMask.conn | QxStatusMask.vol])
    }

    func refresh() {
        guard case .connected = connection else { return }
        refreshStatus()
        transportSend(.reqEqPreset, [eqGroup.requestMask])
    }

    private func sendPreGain(_ scaled: Int) {
        for mask in [UInt8(1), UInt8(2)] {
            transportSendCoalesced(
                .setEqPreGain,
                [eqGroup.rawValue, mask, 0] + QxPacket.int16BE(scaled),
                key: "preGain-\(mask)")
        }
    }

    private func sendEqParam(_ cmd: QxCmd, band: Int, scaled: Int) {
        transportSendCoalesced(cmd,
                          [eqGroup.rawValue, eqGroup.writeChannelMask, UInt8(clamping: band)]
                            + QxPacket.int16BE(scaled),
                          key: "\(cmd)-\(band)")
    }
}
