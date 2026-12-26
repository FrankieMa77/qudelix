import Foundation
import CoreBluetooth

struct AttemptLogGate {
    private var last: String?

    mutating func shouldLog(_ key: String) -> Bool {
        guard last != key else { return false }
        last = key
        return true
    }

    mutating func reset() { last = nil }
}

final class BLETransport: NSObject {
    static let gaiaService = CBUUID(string: "00001100-D102-11E1-9B23-00025B00A5A5")
    static let gaiaCommand = CBUUID(string: "00001101-D102-11E1-9B23-00025B00A5A5")
    static let gaiaResponse = CBUUID(string: "00001102-D102-11E1-9B23-00025B00A5A5")

    typealias Vendor = GaiaFraming.Vendor

    private var central: CBCentralManager!
    private var lastReportedState: CBManagerState?
    private var peripheral: CBPeripheral?
    private var loggedPeripherals = Set<UUID>()
    private var attemptLog = AttemptLogGate()
    private var scanLog = AttemptLogGate()
    private var othersSeen = 0
    private var ignoredFrames = 0
    private var writeChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?

    private(set) var vendor: Vendor = .qudelix
    private var triedFallbackVendor = false
    private var sawGoodReply = false

    var onConnected: ((String) -> Void)?
    var onDisconnected: (() -> Void)?
    var onPacket: (([UInt8]) -> Void)?

    var isConnected: Bool { writeChar != nil && notifyChar != nil }

    func start() {
        changedAt = Date()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    static func frame(_ vendor: Vendor, _ cmd: QxCmd, _ data: [UInt8]) -> [UInt8] {
        GaiaFraming.frame(vendor, cmd, data)
    }

    static func decode(_ raw: [UInt8], expecting vendor: Vendor) -> (packet: [UInt8], status: UInt8)? {
        GaiaFraming.decode(raw, expecting: vendor)
    }

    static func writeRefusal(frame: [UInt8], budget: Int) -> String? {
        GaiaFraming.writeRefusal(frame: frame, budget: budget)
    }

    func send(_ cmd: QxCmd, _ data: [UInt8] = []) {
        guard let p = peripheral, let c = writeChar else {
            DebugLog.shared.log("BLE send dropped (not connected): \(cmd)")
            return
        }
        let type: CBCharacteristicWriteType =
            c.properties.contains(.write) ? .withResponse : .withoutResponse
        let frame = Self.frame(vendor, cmd, data)
        let budget = p.maximumWriteValueLength(for: .withoutResponse)
        if let reason = Self.writeRefusal(frame: frame, budget: budget) {
            DebugLog.shared.log("BLE send refused: \(cmd) is \(reason)")
            return
        }
        DebugLog.shared.tx(cmd, data)
        p.writeValue(Data(frame), for: c, type: type)
    }

    private var pending: [String: (QxCmd, [UInt8])] = [:]
    private var pendingOrder: [String] = []
    private var flushScheduled = false
    private static let coalesceWindow = 0.03

    func sendCoalesced(_ cmd: QxCmd, _ data: [UInt8], key: String) {
        if pending[key] == nil { pendingOrder.append(key) }
        pending[key] = (cmd, data)
        guard !flushScheduled else { return }
        flushScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.coalesceWindow) { [weak self] in
            guard let self else { return }
            self.flushScheduled = false
            self.drainPending()
        }
    }

    func flushPending() {
        drainPending()
    }

    private func drainPending() {
        let order = pendingOrder
        let batch = pending
        pending = [:]
        pendingOrder = []
        for key in order {
            if let item = batch[key] { send(item.0, item.1) }
        }
    }

    func dropWaitingEq() {
        pending = pending.filter { !$0.value.0.shapesTheCurve }
        pendingOrder.removeAll { pending[$0] == nil }
    }

    func clearPending() {
        pending = [:]
        pendingOrder = []
    }

    private static let pinnedKey = "BLEPinnedPeripheral"

    private var pinnedIdentifier: UUID? {
        get { UserDefaults.standard.string(forKey: Self.pinnedKey).flatMap(UUID.init(uuidString:)) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: Self.pinnedKey) }
    }

    var hasPinnedDevice: Bool { pinnedIdentifier != nil }

    var pinnedIdentity: String? { pinnedIdentifier?.uuidString }

    private var shunned: (id: UUID, until: Date)?
    private static let shunWindow: TimeInterval = 60

    func disconnectAndRescan() {
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        connectTimeout?.cancel()
        teardown(reason: "forget device")
        reconnectDelay = 0.5
        consecutiveConnectFailures = 0
        scheduledScan?.cancel()
        scheduledScan = nil
        scheduleScan()
    }

    func forgetPinnedDevice() {
        resetAttemptLogs()
        UserDefaults.standard.removeObject(forKey: Self.pinnedKey)
        guard isConnected, let id = peripheral?.identifier else {
            DebugLog.shared.log("BLE pinned device cleared")
            return
        }
        shunned = (id, Date().addingTimeInterval(Self.shunWindow))
        DebugLog.shared.log("BLE pinned device cleared; giving another device "
            + "\(Int(Self.shunWindow))s of priority")
    }

    struct Candidate {
        var isPinned: Bool
        var isShunned: Bool
        var looksLikeOne: Bool
    }

    nonisolated static func accepts(_ c: Candidate, hasPinned: Bool, playsHere: Bool) -> Bool {
        if c.isShunned { return false }
        if c.isPinned { return true }
        return c.looksLikeOne && (!hasPinned || playsHere)
    }

    private func isAdoptable(_ p: CBPeripheral, advertisedName: String? = nil,
                             services: [CBUUID] = []) -> Bool {
        if let s = shunned, Date() >= s.until { shunned = nil }
        let name = advertisedName ?? p.name ?? ""
        let candidate = Candidate(isPinned: p.identifier == pinnedIdentifier,
                                  isShunned: p.identifier == shunned?.id,
                                  looksLikeOne: name.localizedCaseInsensitiveContains("qudelix")
                                      || services.contains(Self.gaiaService))
        return Self.accepts(candidate, hasPinned: pinnedIdentifier != nil, playsHere: playedHereLately)
    }

    private var playsHere = false
    private var playedUntil = Date.distantPast
    static let playedWindow: TimeInterval = 120

    private var playedHereLately: Bool { playsHere || Date() < playedUntil }

    private var otherSound = false
    private var changedAt = Date.distantPast
    private var returnsMissed = 0
    private var renewal: DispatchWorkItem?
    private var renewing = false
    private var closeListening = false
    static let renewEvery: TimeInterval = 5.5
    static let renewGap: TimeInterval = 0.05
    static let closeWhilePlaying: TimeInterval = 30
    static let closeWhileAway: TimeInterval = 600
    static let returnsBeforeSearch = 3

    nonisolated static func listensClosely(playsHere: Bool, otherSound: Bool, since: TimeInterval) -> Bool {
        if playsHere { return since < closeWhilePlaying }
        return since < closeWhileAway || !otherSound
    }

    func setOtherSound(_ other: Bool) { otherSound = other }

    private func armRenewal() {
        guard renewal == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.renewal = nil
            self.renewRequest()
        }
        renewal = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.renewEvery, execute: work)
    }

    private func renewRequest() {
        guard waitingForPinned, let p = peripheral else { return }
        let close = Self.listensClosely(playsHere: playsHere, otherSound: otherSound,
                                        since: Date().timeIntervalSince(changedAt))
        if close != closeListening {
            closeListening = close
            DebugLog.shared.log("BLE \(close ? "renewing the request to listen closely" : "leaving the request open")")
        }
        guard close else {
            armRenewal()
            return
        }
        renewing = true
        central.cancelPeripheralConnection(p)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.renewGap) { [weak self] in
            guard let self else { return }
            self.renewing = false
            guard self.peripheral?.identifier == p.identifier, !self.isConnected, !self.scanSuspended,
                  self.central.state == .poweredOn, p.state != .connected else { return }
            self.central.connect(p, options: nil)
            self.armRenewal()
        }
    }

    private func isOwnCancel(_ p: CBPeripheral) -> Bool {
        isCurrent(p) && (renewing || p.state == .connecting)
    }

    func setPlaysHere(_ plays: Bool) {
        guard plays != playsHere else { return }
        playsHere = plays
        changedAt = Date()
        if plays, !isConnected { returnsMissed += 1 }
        if !plays { playedUntil = Date().addingTimeInterval(Self.playedWindow) }
        guard central != nil, !isConnected else { return }
        DebugLog.shared.log("BLE the 5K \(plays ? "is" : "is no longer") an audio output of this Mac")
        if let p = peripheral, p.state != .connecting || p.identifier != pinnedIdentifier { return }
        beginScan()
    }

    nonisolated static func mayScan(suspended: Bool, poweredOn: Bool,
                                    linked: Bool) -> Bool {
        !suspended && poweredOn && !linked
    }

    private(set) var scanSuspended = false

    func setScanSuspended(_ suspended: Bool) {
        guard suspended != scanSuspended else { return }
        scanSuspended = suspended
        if !suspended { changedAt = Date() }
        resetAttemptLogs()
        DebugLog.shared.log("BLE discovery \(suspended ? "suspended" : "resumed")")
        if suspended {
            scanBurstEnd?.cancel()
            scanBurstEnd = nil
            central?.stopScan()
            releasePendingConnect()
        } else if mayScanNow {
            beginScan()
        }
    }

    private var mayScanNow: Bool {
        Self.mayScan(suspended: scanSuspended,
                     poweredOn: central?.state == .poweredOn,
                     linked: peripheral != nil && !waitingForPinned)
    }

    private var waitingForPinned: Bool {
        guard let p = peripheral, !isConnected else { return false }
        return Self.staysPending(pinned: p.identifier == pinnedIdentifier, state: p.state)
    }

    private func resetAttemptLogs() {
        attemptLog.reset()
        scanLog.reset()
    }

    nonisolated static func countWorthLogging(_ count: Int) -> Bool {
        count == 25 || count > 0 && count % 1000 == 0
    }

    private func logAttempt(_ key: String, _ message: String) {
        if attemptLog.shouldLog(key) { DebugLog.shared.log(message) }
    }

    nonisolated static func staysPending(pinned: Bool, state: CBPeripheralState) -> Bool {
        pinned && state == .connecting
    }

    private func releasePendingConnect() {
        guard let pending = peripheral, !isConnected, renewing || pending.state == .connecting else { return }
        connectTimeout?.cancel()
        central?.cancelPeripheralConnection(pending)
        teardown(reason: "discovery suspended")
    }

    private func beginScan() {
        guard mayScanNow else { return }
        loggedPeripherals.removeAll()
        if let pinned = pinnedIdentifier,
           let known = central.retrievePeripherals(withIdentifiers: [pinned]).first {
            logAttempt("pinned", "BLE waiting for the pinned device")
            waitFor(known)
            guard playedHereLately, returnsMissed >= Self.returnsBeforeSearch else {
                stopListening()
                return
            }
        }
        let connected = central.retrieveConnectedPeripherals(withServices: [Self.gaiaService])
        if let p = connected.first(where: { isAdoptable($0) && $0.identifier != peripheral?.identifier }) {
            DebugLog.shared.log("BLE found system-connected: \(p.name ?? "?")")
            adopt(p)
            return
        }
        listen()
    }

    private func listen() {
        if scanLog.shouldLog("scan") { DebugLog.shared.log("BLE scanning…") }
        central.stopScan()
        central.scanForPeripherals(withServices: nil, options: nil)
        scanBurstEnd?.cancel()
        let pause = DispatchWorkItem { [weak self] in
            guard let self, self.mayScanNow else { return }
            guard !self.playedHereLately else {
                self.central.stopScan()
                self.beginScan()
                return
            }
            self.central.stopScan()
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.scanRestSeconds) { [weak self] in
                guard let self, self.mayScanNow, self.peripheral == nil else { return }
                self.beginScan()
            }
        }
        scanBurstEnd = pause
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.scanBurstSeconds,
                                      execute: pause)
    }

    private func stopListening() {
        scanBurstEnd?.cancel()
        scanBurstEnd = nil
        central.stopScan()
    }

    private func waitFor(_ p: CBPeripheral) {
        connectTimeout?.cancel()
        peripheral = p
        p.delegate = self
        central.connect(p, options: nil)
        armRenewal()
    }

    private var reconnectDelay: TimeInterval = 0.5
    private static let maxReconnectDelay: TimeInterval = 8
    private static let connectTimeoutSeconds: TimeInterval = 10
    private static let scanBurstSeconds: TimeInterval = 10
    private static let scanRestSeconds: TimeInterval = 50

    private static let absentReconnectDelay: TimeInterval = 60
    static let failuresBeforeAbsent = 3

    private var lastRejectLog = Date.distantPast
    private var suppressedRejects = 0
    private var connectTimeout: DispatchWorkItem?
    private var scanBurstEnd: DispatchWorkItem?
    private var scheduledScan: DispatchWorkItem?
    private var consecutiveConnectFailures = 0

    private func scheduleScan() {
        guard scheduledScan == nil else { return }
        let delay = reconnectDelay
        let ceiling = consecutiveConnectFailures >= Self.failuresBeforeAbsent
            ? Self.absentReconnectDelay : Self.maxReconnectDelay
        reconnectDelay = min(reconnectDelay * 2, ceiling)
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.scheduledScan = nil
            self.beginScan()
        }
        scheduledScan = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func adopt(_ p: CBPeripheral) {
        if let waiting = peripheral, waiting.identifier != p.identifier {
            central.cancelPeripheralConnection(waiting)
        }
        stopListening()
        peripheral = p
        p.delegate = self
        central.connect(p, options: nil)
        armConnectTimeout()
    }

    private func armConnectTimeout() {
        connectTimeout?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let pending = self.peripheral, !self.isConnected else { return }
            self.consecutiveConnectFailures += 1
            let failures = self.consecutiveConnectFailures
            if failures == Self.failuresBeforeAbsent {
                DebugLog.shared.log("BLE device not answering — backing off to "
                                    + "\(Int(Self.absentReconnectDelay))s retries")
            } else if failures < Self.failuresBeforeAbsent {
                DebugLog.shared.log("BLE connect timed out — cancelling and retrying")
            }
            self.central.cancelPeripheralConnection(pending)
            self.teardown(reason: "connect timeout")
            self.scheduleScan()
        }
        connectTimeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.connectTimeoutSeconds, execute: work)
    }
}

extension BLETransport: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        DebugLog.shared.log("BLE state: \(central.state.rawValue)")
        if central.state != lastReportedState {
            lastReportedState = central.state
            resetAttemptLogs()
        }
        guard central.state == .poweredOn else {
            teardown(reason: "adapter state \(central.state.rawValue)")
            return
        }
        beginScan()
    }

    private func teardown(reason: String) {
        let wasUp = isConnected
        renewal?.cancel()
        renewal = nil
        if wasUp { changedAt = Date() }
        peripheral = nil
        writeChar = nil
        notifyChar = nil
        pending = [:]
        vendor = .qudelix
        triedFallbackVendor = false
        sawGoodReply = false
        if wasUp {
            resetAttemptLogs()
            DebugLog.shared.log("BLE link torn down (\(reason))")
            onDisconnected?()
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = p.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? ""
        let advServices = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []

        if loggedPeripherals.insert(p.identifier).inserted {
            othersSeen += 1
            if Self.countWorthLogging(othersSeen) {
                DebugLog.shared.log("BLE scanning: \(othersSeen) other peripherals ignored")
            }
        }

        guard mayScanNow, p.identifier != peripheral?.identifier,
              isAdoptable(p, advertisedName: name, services: advServices) else { return }
        guard advServices.isEmpty || advServices.contains(Self.gaiaService) else { return }
        DebugLog.shared.log("BLE candidate: \(name) rssi=\(RSSI)")
        adopt(p)
    }

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        guard isCurrent(p) else {
            central.cancelPeripheralConnection(p)
            return
        }
        DebugLog.shared.log("BLE connected: \(p.name ?? "?") — discovering services")
        stopListening()
        armConnectTimeout()
        p.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        guard isCurrent(p), !isOwnCancel(p) else { return }
        DebugLog.shared.log("BLE connect failed: \(error?.localizedDescription ?? "?")")
        connectTimeout?.cancel()
        teardown(reason: "connect failed")
        scheduleScan()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard isCurrent(p), !isOwnCancel(p) else { return }
        DebugLog.shared.log("BLE disconnected\(error.map { ": \($0.localizedDescription)" } ?? "")")
        connectTimeout?.cancel()
        if error != nil { consecutiveConnectFailures += 1 }
        teardown(reason: "peer disconnected")
        scheduleScan()
    }

    private func isCurrent(_ p: CBPeripheral) -> Bool {
        guard let current = peripheral else { return false }
        return p.identifier == current.identifier
    }
}

extension BLETransport: CBPeripheralDelegate {
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard isCurrent(p) else { return }
        guard let services = p.services else { return }
        for s in services {
            DebugLog.shared.log("BLE service: \(s.uuid)")
            p.discoverCharacteristics(nil, for: s)
        }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard isCurrent(p) else { return }
        guard let chars = service.characteristics else { return }
        for c in chars {
            DebugLog.shared.log("BLE char: \(service.uuid) / \(c.uuid) props=\(describe(c.properties))")
        }
        guard service.uuid == Self.gaiaService else { return }
        let writable = chars.first {
            $0.uuid == Self.gaiaCommand
                && !$0.properties.intersection([.write, .writeWithoutResponse]).isEmpty
        }
        let notifying = chars.first {
            $0.uuid == Self.gaiaResponse
                && !$0.properties.intersection([.notify, .indicate]).isEmpty
        }
        if let w = writable, let n = notifying, writeChar == nil {
            writeChar = w
            notifyChar = n
            p.setNotifyValue(true, for: n)
            let encrypted = n.properties
                .intersection([.notifyEncryptionRequired, .indicateEncryptionRequired])
            if encrypted.isEmpty {
                DebugLog.shared.log("BLE link: the peripheral does not declare encryption "
                                    + "as required. This is its own claim about its "
                                    + "characteristics, not an observation of the link — "
                                    + "CoreBluetooth exposes no way to check.")
            }
            if pinnedIdentifier != p.identifier {
                if pinnedIdentifier != nil {
                    DebugLog.shared.log("BLE the 5K answers under a new identity")
                }
                pinnedIdentifier = p.identifier
                if shunned?.id != p.identifier { shunned = nil }
                DebugLog.shared.log("BLE pinned this device for future sessions")
            }
            connectTimeout?.cancel()
            resetAttemptLogs()
            reconnectDelay = 0.5
            consecutiveConnectFailures = 0
            returnsMissed = 0
            closeListening = false
            DebugLog.shared.log("BLE adopted GAIA link: tx=\(w.uuid) rx=\(n.uuid)")
            onConnected?(p.name ?? "Qudelix 5K")
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        DebugLog.shared.log("BLE notify \(c.uuid): \(error.map { "error \($0.localizedDescription)" } ?? (c.isNotifying ? "on" : "off"))")
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard isCurrent(p), c.uuid == Self.gaiaResponse else { return }
        guard error == nil, let data = c.value else { return }
        let raw = [UInt8](data)
        guard let (packet, status) = Self.decode(raw, expecting: vendor) else {
            ignoredFrames += 1
            if ignoredFrames == 1 || ignoredFrames % 50 == 0 {
                DebugLog.shared.log("BLE ignored \(ignoredFrames) undecodable frame(s); latest: "
                    + raw.prefix(8).map { String(format: "%02X", $0) }.joined(separator: " "))
            }
            return
        }
        guard status == 0 else {
            let now = Date()
            if now.timeIntervalSince(lastRejectLog) > 2 {
                lastRejectLog = now
                let extra = suppressedRejects > 0 ? " (\(suppressedRejects) more suppressed)" : ""
                DebugLog.shared.log("BLE vendor \(vendor.label) rejected the command "
                                    + "(status \(status))\(extra)")
                suppressedRejects = 0
            } else {
                suppressedRejects += 1
            }
            if !sawGoodReply, !triedFallbackVendor,
               let other = Vendor.allCases.first(where: { $0 != vendor }) {
                triedFallbackVendor = true
                vendor = other
                DebugLog.shared.log("BLE retrying as vendor \(other.label)")
                onConnected?(peripheral?.name ?? "Qudelix 5K")
            }
            return
        }
        sawGoodReply = true
        onPacket?(packet)
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        if let e = error { DebugLog.shared.log("BLE write error: \(e.localizedDescription)") }
    }

    private func describe(_ props: CBCharacteristicProperties) -> String {
        var out: [String] = []
        if props.contains(.read) { out.append("read") }
        if props.contains(.write) { out.append("write") }
        if props.contains(.writeWithoutResponse) { out.append("writeNR") }
        if props.contains(.notify) { out.append("notify") }
        if props.contains(.indicate) { out.append("indicate") }
        return out.joined(separator: ",")
    }
}
