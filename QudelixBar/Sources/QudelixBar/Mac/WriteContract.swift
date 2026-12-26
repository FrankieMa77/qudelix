#if DEBUG
import AppKit
import SwiftUI

@MainActor
final class Hand {
    struct Item {
        let role: String
        let name: String
        let enabled: Bool
        let frame: CGRect
        let node: NSObject
    }

    private final class Pointer: NSEvent {
        var kind = NSEvent.EventType.leftMouseDown
        var place = CGPoint.zero
        weak var target: NSWindow?
        private let moment = ProcessInfo.processInfo.systemUptime
        override var type: NSEvent.EventType { kind }
        override var locationInWindow: NSPoint { place }
        override var modifierFlags: NSEvent.ModifierFlags { [] }
        override var window: NSWindow? { target }
        override var windowNumber: Int { target?.windowNumber ?? 0 }
        override var timestamp: TimeInterval { moment }
        override var clickCount: Int { 1 }
        override var eventNumber: Int { 1 }
        override var buttonNumber: Int { 0 }
        override var pressure: Float { kind == .leftMouseUp ? 0 : 1 }
        override var subtype: NSEvent.EventSubtype { .mouseEvent }
        override var associatedEventsMask: NSEvent.EventTypeMask { [] }
    }

    private final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
        override var isKeyWindow: Bool { true }
    }

    private let host: NSHostingView<AnyView>
    private let window: NSWindow
    private var place = CGPoint.zero
    private var held: NSView?

    init(_ view: some View) {
        host = NSHostingView(rootView: AnyView(view.environment(\.controlActiveState, .key)))
        window = KeyWindow(contentRect: CGRect(origin: CGPoint(x: -20000, y: -20000), size: host.fittingSize),
                           styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        wait(0.4)
    }

    func wait(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    var listTop: CGFloat? {
        func lists(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(lists) }
        return lists(host).last { ($0.documentView?.frame.height ?? 0) > $0.contentView.bounds.height + 1 }?.contentView.bounds.minY
    }

    func close() {
        window.contentView = nil
        window.close()
    }

    private func text(_ node: NSObject, _ key: String) -> String {
        let key = NSSelectorFromString(key)
        guard node.responds(to: key), let found = node.perform(key)?.takeUnretainedValue() else { return "" }
        return (found as? NSAttributedString)?.string ?? "\(found)"
    }

    private func flag(_ node: NSObject, _ key: String) -> Bool {
        let key = NSSelectorFromString(key)
        guard node.responds(to: key) else { return false }
        return unsafeBitCast(node.method(for: key), to: (@convention(c) (NSObject, Selector) -> Bool).self)(node, key)
    }

    private func frame(_ node: NSObject) -> CGRect {
        let key = NSSelectorFromString("accessibilityFrame")
        guard node.responds(to: key) else { return .zero }
        let found = unsafeBitCast(node.method(for: key), to: (@convention(c) (NSObject, Selector) -> CGRect).self)(node, key)
        return found.offsetBy(dx: -window.frame.minX, dy: -window.frame.minY)
    }

    var items: [Item] {
        var found: [Item] = []
        func walk(_ node: NSObject, _ depth: Int) {
            guard depth < 60 else { return }
            let name = ["accessibilityLabel", "accessibilityTitle"].map { text(node, $0) }.first { !$0.isEmpty } ?? ""
            if !name.isEmpty {
                found.append(Item(role: text(node, "accessibilityRole"), name: name,
                                  enabled: flag(node, "isAccessibilityEnabled"), frame: frame(node), node: node))
            }
            let next = NSSelectorFromString("accessibilityChildren")
            guard node.responds(to: next) else { return }
            (node.perform(next)?.takeUnretainedValue() as? [NSObject] ?? []).forEach { walk($0, depth + 1) }
        }
        walk(host, 0)
        return found
    }

    func item(_ name: String) -> Item? {
        let same = items.filter { $0.name == name && $0.role != "AXStaticText" }
        return same.first(where: \.enabled) ?? same.first
    }

    func press(_ name: String) -> Bool {
        guard let item = item(name), item.enabled else { return false }
        _ = flag(item.node, "accessibilityPerformPress")
        wait(0.08)
        return true
    }

    private func send(_ type: NSEvent.EventType) {
        let event = Pointer()
        event.kind = type
        event.place = place
        event.target = window
        switch type {
        case .leftMouseDown: held?.mouseDown(with: event)
        case .leftMouseDragged: held?.mouseDragged(with: event)
        default: held?.mouseUp(with: event)
        }
        wait(0.04)
    }

    func hold(_ name: String, x: CGFloat = 0.5, y: CGFloat = 0.5, beside: CGFloat = 0) -> Bool {
        guard let frame = item(name)?.frame, frame.width > 0 else { return false }
        place = CGPoint(x: frame.minX + frame.width * x + beside, y: frame.minY + frame.height * y)
        held = host.hitTest(place)
        send(.leftMouseDown)
        return true
    }

    func move(_ x: CGFloat, _ y: CGFloat) {
        place = CGPoint(x: place.x + x, y: place.y + y)
        send(.leftMouseDragged)
    }

    func release() {
        send(.leftMouseUp)
        held = nil
        wait(0.08)
    }

    private func field(in frame: CGRect) -> NSTextField? {
        func find(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable,
               field.convert(field.bounds, to: nil).insetBy(dx: -2, dy: -2).contains(CGPoint(x: frame.midX, y: frame.midY)) { return field }
            return view.subviews.lazy.compactMap(find).first
        }
        return find(host)
    }

    func type(_ text: String, into name: String) -> Bool {
        guard let frame = item(name)?.frame else { return false }
        if field(in: frame) == nil {
            guard hold(name) else { return false }
            release()
            wait(0.2)
        }
        guard let field = field(in: frame), window.makeFirstResponder(field),
              let editor = field.currentEditor() as? NSTextView else { return false }
        editor.selectAll(nil)
        editor.insertText(text, replacementRange: editor.selectedRange())
        editor.insertNewline(nil)
        wait(0.1)
        window.makeFirstResponder(nil)
        wait(0.1)
        return true
    }
}

@MainActor
final class WriteContract {
    private var checks = 0
    private var failures = 0

    static func run(_ areas: Set<String>) -> Never {
        DispatchQueue.global().asyncAfter(deadline: .now() + 300) {
            print("FAIL took too long")
            exit(1)
        }
        let contract = WriteContract()
        let all: [(String, () -> Void)] = [
            ("S", contract.shell), ("E", contract.equalizer), ("P", contract.slots), ("D", contract.device), ("lists", contract.lists), ("looking", contract.looking),
        ]
        for (name, check) in all where areas.isEmpty || areas.contains(name) { check() }
        print(contract.failures == 0 ? "CONTRACT OK \(contract.checks)" : "CONTRACT FAILED \(contract.failures) of \(contract.checks)")
        exit(contract.failures == 0 ? 0 : 1)
    }

    private func check(_ name: String, _ good: Bool, _ detail: String = "") {
        checks += 1
        guard !good else { return }
        failures += 1
        print("FAIL \(name)\(detail.isEmpty ? "" : ": " + detail)")
    }

    private func prepare(_ controller: QudelixController) {
        controller.connection = .connected(name: "Qudelix-5K USB DAC 96KHz")
        controller.compatibility = .ok
        controller.silenceWait = 86_400
        controller.bands = QxEq.defaultFreqs.map { QxEqBandValue(filter: .peak, freq: $0, gain: 0, q: 1) }
        controller.preGain = 0
        controller.eqEnabled = true
        controller.presetNames = [0: "Harman", 2: "Alder AR-5"]
        controller.loadPreset(2)
        let report = QxCmd.notification.rawValue
        controller.debugIngest([8, UInt8(report >> 8), UInt8(report & 0xFF), 129, 0, 0, 0, 0, QxSlot.wire(2)])
        controller.volumeDb = -24
        controller.volumeMax = 0
        controller.muted = false
        controller.trimLeftDb = 0
        controller.trimRightDb = -1.5
        controller.volumeLimitDb = 0
        controller.usbFsMode = 0
        controller.dacFilterType = 3
    }

    private func open(_ pane: PopoverView.Pane, _ part: Int = 0, _ change: (ShotRig) -> Void = { _ in }) -> (Hand, QudelixController) {
        let rig = ShotRig()
        prepare(rig.controller)
        change(rig)
        let hand = Hand(rig.content(Shot(name: "contract", pane: pane, part: part)))
        rig.controller.clearSendTrace()
        return (hand, rig.controller)
    }

    private func sent(_ controller: QudelixController, _ act: () -> Void) -> [String] {
        controller.clearSendTrace()
        act()
        return controller.sendTrace
    }

    private func press(_ name: String, _ window: (Hand, QudelixController), after before: (QudelixController) -> Void = { _ in },
                       is act: (QudelixController) -> Void) {
        let twin = QudelixController()
        prepare(twin)
        before(twin)
        let wanted = sent(twin) { act(twin) }
        var pressed = false
        let got = sent(window.1) { pressed = window.0.press(name) }
        check("press \(name)", pressed, "no such control, or it is off")
        check("press \(name)", got == wanted, "sent \(got), the direct call sends \(wanted)")
    }

    private func slide(_ name: String, _ window: (Hand, QudelixController), sends command: String, each count: Int = 1) {
        let (hand, controller) = window
        var found = false
        let down = sent(controller) { found = hand.hold(name) }
        check("drag \(name)", found, "no such control")
        check("drag \(name)", down.count <= count && down.allSatisfy { $0 == command }, "the press sent \(down)")
        for step in 1...4 {
            let moved = sent(controller) { hand.move(9, 9) }
            check("drag \(name)", moved == Array(repeating: command, count: count), "move \(step) sent \(moved)")
        }
        let still = sent(controller) { hand.move(0, 0) }
        check("drag \(name)", still.isEmpty, "sent \(still) without a change")
        let up = sent(controller) { hand.release() }
        check("drag \(name)", up.isEmpty, "the release sent \(up)")
    }

    private func oneStep(_ name: String, _ window: (Hand, QudelixController), by move: CGSize) {
        let (hand, controller) = window
        hand.wait(0.8)
        let bands = controller.bands
        let preGain = controller.preGain
        let steps = controller.undoStack.count
        var moved = false
        check("one step for \(name)", hand.hold(name), "no such control")
        hand.move(move.width, move.height)
        hand.wait(0.8)
        moved = controller.bands != bands || controller.preGain != preGain
        hand.move(move.width, move.height)
        hand.release()
        check("one step for \(name)", moved, "the drag changed nothing")
        check("one step for \(name)", controller.undoStack.count == steps + 1,
              "a drag with a pause made \(controller.undoStack.count - steps) steps")
    }

    private func type(_ text: String, into name: String, _ window: (Hand, QudelixController), sends wanted: [String]) {
        var typed = false
        let got = sent(window.1) { typed = window.0.type(text, into: name) }
        check("type into \(name)", typed, "no field to type into")
        check("type into \(name)", got == wanted, "\"\(text)\" sent \(got)")
    }

    private func locked(_ names: [String], _ window: (Hand, QudelixController), _ why: String) {
        for name in names {
            let got = sent(window.1) {
                _ = window.0.press(name)
                if window.0.hold(name) {
                    window.0.move(9, 9)
                    window.0.release()
                }
            }
            check("\(name) while \(why)", got.isEmpty, "sent \(got)")
        }
    }

    private func knob(_ window: (Hand, QudelixController)) {
        for beside in [-6.0, 0, 6] {
            let before = window.1.volumeDb
            check("the volume knob", window.0.hold("Volume in decibels", x: 0.6, beside: beside), "no such control")
            window.0.release()
            check("the volume knob", window.1.volumeDb == before, "a press \(beside) pt beside its middle moved it to \(window.1.volumeDb)")
        }
    }

    private func shell() {
        let window = open(.level)
        knob(window)
        slide("Volume in decibels", window, sends: "coalesced:setVolume")
        press("Mute", window) { $0.setMute(true) }
        locked(["Volume in decibels"], window, "muted")
        press("Mute", window) { $0.setMute(false) }
        press("Equalizer", window) { $0.setEqEnabled(false) }
        press("Equalizer", window) { $0.setEqEnabled(true) }
        press("Update", window) { $0.savePreset(2) }
        let edit = { (controller: QudelixController) in
            var band = controller.bands[4]
            band.gain = 3
            controller.updateBand(4, band)
        }
        edit(window.1)
        window.0.wait(0.1)
        press("Undo band 5", window, after: edit) { $0.undoEqEdit() }
        press("Redo band 5", window, after: { edit($0); $0.undoEqEdit() }) { $0.redoEqEdit() }
        window.0.close()

        let away = open(.level) { $0.controller.connection = .disconnected }
        locked(["Volume in decibels", "Mute", "Equalizer", "Undo", "Redo"], away, "the device is away")
        away.0.close()
        let session = open(.level) { $0.controller.beginEqSession() }
        locked(["Equalizer", "Update", "Undo", "Redo"], session, "a listening test runs")
        session.0.close()
    }

    private func equalizer() {
        let faders = open(.equalizer, 0)
        slide("Band 5 at 500 Hz", faders, sends: "coalesced:setEqBandParam")
        slide("Pre-gain in decibels", faders, sends: "coalesced:setEqPreGain", each: 2)
        oneStep("Band 3 at 125 Hz", faders, by: CGSize(width: 0, height: -9))
        oneStep("Pre-gain in decibels", faders, by: CGSize(width: -9, height: 0))
        graph(faders)
        faders.0.close()

        let table = open(.equalizer, 1)
        slide("Band 5 gain in decibels", table, sends: "coalesced:setEqBandParam")
        oneStep("Band 3 gain in decibels", table, by: CGSize(width: -6, height: 0))
        type("300", into: "Band 5 frequency in hertz", table, sends: ["coalesced:setEqBandParam"])
        check("typed frequency", table.1.bands[4].freq == 300, "\(table.1.bands[4].freq)")
        type("300", into: "Band 5 frequency in hertz", table, sends: [])
        type("abc", into: "Band 5 frequency in hertz", table, sends: [])
        type("2.5", into: "Band 5 Q", table, sends: ["coalesced:setEqBandParam"])
        check("typed Q", table.1.bands[4].q == 2.5, "\(table.1.bands[4].q)")
        press("Mute band 5", table) { $0.setBandMuted(4, true) }
        press("Unmute band 5", table, after: { $0.setBandMuted(4, true) }) { $0.setBandMuted(4, false) }
        table.0.close()

        let names = ["Band 5 at 500 Hz", "Pre-gain in decibels", "EQ curve", "Band 5 gain in decibels", "Mute band 5", "Flat", "10", "20"]
        for part in 0...1 {
            let session = open(.equalizer, part) { $0.controller.beginEqSession() }
            locked(names, session, "a listening test runs")
            session.0.close()
            let follow = open(.equalizer, part) { rig in
                rig.automation.previewSet(autoFit: true, following: true, base: (rig.controller.bands, rig.controller.preGain))
            }
            locked(names.filter { $0 != "10" && $0 != "20" }, follow, "the gains follow the reference")
            let switched = sent(follow.1) { _ = follow.0.press("20") }
            check("20 bands while the gains follow", switched.last == "setEqMode", "sent \(switched)")
            follow.0.close()
        }
    }

    private func graph(_ window: (Hand, QudelixController)) {
        let (hand, controller) = window
        var before = controller.bands
        before[7] = QxEqBandValue(filter: .peak, freq: before[7].freq, gain: 0, q: 1)
        controller.bands = before
        hand.wait(0.3)
        let x = CGFloat(EQCurve.fraction(of: Double(before[7].freq)))
        let click = sent(controller) { if hand.hold("EQ curve", x: x) { hand.release() } }
        check("click on a point of the curve", click.isEmpty, "sent \(click)")
        var found = false
        let down = sent(controller) { found = hand.hold("EQ curve", x: x) }
        check("drag on the curve", found, "no curve")
        check("drag on the curve", down.isEmpty, "the press sent \(down)")
        for step in 1...4 {
            let moved = sent(controller) { hand.move(step == 4 ? 14 : 0, step == 4 ? 0 : 7) }
            check("drag on the curve", moved == ["coalesced:setEqBandParam"], "move \(step) sent \(moved)")
        }
        let still = sent(controller) { hand.move(0, 0) }
        check("drag on the curve", still.isEmpty, "sent \(still) without a change")
        let up = sent(controller) { hand.release() }
        check("drag on the curve", up.isEmpty, "the release sent \(up)")
        var after = controller.bands
        check("drag on the curve", after[7].gain > 1 && after[7].freq > before[7].freq && after[7].q == 1, "\(after[7])")
        after[7] = before[7]
        check("drag on the curve", after == before, "another band changed")
        let saved = sent(controller) { hand.wait(5.6) }
        check("five seconds after the last edit", saved == ["flush", "saveAll"], "sent \(saved)")
    }

    private func slots() {
        let window = open(.presets, 0)
        press("Load Harman", window) { $0.loadPreset(0) }
        var found = false
        let unnamed = sent(window.1) { found = window.0.press("Save the current EQ to \(window.1.presetLabel(4))") }
        check("save over a slot without a name", found, "no such control, or it is off")
        check("save over a slot without a name", unnamed.isEmpty, "sent \(unnamed) before the question was answered")
        let named = sent(window.1) { _ = window.0.press("Save the current EQ to Alder AR-5") }
        check("save over a named slot", named.isEmpty, "sent \(named) before the question was answered")
        window.0.close()
        let session = open(.presets, 0) { $0.controller.beginEqSession() }
        locked(["Load Harman", "Save the current EQ to \(session.1.presetLabel(4))"], session, "a listening test runs")
        session.0.close()
    }

    private func device() {
        let window = open(.device, 0)
        for name in ["Left channel trim", "Volume limit"] {
            let (hand, controller) = window
            var found = false
            let down = sent(controller) { found = hand.hold(name, x: 0.8) }
            check("drag \(name)", found, "no such control")
            check("drag \(name)", down.count <= 1 && down.allSatisfy { $0 == "coalesced:setVolume" }, "the press sent \(down)")
            for step in 1...3 {
                let moved = sent(controller) { hand.move(-20, 0) }
                check("drag \(name)", moved == ["coalesced:setVolume"], "move \(step) sent \(moved)")
            }
            let up = sent(controller) { hand.release() }
            check("drag \(name)", up.isEmpty, "the release sent \(up)")
        }
        press("Centre", window) { $0.setTrimLeft(0); $0.setTrimRight(0) }
        window.0.close()
    }

    private func lists() {
        func twenty(_ rig: ShotRig) {
            rig.controller.applyPreviewGroup(.b20)
            rig.controller.bands = QxEqGroup.b20.defaultFreqs.map { QxEqBandValue(filter: .peak, freq: $0, gain: 0, q: 1) }
        }
        let states: [(String, (ShotRig) -> Void)] = [
            ("free", { _ in }),
            ("the gains follow", { rig in
                rig.automation.previewSet(autoFit: true, following: true, base: (rig.controller.bands, rig.controller.preGain))
            }),
            ("a listening test runs", { $0.controller.beginEqSession() }),
            ("the EQ is off", { $0.controller.eqEnabled = false }),
        ]
        for (name, change) in states {
            let window = open(.equalizer, 1) { rig in
                twenty(rig)
                change(rig)
            }
            pull(window, beside: "Band 5 Q", by: -60, "20 bands, \(name)")
            window.0.close()
        }
        let ten = open(.equalizer, 1)
        check("ten bands fit without scrolling", ten.0.listTop == nil)
        ten.0.close()
        let slots = open(.presets, 0)
        pull(slots, beside: "More actions for Preset 5", gap: 16, by: -60, "the slots")
        slots.0.close()
    }

    private func pull(_ window: (Hand, QudelixController), beside name: String, gap beside: CGFloat = 9, by distance: CGFloat, _ what: String) {
        let before = window.0.listTop ?? -1
        let got = sent(window.1) {
            guard window.0.hold(name, x: 1, beside: beside) else { return }
            window.0.move(0, distance / 2)
            window.0.move(0, distance / 2)
            window.0.release()
            window.0.wait(0.1)
        }
        let after = window.0.listTop ?? -1
        check("the bar moves \(what)", before == 0 && after > 20, "\(before) to \(after)")
        check("the bar sends nothing, \(what)", got.isEmpty, "\(got)")
    }

    private func looking() {
        let parts: [(PopoverView.Pane, Int)] = [(.equalizer, 3), (.presets, 5), (.tune, 1), (.stage, 5), (.level, 3), (.device, 3)]
        for (pane, count) in parts {
            for part in 0..<count {
                let window = open(pane, part)
                let got = sent(window.1) { window.0.wait(0.6) }
                check("looking at \(pane.rawValue), part \(part)", got.isEmpty, "sent \(got)")
                window.0.close()
            }
        }
    }
}
#endif
