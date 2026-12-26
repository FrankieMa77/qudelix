import AppKit
import SwiftUI

extension QudelixController {
    var isLinked: Bool {
        if case .connected = connection { return true }
        return false
    }

    var isReady: Bool {
        if case .unsupported = compatibility { return false }
        return isLinked
    }

    func canStepEdit(redo: Bool) -> Bool {
        (redo ? canRedo : canUndo) && eqControlsEnabled
    }

    @discardableResult
    func stepEdit(redo: Bool) -> Bool {
        guard canStepEdit(redo: redo) else { return false }
        if redo {
            redoEqEdit()
        } else {
            undoEqEdit()
        }
        return true
    }
}

struct ShellFacts {
    struct Test {
        var name: String
        var done: Int
        var total: Int
        var finished: Bool
    }

    struct Hijack {
        var name: String
        var reason: A2dpGuard.Reason
        var isTheDevice: Bool
        var deviceInputSource: String?
    }

    var linked = false
    var silent = false
    var wired = true
    var supported = true
    var sessionActive = false
    var test: Test?
    var following = false
    var paused = false
    var autoFit = false
    var referenceActive = false
    var source = ReferenceSource.auto
    var matchesSource = false
    var userMatchesSource = false
    var trimming = false
    var appliedName: String?
    var activeSlot: Int?
    var sourceSlot: Int?
    var activeLabel: String?
    var hijack: Hijack?
    var summary: String?
    var suggestion: HeadphoneSuggestions.Suggestion?
    var suggestionBusy = false
    var suggestionError: String?
    var bandCount = 10
    var unsavedCurve = false

    @MainActor
    init(controller: QudelixController) {
        linked = controller.isLinked
        silent = controller.deviceSilent
        wired = controller.usbWired
        if case .unsupported = controller.compatibility { supported = false }
        sessionActive = controller.byEarSessionActive
        matchesSource = controller.curveMatchesSource
        userMatchesSource = controller.userCurveMatchesSource
        appliedName = controller.currentSourceName
        activeSlot = controller.activePreset
        sourceSlot = controller.sourceSlot
        activeLabel = controller.activePreset.map { controller.presetLabel($0) }
        summary = controller.lastImportSummary
        bandCount = controller.bandCount
        unsavedCurve = controller.activePreset == nil
    }

    init() {}

    @MainActor
    mutating func read(automation: EqAutomation, tuner: ABTuner, tones: ToneTester, blind: BlindTuner) {
        following = automation.following
        paused = automation.paused
        autoFit = automation.autoFit
        referenceActive = automation.referenceActive
        trimming = automation.autoTrimOn
        source = automation.effectiveSource
        test = Self.test(tuner: tuner, tones: tones, blind: blind)
    }

    @MainActor
    mutating func read(micGuard: A2dpGuard, suggestions: HeadphoneSuggestions, controller: QudelixController) {
        if let taken = micGuard.hijack {
            var connectedName: String?
            if case .connected(let name) = controller.connection { connectedName = name }
            hijack = Hijack(name: taken.name, reason: taken.reason,
                            isTheDevice: A2dpGuard.isTheDevice(hijackName: taken.name, connectedName: connectedName),
                            deviceInputSource: controller.inputSource)
        }
        suggestion = suggestions.banner
        suggestionBusy = suggestions.busy
        suggestionError = suggestions.lastError
    }

    @MainActor
    private static func test(tuner: ABTuner, tones: ToneTester, blind: BlindTuner) -> Test? {
        if tuner.phase != .idle {
            return Test(name: "Compare", done: tuner.trialsDone, total: tuner.trialsTotal,
                        finished: tuner.phase == .finished)
        }
        if blind.phase != .idle {
            let name: String
            switch blind.mode {
            case .shape: name = "Shape"
            case .bypass: name = "Blind"
            case .trim: name = "Trim"
            }
            return Test(name: name, done: blind.trialsDone, total: blind.trialsTotal, finished: blind.phase == .finished)
        }
        if tones.phase != .idle {
            return Test(name: "Tones", done: tones.bandsDone, total: ToneTestMath.order.count,
                        finished: tones.phase == .finished)
        }
        return nil
    }
}

@MainActor
struct HeaderFacts: Equatable {
    struct Battery: Equatable {
        var percent: Int
        var word: String
        var warns: Bool

        func text(bare: Bool) -> String {
            bare || word.isEmpty ? "\(percent)%" : "\(percent)% \(word)"
        }
    }

    var note: String?
    var usbRate: String?
    var words: [String] = []
    var battery: Battery?
    var onCall = false
    var stream = ""

    func line(short: Bool) -> String {
        words.map { short && $0 == "Bluetooth" ? "BT" : $0 }.joined(separator: " · ")
    }

    static func make(linked: Bool, supported: Bool = true, firmware: String? = nil,
                     link: QudelixController.Link = .none, usbRate: Double? = nil, inputSource: String? = nil,
                     codec: String? = nil, sampleRate: String? = nil, percent: Int? = nil, charging: Bool = false,
                     chargerConnected: Bool = false, onCall: Bool = false, stream: String = "") -> HeaderFacts {
        var facts = HeaderFacts()
        facts.onCall = onCall
        guard linked else {
            facts.note = "Not connected"
            return facts
        }
        facts.battery = percent.map {
            battery($0, charging: charging, chargerConnected: chargerConnected)
        }
        guard supported else {
            facts.note = firmware.map { "Firmware \($0)" }
            return facts
        }
        facts.stream = onCall ? "" : stream
        if let usbRate {
            facts.usbRate = "\(RateStatus.kHz(usbRate)) kHz"
            return facts
        }
        let input = inputSource.flatMap { $0 == "None" ? nil : $0 }
        if let input {
            facts.words.append(input == "USB" ? "USB" : "Bluetooth")
        } else {
            switch link {
            case .usb: facts.words.append("USB")
            case .bluetooth: facts.words.append("Bluetooth")
            case .none: break
            }
        }
        if let codec, codec != "None" { facts.words.append(codec) }
        if input == nil {
            facts.words.append("Idle")
        } else if let sampleRate {
            facts.words.append(sampleRate)
        }
        return facts
    }

    private static func battery(_ percent: Int, charging: Bool, chargerConnected: Bool) -> Battery {
        if charging { return Battery(percent: percent, word: "charging", warns: false) }
        if chargerConnected { return Battery(percent: percent, word: "plugged in", warns: false) }
        if percent <= BatteryAlerts.veryLowThreshold { return Battery(percent: percent, word: "very low", warns: true) }
        if percent <= BatteryAlerts.lowThreshold { return Battery(percent: percent, word: "low", warns: true) }
        return Battery(percent: percent, word: "", warns: false)
    }
}

@MainActor
struct StripContent: Equatable {
    enum Action: Equatable { case update, save, keep, resume }

    var headline: String
    var line: String
    var actions: [Action] = []
    var opensMenu = false

    static func make(_ facts: ShellFacts) -> StripContent {
        if !facts.linked {
            return StripContent(headline: "No device", line: "Presets, Stage and Level still work")
        }
        if !facts.supported {
            return StripContent(headline: "Not supported", line: "No settings have been changed")
        }
        if facts.sessionActive { return session(facts.test) }
        let name = facts.activeLabel ?? "Your curve"
        if facts.following {
            let line: String
            if facts.referenceActive {
                line = "Following the reference line"
            } else if facts.autoFit && facts.source == .listening {
                line = "Following your listening"
            } else {
                line = "Auto-trim is moving the gains"
            }
            if facts.userMatchesSource, let applied = facts.appliedName, applied != facts.activeLabel {
                return StripContent(headline: applied, line: facts.trimming ? "Trimmed \u{00B7} " + line : line,
                                    actions: [.keep], opensMenu: true)
            }
            return StripContent(headline: name, line: facts.trimming && facts.activeLabel != nil
                                    ? "Trimmed \u{00B7} " + line : line,
                                actions: [.keep], opensMenu: true)
        }
        if facts.paused {
            return StripContent(headline: name, line: "Auto-fit is paused", actions: [.resume], opensMenu: true)
        }
        if facts.matchesSource, let applied = facts.appliedName, applied != facts.activeLabel {
            let line = facts.sourceSlot.map { "Not saved to slot \($0 + 1)" } ?? "Not saved to a slot"
            return StripContent(headline: applied, line: line,
                                actions: facts.sourceSlot == nil ? [.save] : [.update, .save], opensMenu: true)
        }
        if let slot = facts.activeSlot {
            return StripContent(headline: name, line: "Slot \(slot + 1) selected",
                                actions: facts.sourceSlot == nil ? [.save] : [.update, .save], opensMenu: true)
        }
        if let slot = facts.sourceSlot {
            return StripContent(headline: "Your curve", line: "Not saved to slot \(slot + 1)",
                                actions: [.update, .save], opensMenu: true)
        }
        return StripContent(headline: "Your curve", line: "Not saved to a slot", actions: [.save], opensMenu: true)
    }

    private static func session(_ test: ShellFacts.Test?) -> StripContent {
        guard let test else {
            return StripContent(headline: "Tuning session", line: "Your EQ is locked during the test")
        }
        if test.finished {
            return StripContent(headline: "\(test.name) · result", line: "Your EQ unlocks when you close this")
        }
        let step = min(test.done + 1, test.total)
        return StripContent(headline: "\(test.name) · \(step) of \(test.total)",
                            line: "Your EQ is locked during the test")
    }
}

@MainActor
struct BarMessage: Equatable {
    enum Kind: Equatable { case silent, microphone, summary, correction }
    enum Action: Equatable { case useBuiltInMic, apply }

    var kind: Kind
    var text: String
    var detail = ""
    var action: Action?
    var busy = false
    var entry: AutoEqEntry?
    var alternatives: [AutoEqEntry] = []
    var replacesUnsaved = false
    var waiting = 0

    private static let shownWhole = 60
    private static let lineWidth: CGFloat = 320

    static func fitsTwoLines(_ text: String) -> Bool {
        let font = Face.barMeasure
        let height = (text as NSString).boundingRect(
            with: CGSize(width: lineWidth, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin,
            attributes: [.font: font]).height
        return height <= ceil(font.ascender - font.descender + font.leading) * 2 + 1
    }

    private static func applied(_ summary: String) -> String? {
        summary.components(separatedBy: " \u{00B7} ").first { $0.hasPrefix("Applied ") }
    }

    private static func pickNote(_ summary: String) -> BarMessage {
        let dropped = summary.components(separatedBy: " \u{00B7} ").first { $0.contains("band(s) dropped") }
        let text = dropped.map { EqAutomation.pickedNote + " " + $0 + "." } ?? EqAutomation.pickedNote
        return BarMessage(kind: .summary, text: text, detail: summary == text ? "" : summary)
    }

    private static func result(_ summary: String) -> BarMessage {
        if summary.contains(EqAutomation.pickedNote) { return pickNote(summary) }
        let first = firstSentence(summary)
        if first == summary {
            if summary.count <= shownWhole || fitsTwoLines(summary) {
                return BarMessage(kind: .summary, text: summary)
            }
            return BarMessage(kind: .summary, text: applied(summary) ?? summary, detail: summary)
        }
        if !fitsTwoLines(first), let part = applied(summary) {
            return BarMessage(kind: .summary, text: part, detail: summary)
        }
        return BarMessage(kind: .summary, text: first, detail: summary)
    }

    static func choose(_ facts: ShellFacts) -> BarMessage? {
        var queue: [BarMessage] = []
        if facts.silent {
            queue.append(BarMessage(kind: .silent, text: QudelixController.silentText + " "
                                        + (facts.wired ? "Unplug it and plug it in again."
                                            : "Turn it off and on again."),
                                    detail: "Until it answers, nothing you change here reaches it. "
                                        + "What you hear is the last curve it took."))
        }
        if let hijack = facts.hijack {
            queue.append(BarMessage(kind: .microphone,
                                    text: hijack.isTheDevice ? "The 5K switched to call mode"
                                        : "Microphone taken by " + hijack.name,
                                    detail: A2dpGuard.bannerDetail(reason: hijack.reason, isTheDevice: hijack.isTheDevice,
                                                                   deviceInputSource: hijack.deviceInputSource),
                                    action: .useBuiltInMic))
        }
        if let summary = facts.summary, !summary.isEmpty, !facts.silent { queue.append(result(summary)) }
        if let offer = correction(facts) { queue.append(offer) }
        guard var first = queue.first else { return nil }
        first.waiting = queue.count - 1
        return first
    }

    private static func correction(_ facts: ShellFacts) -> BarMessage? {
        guard let offered = facts.suggestion else { return nil }
        var detail = [HeadphoneSuggestions.bannerDetail(source: offered.entry.source, bandCount: facts.bandCount)]
        let others = offered.alternatives.filter { $0.id != offered.entry.id }.map(\.source)
        if !others.isEmpty { detail.append("Also measured by \(others.joined(separator: ", ")).") }
        if facts.unsavedCurve {
            detail.append("Your current EQ is a custom setting that isn\u{2019}t saved to a "
                + "slot \u{2014} applying this will replace it.")
        }
        if let why = facts.suggestionError { detail.append(why) }
        var message = BarMessage(kind: .correction,
                                 text: HeadphoneSuggestions.headline(offered.entry.title),
                                 detail: detail.joined(separator: "\n\n"), action: .apply,
                                 entry: offered.entry,
                                 alternatives: offered.alternatives.count > 1 ? offered.alternatives : [],
                                 replacesUnsaved: facts.unsavedCurve)
        if facts.suggestionBusy {
            message.text = "Fitting \(SafeText.scrubbed(offered.entry.title, limit: 48))\u{2026}"
            message.action = nil
            message.busy = true
            message.alternatives = []
        } else if let why = facts.suggestionError {
            message.text = firstSentence(why)
        }
        return message
    }

    static func firstSentence(_ text: String) -> String {
        guard let end = text.range(of: #"[.!?](?=\s)"#, options: .regularExpression) else { return text }
        return String(text[..<end.upperBound])
    }
}

struct DeviceAbsence: View {
    static let asleepHeadline = "The 5K is connected for sound only"
    static let asleepMessage = "Its Bluetooth control link does not answer. Turn the 5K off, wait about "
        + "a minute and turn it on again, or connect it by USB."

    @EnvironmentObject private var controller: QudelixController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if case .unsupported(let title, let detail) = controller.compatibility, controller.isLinked {
                EmptyState(headline: title, message: detail)
                note("No settings have been changed.")
                if let firmware = controller.firmwareVersion {
                    note("Reported firmware \(firmware)")
                }
            } else if controller.controlAsleep {
                EmptyState(headline: Self.asleepHeadline, message: Self.asleepMessage)
            } else {
                EmptyState(headline: "No Qudelix 5K found",
                           message: "Connect the 5K by USB, or switch it on nearby for Bluetooth. "
                               + "It will appear here automatically.")
            }
        }
        .padding(.leading, Metric.margin)
        .padding(.top, 28)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text)
            .font(Face.caption)
            .foregroundStyle(Tone.secondary)
    }
}
