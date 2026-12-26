#if DEBUG
import AppKit
import SwiftUI

struct Shot {
    let name: String
    var pane = PopoverView.Pane.equalizer
    var part = 0
    var band: Int? = 1
    var screen: CGFloat?
    var scrolls = false
    var seed: @MainActor (ShotRig) -> Void = { _ in }
}

extension Shot {
    @MainActor static var all: [Shot] { shell + eq + presets + find + tune + stage + device }
}

struct SilentTransport: HTTPTransport {
    func send(_ request: URLRequest, limit: Int) async throws -> Data {
        try await Task.sleep(for: .seconds(3600))
        throw URLError(.timedOut)
    }
}

private struct DeadTransport: HTTPTransport {
    func send(_ request: URLRequest, limit: Int) async throws -> Data {
        throw URLError(.notConnectedToInternet)
    }
}

private struct SilentAITransport: AITransport {
    func send(_ request: URLRequest, host: String, limit: Int) async throws -> Data {
        try await Task.sleep(for: .seconds(3600))
        throw URLError(.timedOut)
    }
}

private struct RefusingAITransport: AITransport {
    func send(_ request: URLRequest, host: String, limit: Int) async throws -> Data {
        throw AIError.rejectedKey
    }
}

private struct ShotKeyStore: KeychainStore {
    let key: String?

    func add(_ attributes: [String: Any]) -> OSStatus { errSecSuccess }
    func update(_ query: [String: Any], with attributes: [String: Any]) -> OSStatus { errSecSuccess }
    func delete(_ query: [String: Any]) -> OSStatus { errSecSuccess }

    func copy(_ query: [String: Any]) -> (status: OSStatus, data: Data?) {
        guard let key else { return (errSecItemNotFound, nil) }
        return (errSecSuccess, Data(key.utf8))
    }
}

@MainActor
final class ShotRig {
    static let pinnedKey = "BLEPinnedPeripheral"
    static let headphone = "Alder AR-5"
    static let speakers = AudioOutput(id: 1, uid: "mock-speakers", name: "MacBook Pro Speakers", sampleRate: 48000)
    static let dac = AudioOutput(id: 2, uid: "mock-qudelix", name: "Qudelix-5K USB DAC", sampleRate: 96000)
    private static var made = 0

    let folder: URL
    let defaults: UserDefaults
    var controller: QudelixController
    var stage: StageState
    var profiles = ProfileRules()
    var library = PresetLibrary()
    var apps = AppAssignments()
    var suggestions: HeadphoneSuggestions
    var studio: AIPresetStudio
    var tuner = ABTuner()
    var tones = ToneTester()
    var blind = BlindTuner()
    var automation: EqAutomation
    var guardian = A2dpGuard()
    var metrics = PopoverMetrics()
    var forms = PopoverForms()

    init() {
        ShotRig.made += 1
        let home = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] ?? NSTemporaryDirectory()
        let folder = URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent("rig-\(getpid())-\(ShotRig.made)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.folder = folder
        defaults = ShotRig.scratchDefaults(in: folder)
        ShotRig.pin(nil)
        for url in [BatteryHistoryFile.url, ProfileRulesFile.url] where url.path.hasPrefix(home) {
            try? FileManager.default.removeItem(at: url)
        }
        let controller = QudelixController(eqSnapshotURL: folder.appendingPathComponent("eq.json"))
        self.controller = controller
        stage = StageState(settingsURL: folder.appendingPathComponent("stage.json"))
        let index = ShotRig.silentIndex()
        let optimizer = AutoEqService(transport: SilentTransport())
        forms.find = FindForm(autoEq: index, optimizer: optimizer)
        suggestions = HeadphoneSuggestions(library: library, catalogue: index, optimizer: optimizer)
        studio = ShotRig.studio(in: folder, defaults: defaults)
        automation = EqAutomation(controller: controller, url: folder.appendingPathComponent("automation.json"))
        base()
    }

    static func scratchDefaults(in folder: URL) -> UserDefaults {
        UserDefaults(suiteName: folder.appendingPathComponent("defaults").path)!
    }

    static func pin(_ identifier: String?) {
        var domain = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        domain[pinnedKey] = identifier
        UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        UserDefaults.standard.setVolatileDomain(domain, forName: UserDefaults.argumentDomain)
    }

    static func silentIndex() -> AutoEqIndex {
        AutoEqIndex(fetcher: { _, _ in
            try await Task.sleep(for: .seconds(3600))
            throw URLError(.timedOut)
        })
    }

    static func studio(in folder: URL, defaults: UserDefaults, key: String? = "placeholder-key",
                       refusing: Bool = false, research: AIResearchStore? = nil) -> AIPresetStudio {
        AIPresetStudio(research: research ?? AIResearchStore(directory: folder.appendingPathComponent("research-\(UUID().uuidString)")),
                       keychain: AIKeychain(store: ShotKeyStore(key: key)),
                       transport: refusing ? RefusingAITransport() as any AITransport : SilentAITransport(),
                       defaults: defaults)
    }

    func stubCatalogue(dead: Bool) {
        let index = dead ? AutoEqIndex(fetcher: { _, _ in throw URLError(.notConnectedToInternet) })
            : ShotRig.silentIndex()
        let optimizer: AutoEqService = dead ? AutoEqService(transport: DeadTransport())
            : AutoEqService(transport: SilentTransport())
        forms.find = FindForm(autoEq: index, optimizer: optimizer)
    }

    private func base() {
        device()
        stageBase()
        stage.previewSet(stage: StageSettings(), exposure: ShotRig.exposure(), currentDb: -18,
                         verdict: .losslessLike(cutoffKHz: 21.9))
        stage.engine.previewSetRunning(true, status: "Metering \u{2192} Qudelix-5K USB DAC @ 96 kHz")
        library.previewSet(presets: [], headphoneName: ShotRig.headphone)
        let held = library
        apps.libraryPresets = { held.presets }
        apps.previewSet(assignments: [], enabled: true)
        profiles.previewSet(rules: [linkedRule()], currentOutputUID: ShotRig.dac.uid,
                            currentOutputName: ShotRig.dac.name)
        suggestions.limits = { .qudelix(bandCount: 10) }
    }

    func linkedRule() -> ProfileRule {
        ProfileRule(outputUID: ShotRig.dac.uid, outputName: ShotRig.dac.name,
                    presetIndex: 2, eqGroupRaw: 0, confirmed: true, automatic: true)
    }

    func stageBase() {
        stage.previewDisablePersistence()
        stage.watcher.previewSetDevices([ShotRig.speakers, ShotRig.dac], defaultUID: ShotRig.dac.uid)
    }

    func quietly(_ change: () -> Void) {
        let devices = stage.watcher.devices
        let chosen = stage.watcher.defaultOutput?.uid
        stage.watcher.previewSetDevices([], defaultUID: nil)
        change()
        stage.watcher.previewSetDevices(devices, defaultUID: chosen)
    }

    static let bands: [QxEqBandValue] = [
        .init(filter: .lowShelf, freq: 105, gain: 6.4, q: 0.70),
        .init(filter: .peak, freq: 8800, gain: 5.1, q: 1.42),
        .init(filter: .peak, freq: 118, gain: -3.1, q: 0.50),
        .init(filter: .peak, freq: 37, gain: 0.7, q: 3.96),
        .init(filter: .peak, freq: 3169, gain: -1.7, q: 3.89),
        .init(filter: .highShelf, freq: 10000, gain: -2.1, q: 0.70),
        .init(filter: .peak, freq: 1227, gain: -1.2, q: 2.53),
        .init(filter: .peak, freq: 2055, gain: 1.2, q: 3.23),
        .init(filter: .peak, freq: 587, gain: 0.4, q: 1.19),
        .init(filter: .peak, freq: 5332, gain: -1.1, q: 5.75),
    ]

    func device() {
        controller.connection = .connected(name: "Qudelix-5K USB DAC 96KHz")
        controller.compatibility = .ok
        controller.previewSetLink(.usb)
        controller.usbWired = true
        controller.firmwareVersion = "3.1.8"
        controller.batteryPercent = 81
        controller.charging = true
        controller.chargerConnected = true
        controller.batteryCare = true
        controller.sampleRate = "96 kHz"
        controller.inputSource = "USB"
        controller.volumeDb = -24
        controller.volumeMax = 6
        controller.eqEnabled = true
        controller.usbFsMode = 0
        controller.trimLeftDb = 0
        controller.trimRightDb = -1.5
        controller.volumeLimitDb = 0
        controller.dacFilterType = 3
        controller.crossfeedLevel = 0
        controller.preGain = -6.1
        controller.activePreset = 2
        controller.sourceSlot = 2
        controller.presetNames = [0: "Harman", 2: ShotRig.headphone, 5: "Bass boost"]
        controller.bands = ShotRig.bands
        controller.beginUndoStep("band 2")
    }

    func away() {
        controller = QudelixController(eqSnapshotURL: folder.appendingPathComponent("eq-away.json"))
        automation = EqAutomation(controller: controller, url: folder.appendingPathComponent("automation-away.json"))
        stage.watcher.previewSetDevices([ShotRig.speakers], defaultUID: ShotRig.speakers.uid)
    }

    func bluetooth() {
        controller.previewSetLink(.bluetooth)
        controller.connection = .connected(name: "Qudelix-5K")
        controller.usbWired = false
        controller.codecLabel = "AAC"
        controller.sampleRate = "44.1 kHz"
        controller.inputSource = "A2DP 1"
        controller.batteryPercent = 62
        controller.charging = false
        controller.chargerConnected = false
        let headset = AudioOutput(id: 3, uid: "mock-bluetooth", name: "Qudelix-5K", sampleRate: 44100, isBluetooth: true)
        stage.watcher.previewSetDevices([ShotRig.speakers, headset], defaultUID: headset.uid)
    }

    func twentyBands() {
        controller.applyPreviewGroup(.b20)
        let gains: [Double] = [5.5, 4.0, 2.5, 1.0, -0.5, -2.0, -3.0, -2.5, -1.0, 0.5,
                               1.5, 2.0, 1.0, -1.5, -3.0, -2.0, 0.5, 3.0, 1.5, -2.0]
        controller.bands = zip(QxEqGroup.b20.defaultFreqs, gains).map {
            QxEqBandValue(filter: .peak, freq: $0, gain: $1, q: 1.0)
        }
        controller.preGain = -5.5
    }

    func verdict(_ verdict: QualityAnalyzer.Verdict?) { stage.previewPublishVerdict(verdict) }

    func call() {
        stage.previewSetCall(witnesses: CallWitnesses(outputAtCallRate: true, headsetMicRunning: true))
    }

    func microphone(_ name: String) {
        controller.inputSource = "HFP 1"
        controller.codecLabel = "AAC"
        controller.sampleRate = "16 kHz"
        guardian.previewSetMode(.ask)
        guardian.previewSetHijack(id: 3, name: name, reason: .asking)
    }

    static func entry(_ title: String, _ source: String, _ path: String = "over-ear") -> AutoEqEntry {
        AutoEqEntry(title: title, source: source,
                    path: "\(source)/\(path)/\(title.replacingOccurrences(of: " ", with: "%20"))")
    }

    func suggest(_ alternatives: Int) {
        let entries = [ShotRig.entry(ShotRig.headphone, "oratory1990"),
                       ShotRig.entry(ShotRig.headphone, "crinacle"),
                       ShotRig.entry(ShotRig.headphone, "rtings")]
        suggestions.previewSet(HeadphoneSuggestions.Suggestion(
            name: ShotRig.headphone, entry: entries[0], alternatives: Array(entries.prefix(alternatives))))
    }

    static func referenceCurve() -> ReferenceCurve {
        var file = ParametricEQFile()
        file.preamp = -5.2
        file.bands = [
            .init(filter: .lowShelf, freq: 105, gain: 5.2, q: 0.70),
            .init(filter: .peak, freq: 8800, gain: 3.6, q: 1.42),
            .init(filter: .peak, freq: 118, gain: -2.4, q: 0.50),
            .init(filter: .peak, freq: 37, gain: 1.1, q: 3.96),
            .init(filter: .peak, freq: 3169, gain: -2.6, q: 3.89),
            .init(filter: .highShelf, freq: 10000, gain: -3.4, q: 0.70),
            .init(filter: .peak, freq: 1227, gain: -0.8, q: 2.53),
            .init(filter: .peak, freq: 2055, gain: 2.0, q: 3.23),
            .init(filter: .peak, freq: 587, gain: 0.9, q: 1.19),
            .init(filter: .peak, freq: 5332, gain: -1.8, q: 5.75),
        ]
        return ReferenceCurve(file: file, source: "oratory1990", headphone: headphone)
    }

    static let learning = BalanceBaseline(bassDb: 0.4, tiltDbPerOctave: -2.2, presenceDb: 0.3, readings: 240)
    static let learned = BalanceBaseline(bassDb: 0.4, tiltDbPerOctave: -2.2, presenceDb: 0.3, readings: 900)
    static let trim = TrimGains(bassDb: 1.2, tiltDbPerOctave: -0.3, presenceDb: 0.8, airDb: 0.5)

    var references: [UInt8: ReferenceCurve] { [controller.eqGroup.rawValue: ShotRig.referenceCurve()] }

    func reference() { automation.previewSet(references: references) }

    func follow(paused: Bool = false) {
        let own = (bands: controller.bands, preGain: controller.preGain)
        controller.bands = controller.bands.map { band in
            var shifted = band
            if band.filter.hasGain { shifted.gain = (band.gain * 0.8 * 10).rounded() / 10 }
            return shifted
        }
        controller.preGain = -5.4
        automation.previewSet(autoFit: true, references: references, baseline: ShotRig.learned,
                              following: !paused, paused: paused, deviationDb: paused ? nil : 0.8, base: own)
    }

    func autoTrim(_ baseline: BalanceBaseline, source: ReferenceSource = .listening, on: Bool = true) {
        automation.previewSet(autoTrimOn: on, mode: .clarity, source: source, trim: ShotRig.trim, baseline: baseline)
    }

    enum Answers { case tuned, weak, nothing }

    func compare(_ count: Int, _ answers: Answers = .tuned) {
        tuner.start(controller, chance: .seeded(7))
        for _ in 0..<count {
            guard tuner.phase == .running else { return }
            answer(answers)
        }
    }

    func finishCompare(_ answers: Answers) { compare(100, answers) }

    private func answer(_ answers: Answers) {
        if answers == .nothing { return tuner.noDifference(controller) }
        if tuner.isConsistencyCheck {
            if answers == .weak { return tuner.choose(preferA: true, controller) }
            return tuner.noDifference(controller)
        }
        let targets: [String: Double] = ["Bass": 4, "Warmth": 0, "Presence": 3]
        guard let target = targets[tuner.currentMacro] else { return tuner.noDifference(controller) }
        let first = controller.bands.map(\.gain).reduce(0, +)
        tuner.toggleSide(controller)
        let second = controller.bands.map(\.gain).reduce(0, +)
        tuner.toggleSide(controller)
        let current = tuner.values[tuner.currentMacro] ?? 0
        let wantsHigh = current < target
        tuner.choose(preferA: (first > second) == wantsHigh, controller)
    }

    func blindRun(_ mode: BlindTuner.Mode, answered: Int) {
        blind.start(controller, mode: mode, chance: .seeded(7))
        for _ in 0..<answered { blind.choose(preferA: true, controller) }
    }

    func trimRun(answered: Int) {
        autoTrim(ShotRig.learned)
        blind.startTrim(controller, trim: ShotRig.trim, chance: .seeded(7))
        for _ in 0..<answered { blind.choose(preferA: true, controller) }
    }

    static func tonePoints(_ deviations: [Double?]) -> [ToneTester.Point] {
        zip(ToneTestMath.order.sorted(), deviations).map { hz, deviation in
            (hz: hz, gain: (deviation ?? 0) * 0.4, deviation: deviation ?? 0, measured: deviation != nil)
        }
    }

    func tonesDone(_ deviations: [Double?], catchPlayed: Int = 7, falsePositives: Int = 0) {
        tones.previewSet(phase: .finished, currentHz: 31, bandsDone: 10,
                         suggestion: ShotRig.tonePoints(deviations),
                         catchPlayed: catchPlayed, catchFalsePositives: falsePositives)
    }

    static func exposure() -> [DayExposure] {
        let today = StageState.dayKey()
        let calendar = Calendar.current
        var days: [DayExposure] = (1...7).reversed().compactMap { back in
            guard let date = calendar.date(byAdding: .day, value: -back, to: Date()) else { return nil }
            let seconds = [4100.0, 7900, 2400, 9800, 6300, 300, 5200][back - 1]
            return DayExposure(day: StageState.dayKey(date), audibleSeconds: seconds,
                               loudSeconds: seconds * [0.1, 0.4, 0, 0.55, 0.2, 0, 0.15][back - 1],
                               energySum: seconds * 3e-3)
        }
        days.append(DayExposure(day: today, audibleSeconds: 4520, loudSeconds: 610, energySum: 4520 * 4.2e-3))
        return days
    }

    func movie(_ adjust: (inout StageSettings) -> Void = { _ in }, running: Bool = true,
               correlation: Double? = nil, inert: Bool = false) {
        var settings = StageSettings.movie
        settings.enabled = true
        settings.limiter = true
        settings.loudness = true
        settings.bassGuard = true
        adjust(&settings)
        stage.watcher.previewSetDevices([ShotRig.speakers, ShotRig.dac], defaultUID: ShotRig.speakers.uid)
        stage.previewSet(stage: settings, exposure: ShotRig.exposure(),
                         currentDb: running ? -21 : nil, correlation: correlation,
                         verdict: running ? .losslessLike(cutoffKHz: 21.9) : nil,
                         loudnessShelfDb: running ? 4.2 : 0,
                         bassGuardBoostDb: running && !inert ? 7.5 : 0,
                         bassGuardCeilingDb: running && !inert ? 7.5 : 0,
                         bassGuardGainReductionDb: running && !inert ? 2.1 : 0,
                         earLevel: running ? .estimated(71) : .unavailable,
                         earAnchor: running ? .system(-18) : nil)
        stage.engine.previewSetRunning(running, status: running
                                       ? "Stage active \u{2192} MacBook Pro Speakers @ 48 kHz" : "Stage off")
    }

    func impulse(mix: Double = 0.6) {
        movie { $0.impulseFile = "Ambio_Room-1a2b3c4d.wav"; $0.impulseMix = mix }
        let tail = [Float](repeating: 0, count: 26_400)
        stage.previewSetImpulse(
            ImpulseResponse(fileName: "Ambio_Room-1a2b3c4d.wav", displayName: "Ambio_Room",
                            hash: "1a2b3c4d", sourceRate: 48000, sourceChannels: 2, channels: [tail, tail]),
            status: .ready(name: "Ambio_Room", partitions: 52, taps: 26_400, hop: 512, rate: 48000))
    }

    static let engineFailure = StageEngine.Failure(
        message: "The audio engine could not start on MacBook Pro Speakers.",
        summary: "engine didn't start")

    func engineFails() {
        stage.engine.previewSetRunning(false, status: ShotRig.engineFailure.message,
                                       failure: ShotRig.engineFailure)
    }

    func meter(verdict: QualityAnalyzer.Verdict? = .losslessLike(cutoffKHz: 21.9),
               currentDb: Double? = -23, tracking: Bool = true, calibration: Double = 0,
               exposure: [DayExposure]? = nil) {
        var settings = StageSettings.movie
        settings.enabled = true
        settings.limiter = true
        settings.loudness = true
        settings.bassGuard = true
        stage.watcher.previewSetDevices([ShotRig.speakers, ShotRig.dac], defaultUID: ShotRig.speakers.uid)
        stage.previewSet(stage: settings, exposure: exposure ?? ShotRig.exposure(), currentDb: currentDb,
                         levelTracking: tracking, verdict: verdict,
                         limiterGainReductionDb: 2.4, loudnessShelfDb: 1.8,
                         bassGuardBoostDb: 6.4, bassGuardCeilingDb: 6.4, bassGuardGainReductionDb: 1.6,
                         earLevel: currentDb == nil ? .tooQuiet : .estimated(78), earAnchor: .qudelix(-24),
                         earCalibrationDb: EarLevel.defaultCalibrationDb + calibration)
        stage.engine.previewSetRunning(true, status: "Stage active \u{2192} MacBook Pro Speakers @ 48 kHz")
    }

    func damagedStage() {
        let url = folder.appendingPathComponent("damaged", isDirectory: true).appendingPathComponent("stage.json")
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        _ = SafeFile.writeAtomic(Data("{\"stageByDevice\": 7".utf8), to: url)
        stage = StageState(settingsURL: url)
        stageBase()
    }

    func dressed(_ view: some View) -> AnyView {
        AnyView(view
            .environmentObject(controller)
            .environmentObject(stage)
            .environmentObject(profiles)
            .environmentObject(library)
            .environmentObject(apps)
            .environmentObject(suggestions)
            .environmentObject(studio)
            .environmentObject(tuner)
            .environmentObject(tones)
            .environmentObject(blind)
            .environmentObject(automation)
            .environmentObject(guardian)
            .environmentObject(metrics)
            .defaultAppStorage(defaults))
    }

    func content(_ shot: Shot) -> AnyView {
        controller.previewPane = shot.pane
        if shot.pane == .equalizer { defaults.set(shot.part, forKey: "eq.view") }
        metrics.fit(visibleHeight: shot.screen ?? 2000)
        return dressed(PopoverView(parts: [shot.pane: shot.part], band: shot.band, forms: forms))
    }

    func pane(_ shot: Shot) -> AnyView {
        dressed(PaneHost(pane: shot.pane, part: .constant(shot.part), selected: .constant(shot.band),
                         editing: .constant(nil))
            .frame(width: Metric.width)
            .environmentObject(forms.shell)
            .environmentObject(forms.slots)
            .environmentObject(forms.library)
            .environmentObject(forms.find)
            .environmentObject(forms.ai)
            .environmentObject(forms.device)
            .environment(\.inksDrained, !controller.eqEnabled || !controller.isReady))
    }
}

@MainActor
enum Shots {
    private static var problems = 0
    private static var paneOnly = false
    private static var highContrast = false

    static func prepare() {
        setbuf(stdout, nil)
        var domain = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        domain["AppleShowScrollBars"] = "WhenScrolling"
        UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        UserDefaults.standard.setVolatileDomain(domain, forName: UserDefaults.argumentDomain)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        DispatchQueue.global().async {
            _ = AXUIElementSetAttributeValue(AXUIElementCreateApplication(getpid()),
                                             "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
    }

    static func render(into folder: URL, only: [String]?, shard: (Int, Int)?,
                       paneOnly: Bool, highContrast: Bool) -> Never {
        Shots.paneOnly = paneOnly
        Shots.highContrast = highContrast
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var shots = Shot.all
        if let only {
            shots = shots.filter { shot in only.contains { shot.name.hasPrefix($0) } }
        }
        if let shard {
            shots = shots.enumerated().filter { $0.offset % shard.1 == shard.0 }.map(\.element)
        }
        for shot in shots { render(shot, into: folder) }
        if only?.contains(where: { "icon-states".hasPrefix($0) }) ?? true, (shard?.0 ?? 0) == 0 {
            icons(into: folder)
        }
        print(problems == 0 ? "SHOTS OK \(shots.count)" : "SHOTS FAILED \(problems)")
        exit(problems == 0 ? 0 : 1)
    }

    private static func complain(_ text: String) {
        problems += 1
        print("FAIL \(text)")
    }

    private static func render(_ shot: Shot, into folder: URL) {
        let rig = ShotRig()
        shot.seed(rig)
        let content = rig.content(shot)
        let pane = rig.pane(shot)
        let expected = CGSize(width: Metric.width, height: paneOnly
                              ? Metric.pane
                              : Metric.height - Metric.pane + rig.metrics.paneHeight)
        let shown = paneOnly
            ? AnyView(pane.frame(width: Metric.width, height: Metric.pane, alignment: .top).clipped().printed())
            : content
        for dark in [true, false] {
            let root = AnyView(shown
                .environment(\.controlActiveState, .key)
                .environment(\._colorSchemeContrast, highContrast ? .increased : .standard))
            let look = NSAppearance(named: dark ? .darkAqua : .aqua)
            let host = NSHostingView(rootView: root)
            host.appearance = look
            let size = host.fittingSize
            if abs(size.width - expected.width) > 0.5 || abs(size.height - expected.height) > 0.5 {
                complain("\(shot.name) is \(Int(size.width))x\(Int(size.height))")
            }
            let window = NSWindow(contentRect: NSRect(origin: CGPoint(x: -20000, y: -20000), size: size),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = look
            window.contentView = host
            window.orderFrontRegardless()
            window.makeFirstResponder(nil)
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            save(host, size: size, to: folder.appendingPathComponent("\(shot.name)-\(dark ? "dark" : "light").png"))
            if dark { audit(host, shot, into: folder) }
            window.contentView = nil
            window.close()
        }
        let natural = NSHostingView(rootView: AnyView(pane.fixedSize(horizontal: false, vertical: true)))
        let wanted = natural.fittingSize.height
        if wanted > Metric.pane + 0.5, !shot.scrolls {
            complain("\(shot.name) wants \(Int(wanted.rounded(.up))) pt of \(Int(Metric.pane))")
        }
        try? FileManager.default.removeItem(at: rig.folder)
    }

    private static func save(_ view: NSView, size: CGSize, to url: URL) {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2),
                                         pixelsHigh: Int(size.height * 2), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func audit(_ root: NSView, _ shot: Shot, into folder: URL) {
        let controls: Set<String> = ["AXButton", "AXCheckBox", "AXSlider", "AXPopUpButton", "AXMenuButton", "AXTextField", "AXRadioButton"]
        let containers: Set<String> = ["", "AXGroup", "AXUnknown", "AXScrollArea", "AXScrollBar", "AXList", "AXValueIndicator"]
        var seen = 0
        var lines: [String] = []
        func read(_ item: NSObject, _ key: Selector) -> String {
            guard item.responds(to: key), let found = item.perform(key)?.takeUnretainedValue() else { return "" }
            return ((found as? NSAttributedString)?.string ?? "\(found)")
                .replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        }
        func flag(_ item: NSObject, _ key: Selector) -> Bool {
            guard item.responds(to: key) else { return false }
            return unsafeBitCast(item.method(for: key), to: (@convention(c) (NSObject, Selector) -> Bool).self)(item, key)
        }
        func condition(_ item: NSObject) -> String {
            if !flag(item, #selector(NSAccessibilityProtocol.isAccessibilityEnabled)) { return "disabled" }
            return flag(item, #selector(NSAccessibilityProtocol.isAccessibilitySelected)) ? "selected" : "enabled"
        }
        func walk(_ item: NSObject, _ depth: Int) {
            guard depth < 60 else { return }
            let role = read(item, #selector(NSAccessibilityProtocol.accessibilityRole))
            let name = [#selector(NSAccessibilityProtocol.accessibilityLabel), #selector(NSAccessibilityProtocol.accessibilityTitle)]
                .map { read(item, $0) }.first { !$0.isEmpty } ?? ""
            if controls.contains(role) {
                seen += 1
                if name.isEmpty { complain("\(shot.name) has an unnamed \(role)") }
            }
            let value = [#selector(NSAccessibilityProtocol.accessibilityValueDescription), #selector(NSAccessibilityProtocol.accessibilityValue)]
                .map { read(item, $0) }.first { !$0.isEmpty } ?? ""
            if !name.isEmpty || (!value.isEmpty && !containers.contains(role)) {
                lines.append([role.isEmpty ? "AXUnknown" : role, condition(item), name, value,
                              read(item, #selector(NSAccessibilityProtocol.accessibilityHelp))].joined(separator: "\t"))
            }
            if role == "AXScrollBar" || role == "AXIncrementor" { return }
            let next = #selector(NSAccessibilityProtocol.accessibilityChildren)
            let children = item.responds(to: next) ? item.perform(next)?.takeUnretainedValue() as? [NSObject] ?? [] : []
            children.forEach { walk($0, depth + 1) }
        }
        walk(root, 0)
        if seen == 0 { complain("\(shot.name) exposes no controls") }
        try? lines.joined(separator: "\n").write(to: folder.appendingPathComponent("\(shot.name).txt"),
                                                  atomically: true, encoding: .utf8)
    }

    static func leakCheck() -> Never {
        let rig = ShotRig()
        let windows = PopoverView.Pane.tabs.map { pane in
            let host = NSHostingView(rootView: rig.content(Shot(name: "leak", pane: pane)))
            let window = NSWindow(contentRect: NSRect(origin: CGPoint(x: -20000, y: -20000), size: host.fittingSize),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            return window
        }
        var marks: [Double] = []
        for round in 0..<200 {
            autoreleasepool {
                let window = windows[round % windows.count]
                rig.stage.setUIVisible(true)
                window.orderFrontRegardless()
                rig.stage.previewPublishLevel(-30 + Double(round % 20))
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                window.orderOut(nil)
                rig.stage.setUIVisible(false)
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            }
            if round % 50 == 49 { marks.append(footprint()) }
        }
        let growth = marks[3] - marks[0]
        print("\(growth < 12 ? "PASS" : "FAIL") memory after 50, 100, 150 and 200 openings: "
              + marks.map { String(format: "%.1f MB", $0) }.joined(separator: ", "))
        exit(growth < 12 ? 0 : 1)
    }

    private static func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return Double(info.phys_footprint) / 1_048_576
    }

    private static func processorSeconds() -> Double {
        var spec = timespec()
        clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &spec)
        return Double(spec.tv_sec) + Double(spec.tv_nsec) / 1_000_000_000
    }

    static func redrawCost() -> Never {
        var passed = true
        for (label, pane, limit) in [("eq", PopoverView.Pane.equalizer, 10.0), ("level", PopoverView.Pane.level, 15.0)] {
            let rig = ShotRig()
            let host = NSHostingView(rootView: rig.content(Shot(name: "cost", pane: pane)))
            let window = NSWindow(contentRect: NSRect(origin: CGPoint(x: -20000, y: -20000), size: host.fittingSize),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.orderFrontRegardless()
            rig.stage.setUIVisible(true)
            RunLoop.main.run(until: Date().addingTimeInterval(4))
            var tick = 0
            var changes = 0
            func update() {
                tick += 1
                let wave = Double(tick % 20) / 2
                rig.stage.previewPublishLevel(-24 + wave)
                rig.stage.previewPublishLimiter(wave / 3)
                rig.stage.previewSetBalance(BalanceFeatures(bassDb: wave / 4, tiltDbPerOctave: -2 - wave / 20,
                                                            presenceDb: wave / 8))
            }
            func run(_ seconds: Double) {
                let end = Date().addingTimeInterval(seconds)
                while Date() < end {
                    update()
                    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                }
            }
            run(2)
            let watch = rig.stage.objectWillChange.sink { _ in changes += 1 }
            let started = tick
            let before = processorSeconds()
            run(15)
            let each = (processorSeconds() - before) * 1000 / Double(max(1, tick - started))
            watch.cancel()
            let good = changes == 0 && each <= limit
            passed = passed && good
            print(String(format: "%@ %@: %.1f ms per update, limit %.0f, %d changes",
                         good ? "PASS" : "FAIL", label, each, limit, changes))
            rig.stage.setUIVisible(false)
            window.contentView = nil
            window.close()
        }
        exit(passed ? 0 : 1)
    }

    private static func iconStates() -> [(String, StatusIcon.State)] {
        var eqOn = StatusIcon.State(); eqOn.connected = true
        var bypassed = eqOn; bypassed.eqEnabled = false
        var withStage = eqOn; withStage.stageOn = true
        var lossless = eqOn; lossless.quality = .hi
        var lossy = eqOn; lossy.quality = .low
        var stageLossless = withStage; stageLossless.quality = .hi
        var batteryLow = eqOn; batteryLow.batteryLow = true
        var charging = eqOn; charging.charging = true
        var lowAndCharging = eqOn
        lowAndCharging.batteryLow = true; lowAndCharging.charging = true
        var onCall = lossless; onCall.onCall = true
        var awayOnCall = StatusIcon.State()
        awayOnCall.onCall = true; awayOnCall.batteryLow = true
        var worstCase = eqOn
        worstCase.eqEnabled = false; worstCase.stageOn = true
        worstCase.quality = .low; worstCase.batteryLow = true
        return [
            ("01-away", StatusIcon.State()), ("02-eq-on", eqOn), ("03-eq-off", bypassed),
            ("04-stage", withStage), ("05-lossless", lossless), ("06-lossy", lossy),
            ("07-stage-lossless", stageLossless), ("08-battery-low", batteryLow), ("09-charging", charging),
            ("10-low-and-charging", lowAndCharging), ("11-on-call", onCall), ("12-away-on-call", awayOnCall),
            ("13-eq-off-stage-lossy-low", worstCase),
        ]
    }

    private static func rasterize(size: NSSize, draw: () -> Void) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width),
                                   pixelsHigh: Int(size.height), bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private static func tinted(_ image: NSImage, color: NSColor, size: NSSize) -> NSBitmapImageRep {
        rasterize(size: size) {
            let rect = NSRect(origin: .zero, size: size)
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
            NSGraphicsContext.current?.compositingOperation = .sourceIn
            color.setFill()
            rect.fill()
        }
    }

    private static func icons(into folder: URL) {
        let states = iconStates()
        let cell: CGFloat = 144
        let size = NSSize(width: cell * CGFloat(states.count), height: cell * 2)
        let sheet = rasterize(size: size) {
            NSColor(white: 0.93, alpha: 1).setFill()
            NSRect(x: 0, y: cell, width: size.width, height: cell).fill()
            NSColor(white: 0.12, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: size.width, height: cell).fill()
            for (i, (_, state)) in states.enumerated() {
                let image = StatusIcon.image(for: state)
                let x = CGFloat(i) * cell
                let cellSize = NSSize(width: cell, height: cell)
                for (color, y) in [(NSColor.black, cell), (NSColor.white, 0)] {
                    tinted(image, color: color, size: cellSize)
                        .draw(in: NSRect(x: x, y: y, width: cell, height: cell), from: .zero,
                              operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                }
            }
        }
        try? sheet.representation(using: .png, properties: [:])?
            .write(to: folder.appendingPathComponent("icon-states.png"))
        for (name, state) in states { print("icon \(name): \(StatusIcon.describe(state))") }
    }
}
#endif
