import AppKit
import SwiftUI

enum Metric {
    static let width: CGFloat = 440
    static let header: CGFloat = 64
    static let volume: CGFloat = 36
    static let tabs: CGFloat = 32
    static let strip: CGFloat = 48
    static let pane: CGFloat = 508
    static let bar: CGFloat = 36
    static let margin: CGFloat = 16
    static let gap: CGFloat = 8
    static let content: CGFloat = 408
    static let control: CGFloat = 26
    static let row: CGFloat = 28
    static let height: CGFloat = header + volume + tabs + strip + pane + bar
}

enum Motion {
    static let wipe = Animation.easeOut(duration: 0.12)
    static let morph = Animation.easeOut(duration: 0.18)
}

private struct MotionModifier<V: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduced
    let animation: Animation
    let value: V

    func body(content: Content) -> some View {
        content.animation(reduced ? nil : animation, value: value)
    }
}

private struct FocusFrame: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        content.overlay {
            if active {
                Rectangle().inset(by: -3).strokeBorder(Tone.text, lineWidth: 2).allowsHitTesting(false)
            }
        }
    }
}

enum Num {
    static func plain(_ value: Double, _ places: Int = 1) -> String {
        guard value.isFinite else { return "–" }
        let scale = pow(10, Double(places))
        let rounded = (value * scale).rounded() / scale + 0
        return String(format: "%.\(places)f", rounded).replacingOccurrences(of: "-", with: "−")
    }

    static func signed(_ value: Double, _ places: Int = 1) -> String {
        guard value.isFinite else { return "–" }
        return DisplayFormat.signed(value, decimals: places)
    }

    static func percent(_ share: Double) -> String { plain(share * 100, 0) + "%" }

    static func hz(_ value: Double) -> (number: String, unit: String) {
        guard value.isFinite else { return ("–", "Hz") }
        guard value >= 999.5 else { return (plain(value, 0), "Hz") }
        let kilo = value / 1000
        let places = kilo >= 10 ? 1 : 2
        var text = plain(kilo, places)
        while text.contains("."), text.hasSuffix("0") || text.hasSuffix(".") { text.removeLast() }
        return (text, "kHz")
    }
}

extension View {
    func motion<V: Equatable>(_ animation: Animation, value: V) -> some View {
        modifier(MotionModifier(animation: animation, value: value))
    }

    func focusFrame(_ active: Bool) -> some View {
        modifier(FocusFrame(active: active))
    }
}

struct BlockButtonStyle: ButtonStyle {
    enum Kind { case outline, solid, ink, inverse, plain }

    var kind: Kind = .outline
    var height: CGFloat = Metric.control
    var fills = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        Plate(configuration: configuration, kind: kind, height: height, fills: fills, enabled: enabled)
    }

    private struct Plate: View {
        let configuration: ButtonStyleConfiguration
        let kind: Kind
        let height: CGFloat
        let fills: Bool
        let enabled: Bool
        @State private var hovering = false

        private var pressed: Bool { configuration.isPressed && enabled }
        private var hot: Bool { hovering && enabled }

        private var foreground: Tone {
            switch kind {
            case .solid: return enabled ? .inverse : .muted
            case .outline, .plain: return enabled ? (pressed && kind == .outline ? .inverse : .text) : .muted
            case .ink: return pressed ? .text : .key
            case .inverse: return pressed ? .text : .inverse
            }
        }

        private var background: Tone? {
            switch kind {
            case .solid: return enabled ? (pressed || hot ? .secondary : .text) : .raised
            case .outline: return pressed ? .text : (hot ? .raised : nil)
            case .ink: return pressed ? .key : nil
            case .inverse: return pressed ? .inverse : nil
            case .plain: return nil
            }
        }

        private var border: Tone? {
            switch kind {
            case .solid: return enabled ? nil : .rule
            case .outline: return enabled ? .edge : .rule
            case .ink: return enabled ? .key : nil
            case .inverse: return .inverse
            case .plain: return nil
            }
        }

        var body: some View {
            configuration.label
                .font(Face.label)
                .lineLimit(1)
                .foregroundStyle(foreground)
                .opacity(kind == .ink && !enabled ? 0.75 : 1)
                .padding(.horizontal, kind == .plain ? 0 : 10)
                .frame(maxWidth: fills ? .infinity : nil)
                .frame(height: height)
                .background { if let background { Rectangle().fill(background) } }
                .overlay { if let border { Rectangle().strokeBorder(border, lineWidth: kind == .ink ? 1.5 : 1) } }
                .overlay(alignment: .bottom) {
                    if kind == .plain {
                        Rectangle().fill(hot || pressed ? Tone.text : Tone.edge).frame(height: 1).offset(y: -(height - 14) / 2)
                    }
                }
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}

extension ButtonStyle where Self == BlockButtonStyle {
    static var block: BlockButtonStyle { BlockButtonStyle() }
    static func block(_ kind: BlockButtonStyle.Kind, height: CGFloat = Metric.control, fills: Bool = false) -> BlockButtonStyle {
        BlockButtonStyle(kind: kind, height: height, fills: fills)
    }
}

struct BlockButton: View {
    let title: String
    let kind: BlockButtonStyle.Kind
    let height: CGFloat
    let fills: Bool
    let spoken: String
    let action: () -> Void

    init(_ title: String, _ kind: BlockButtonStyle.Kind = .outline, height: CGFloat = Metric.control, fills: Bool = false,
         spoken: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.kind = kind
        self.height = height
        self.fills = fills
        self.spoken = spoken ?? title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(verbatim: title.uppercased()).accessibilityLabel(Text(verbatim: spoken))
        }
        .buttonStyle(.block(kind, height: height, fills: fills))
    }
}

struct BareButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension ButtonStyle where Self == BareButtonStyle {
    static var bare: BareButtonStyle { BareButtonStyle() }
}

struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration)
    }

    private struct Row: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { Rectangle().fill(configuration.isPressed ? Tone.raised : hovering && enabled ? Tone.panel : Tone.stage) }
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}

struct BusyMark: View {
    var body: some View {
        ProgressView().controlSize(.small).accessibilityLabel(Text("Working"))
    }
}

struct StateSquare: View {
    let isOn: Bool
    var tone: Tone = .text

    var body: some View {
        Rectangle()
            .strokeBorder(tone, lineWidth: 1.5)
            .background { if isOn { Rectangle().fill(tone) } }
            .frame(width: 9, height: 9)
            .accessibilityHidden(true)
    }
}

struct BlockToggleStyle: ToggleStyle {
    var height: CGFloat = Metric.control
    var framed = true
    var filled = true
    @Environment(\.isEnabled) private var enabled

    @ViewBuilder
    private func face(_ configuration: Configuration) -> some View {
        let square = StateSquare(isOn: configuration.isOn,
                                 tone: !enabled ? .muted : framed && filled && configuration.isOn ? .inverse : .text)
        if framed {
            Button { configuration.isOn.toggle() } label: {
                HStack(spacing: 7) { square; configuration.label }
            }
            .buttonStyle(.block(configuration.isOn && filled ? .solid : .outline, height: height))
        } else {
            Button { configuration.isOn.toggle() } label: {
                HStack(spacing: 9) {
                    square
                    configuration.label
                        .font(Face.caption)
                        .foregroundStyle(enabled ? Tone.text : Tone.muted)
                }
                .frame(minHeight: height)
                .contentShape(Rectangle())
            }
            .buttonStyle(.bare)
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        face(configuration)
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

struct BlockToggle: View {
    let title: String
    @Binding var isOn: Bool
    let height: CGFloat
    let framed: Bool
    let filled: Bool
    let spoken: String

    init(_ title: String, isOn: Binding<Bool>, height: CGFloat = Metric.control, framed: Bool = true, filled: Bool = true,
         spoken: String? = nil) {
        self.title = title
        _isOn = isOn
        self.height = height
        self.framed = framed
        self.filled = filled
        self.spoken = spoken ?? title
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(verbatim: framed ? title.uppercased() : title).accessibilityLabel(Text(verbatim: spoken))
        }
        .toggleStyle(BlockToggleStyle(height: height, framed: framed, filled: filled))
    }
}

struct Segment<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let items: [(value: Value, label: String)]
    var height: CGFloat = Metric.control
    @Environment(\.isEnabled) private var enabled

    init(_ title: String, selection: Binding<Value>, items: [(value: Value, label: String)], height: CGFloat = Metric.control) {
        self.title = title
        _selection = selection
        self.items = items
        self.height = height
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.value) { item in
                let on = item.value == selection
                Button { if !on { selection = item.value } } label: {
                    Text(verbatim: item.label.uppercased())
                        .accessibilityLabel(Text(verbatim: item.label))
                        .font(Face.label)
                        .lineLimit(1)
                        .foregroundStyle(on ? (enabled ? Tone.inverse : Tone.muted) : enabled ? Tone.secondary : Tone.muted)
                        .frame(maxWidth: .infinity)
                        .frame(height: height)
                        .background { if on { Rectangle().fill(enabled ? Tone.text : Tone.raised) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.bare)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .overlay { Rectangle().strokeBorder(enabled ? Tone.edge : Tone.rule, lineWidth: 1).allowsHitTesting(false) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: title))
    }
}

struct InkSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step = 0.5
    var keyStep: Double?
    var origin: Double?
    var reset: Double?
    var ink: Region?
    var axis: Axis = .horizontal
    var small = false
    var onSolid = false
    var dim = false
    var format: (Double) -> String = { Num.plain($0) }
    var onEditing: (Bool) -> Void = { _ in }

    @FocusState private var focused: Bool
    @GestureState private var dragging = false
    @State private var grip: CGFloat?
    @Environment(\.isEnabled) private var enabled

    private var track: CGFloat { axis == .vertical ? 14 : small ? 6 : 10 }
    private var cap: CGSize {
        axis == .vertical ? CGSize(width: 24, height: 5) : small ? CGSize(width: 5, height: 14) : CGSize(width: 6, height: 20)
    }
    private var neutral: Double { min(max(origin ?? range.lowerBound, range.lowerBound), range.upperBound) }

    private func fraction(_ v: Double) -> CGFloat {
        guard v.isFinite else { return 0 }
        return CGFloat((min(max(v, range.lowerBound), range.upperBound) - range.lowerBound) / (range.upperBound - range.lowerBound))
    }

    private func set(_ raw: Double) {
        let stepped = (raw / step).rounded() * step + 0
        let next = min(max(stepped, range.lowerBound), range.upperBound)
        if next != value { value = next }
    }

    private var stride: Double { keyStep ?? step }

    private func nudge(_ direction: Double, _ press: KeyPress) -> KeyPress.Result {
        set(value + direction * stride * (press.modifiers.contains(.shift) ? 6 : 1))
        return .handled
    }

    private func restore() {
        if let reset { set(reset) }
    }

    var body: some View {
        Canvas { context, size in
            let length = axis == .vertical ? size.height : size.width
            let across = axis == .vertical ? size.width : size.height
            let half = (axis == .vertical ? cap.height : cap.width) / 2
            let travel = max(length - half * 2, 1)
            func place(_ v: Double) -> CGFloat {
                let f = fraction(v)
                return half + travel * (axis == .vertical ? 1 - f : f)
            }
            func bar(_ from: CGFloat, _ to: CGFloat, _ thickness: CGFloat) -> Path {
                let low = min(from, to), high = max(from, to), side = (across - thickness) / 2
                return Path(axis == .vertical
                    ? CGRect(x: side, y: low, width: thickness, height: high - low)
                    : CGRect(x: low, y: side, width: high - low, height: thickness))
            }
            let mark = onSolid ? Tone.inverse : enabled && !dim ? Tone.text : Tone.muted
            context.fill(bar(0, length, track), with: .style(onSolid ? Tone.inverseTrack : Tone.raised))
            let zero = origin == nil ? (axis == .vertical ? length : 0) : place(neutral)
            if let ink, enabled {
                context.fill(bar(zero, place(value), track), with: .style(ink.ink))
            } else {
                context.fill(bar(zero, place(value), track), with: .style(mark))
            }
            if origin != nil {
                context.fill(bar(zero - 0.5, zero + 0.5, track + 8), with: .style(onSolid ? Tone.inverse : Tone.edge))
            }
            context.fill(bar(place(value) - half, place(value) + half, axis == .vertical ? cap.width : cap.height), with: .style(mark))
        }
        .contentShape(Rectangle())
        .overlay {
            GeometryReader { geo in
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .updating($dragging) { _, held, _ in held = true }
                        .onChanged { drag in
                            focused = true
                            let length = axis == .vertical ? geo.size.height : geo.size.width
                            let half = (axis == .vertical ? cap.height : cap.width) / 2
                            let travel = max(length - half * 2, 1)
                            let point = axis == .vertical ? length - drag.location.y : drag.location.x
                            if grip == nil {
                                let off = point - half - fraction(value) * travel
                                grip = abs(off) <= 10 ? off : 0
                                if abs(off) <= 10 { return }
                            }
                            let f = min(max((point - half - (grip ?? 0)) / travel, 0), 1)
                            set(range.lowerBound + Double(f) * (range.upperBound - range.lowerBound))
                        })
                    .simultaneousGesture(TapGesture(count: 2).onEnded { restore() })
            }
        }
        .onChange(of: dragging) {
            if !dragging { grip = nil }
            onEditing(dragging)
        }
        .focusable(enabled, interactions: .edit)
        .focused($focused)
        .focusEffectDisabled()
        .focusFrame(focused)
        .onKeyPress(keys: [.leftArrow, .downArrow], phases: [.down, .repeat]) { nudge(-1, $0) }
        .onKeyPress(keys: [.rightArrow, .upArrow], phases: [.down, .repeat]) { nudge(1, $0) }
        .onDeleteCommand(perform: reset == nil ? nil : { restore() })
        .sensoryFeedback(.alignment, trigger: value == neutral) { _, now in now && dragging && origin != nil }
        .accessibilityRepresentation {
            if reset == nil {
                spokenSlider
            } else {
                spokenSlider.accessibilityAction(named: Text("Reset")) { restore() }
            }
        }
    }

    private var spokenSlider: some View {
        Slider(value: Binding(get: { value }, set: { set($0) }), in: range, step: stride) { Text(verbatim: title) }
            .accessibilityValue(Text(verbatim: format(value)))
    }
}

struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step = 0.5
    var keyStep: Double?
    var origin: Double?
    var reset: Double?
    var ink: Region?
    var unit = ""
    var labelWidth: CGFloat = 96
    var valueWidth: CGFloat = 72
    var help = ""
    var format: (Double) -> String = { Num.plain($0) }
    var onEditing: (Bool) -> Void = { _ in }
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        HStack(spacing: 10) {
            Text(verbatim: title.uppercased())
                .font(Face.label)
                .foregroundStyle(enabled ? Tone.secondary : Tone.muted)
                .lineLimit(1)
                .frame(width: labelWidth, alignment: .leading)
                .accessibilityHidden(true)
            InkSlider(title: title, value: $value, range: range, step: step, keyStep: keyStep, origin: origin, reset: reset, ink: ink,
                      format: { unit.isEmpty ? format($0) : format($0) + " " + unit }, onEditing: onEditing)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: format(value)).font(Face.value).foregroundStyle(enabled ? Tone.text : Tone.muted)
                if !unit.isEmpty { Text(verbatim: unit.uppercased()).font(Face.data).foregroundStyle(Tone.muted) }
            }
            .lineLimit(1)
            .fixedSize()
            .frame(width: valueWidth, alignment: .trailing)
            .accessibilityHidden(true)
        }
        .frame(height: Metric.row)
        .help(help)
    }
}

struct BlockField: View {
    let title: String
    @Binding var text: String
    var prompt = ""
    var secure = false
    var height: CGFloat = Metric.row
    var onSubmit: () -> Void = {}
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Group {
            if secure {
                SecureField(title, text: $text, prompt: Text(verbatim: ""))
            } else {
                TextField(title, text: $text, prompt: Text(verbatim: ""))
            }
        }
        .overlay(alignment: .leading) {
            if text.isEmpty {
                Text(verbatim: prompt).lineLimit(1).foregroundStyle(Tone.muted).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .textFieldStyle(.plain)
        .labelsHidden()
        .font(Face.body)
        .foregroundStyle(enabled ? Tone.text : Tone.muted)
        .focused($focused)
        .focusEffectDisabled()
        .onSubmit(onSubmit)
        .padding(.horizontal, 9)
        .frame(height: height)
        .background { Rectangle().fill(Tone.raised) }
        .overlay { Rectangle().strokeBorder(focused ? Tone.text : Tone.edge, lineWidth: focused ? 2 : 1).allowsHitTesting(false) }
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityHint(Text(verbatim: text.isEmpty ? prompt : ""))
    }
}

final class ScrubView: NSView {
    var click: () -> Void = {}
    var scrub: (Double) -> Void = { _ in }
    var enabled = true { didSet { if enabled != oldValue { window?.invalidateCursorRects(for: self) } } }
    var ended: () -> Void = {}
    private var start: CGFloat?
    private var steps = 0.0
    private var moved = false

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func isAccessibilityElement() -> Bool { false }

    override func resetCursorRects() {
        if enabled { addCursorRect(bounds, cursor: .resizeUpDown) }
    }

    private func finish() {
        let dragged = start != nil && moved
        start = nil
        moved = false
        if dragged { ended() }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil, start != nil, moved { ended() }
    }

    override func mouseDown(with event: NSEvent) {
        finish()
        start = enabled ? event.locationInWindow.y : nil
        steps = 0
        moved = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let next = Double(((event.locationInWindow.y - start) / 4).rounded(.towardZero))
        guard next != steps else { return }
        let change = next - steps
        steps = next
        moved = true
        scrub(change)
    }

    override func mouseUp(with event: NSEvent) {
        let isClick = start != nil && !moved && bounds.contains(convert(event.locationInWindow, from: nil))
        finish()
        if isClick { click() }
    }
}

struct ScrubArea: NSViewRepresentable {
    let help: String
    let click: () -> Void
    let scrub: (Double) -> Void
    var ended: () -> Void = {}

    func makeNSView(context: Context) -> ScrubView { ScrubView() }

    func updateNSView(_ view: ScrubView, context: Context) {
        view.click = click
        view.scrub = scrub
        view.ended = ended
        view.enabled = context.environment.isEnabled
        view.toolTip = help.isEmpty ? nil : help
    }
}

struct ReadoutField: View {
    let title: String
    let shown: String
    let unit: String
    let spoken: String
    let entry: String
    var help = ""
    let commit: () -> (Double) -> Void
    let read: (_ typed: String, _ shown: String) -> Double?
    let nudge: (Double) -> Void
    var dragEnded: (() -> Void)?
    @State private var text: String?
    @State private var started: (entry: String, commit: (Double) -> Void)?
    @State private var returnsFocus = false
    @FocusState private var typing: Bool
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var enabled

    private func begin() {
        guard enabled, text == nil else { return }
        started = (entry, commit())
        text = entry
    }

    private func finish(_ keep: Bool, byKey: Bool = false) {
        guard let written = text else { return }
        returnsFocus = byKey
        text = nil
        let session = started
        started = nil
        if keep, let session, let value = read(written, session.entry) {
            session.commit(value)
        }
    }

    private func step(_ direction: Double, _ press: KeyPress) -> KeyPress.Result {
        nudge(direction * (press.modifiers.contains(.shift) ? 6 : 1))
        return .handled
    }

    @ViewBuilder private var face: some View {
        if text != nil {
            TextField(title, text: Binding(get: { text ?? "" }, set: { text = $0 }))
                .textFieldStyle(.plain)
                .labelsHidden()
                .font(Face.readout)
                .focused($typing)
                .focusEffectDisabled()
                .onSubmit { finish(true, byKey: true) }
                .onExitCommand { finish(false, byKey: true) }
                .onAppear { typing = true }
                .onDisappear { finish(true) }
                .onChange(of: typing) { if !typing { finish(true) } }
                .accessibilityLabel(Text(verbatim: title))
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(verbatim: shown).font(Face.readout)
                Text(verbatim: unit.uppercased()).font(Face.label)
            }
            .fixedSize()
            .overlay { ScrubArea(help: help, click: begin, scrub: nudge, ended: { dragEnded?() }) }
            .focusable(enabled, interactions: .edit)
            .focused($focused)
            .focusEffectDisabled()
            .focusFrame(focused)
            .onAppear {
                if returnsFocus { focused = true }
                returnsFocus = false
            }
            .onKeyPress(keys: [.leftArrow, .downArrow], phases: [.down, .repeat]) { step(-1, $0) }
            .onKeyPress(keys: [.rightArrow, .upArrow], phases: [.down, .repeat]) { step(1, $0) }
            .onKeyPress(.return) { begin(); return .handled }
            .accessibilityRepresentation {
                Slider(value: Binding(get: { 0.5 }, set: { nudge($0 > 0.5 ? 1 : -1) }), in: 0...1, step: 0.1) { Text(verbatim: title) }
                    .accessibilityValue(Text(verbatim: spoken))
                    .accessibilityAction(named: Text("Type a value")) { begin() }
            }
        }
    }

    var body: some View {
        face.frame(height: 48)
    }
}

struct BlockMenu<Content: View>: View {
    let title: String
    let value: String
    var kind: BlockButtonStyle.Kind = .outline
    var height: CGFloat = Metric.control
    var fills = false
    var caps = true
    @ViewBuilder let content: () -> Content

    var body: some View {
        Menu(content: content) {
            HStack(spacing: 6) {
                Text(verbatim: caps ? value.uppercased() : value).lineLimit(1).truncationMode(.tail)
                if fills { Spacer(minLength: 4) }
                Text(verbatim: "▾")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: title))
            .accessibilityValue(Text(verbatim: value))
        }
        .menuStyle(.button)
        .buttonStyle(.block(kind, height: height, fills: fills))
        .menuIndicator(.hidden)
    }
}

struct Fold<Content: View>: View {
    let title: String
    var summary = ""
    @Binding var isOpen: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { isOpen.toggle() } label: {
                HStack(spacing: 8) {
                    Text(verbatim: isOpen ? "−" : "+").font(Face.label).foregroundStyle(Tone.text).frame(width: 10)
                    Text(verbatim: title.uppercased()).font(Face.label).foregroundStyle(Tone.text).fixedSize()
                    Spacer(minLength: 8)
                    if !isOpen {
                        Text(verbatim: summary).font(Face.note).foregroundStyle(Tone.muted).lineLimit(1)
                    }
                }
                .frame(height: Metric.row)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: title))
                .accessibilityValue(Text(isOpen ? "Expanded" : "Collapsed"))
            }
            .buttonStyle(RowButtonStyle())
            .overlay(alignment: .top) { Rectangle().fill(Tone.rule).frame(height: 1) }
            if isOpen { content() }
        }
    }
}

struct SectionHeader: View {
    let title: String
    var trailing = ""

    var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: title.uppercased()).font(Face.label).foregroundStyle(Tone.muted).fixedSize()
                .accessibilityLabel(Text(verbatim: title))
            Rectangle().fill(Tone.rule).frame(height: 1)
            if !trailing.isEmpty {
                Text(verbatim: trailing).font(Face.note).foregroundStyle(Tone.muted).lineLimit(1)
            }
        }
        .frame(height: 18)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

struct EmptyState: View {
    let headline: String
    let message: String
    var action = ""
    var perform: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: headline.uppercased()).font(Face.device).foregroundStyle(Tone.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(Text(verbatim: headline))
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: message).font(Face.body).foregroundStyle(Tone.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !action.isEmpty {
                BlockButton(action, .solid, height: 36, action: perform).padding(.top, 4)
            }
        }
        .frame(maxWidth: 340, alignment: .leading)
    }
}

struct NoteBlock<Actions: View>: View {
    let text: String
    let close: (() -> Void)?
    let closeName: String
    let actions: Actions

    init(_ text: String, closeName: String = "Close message", close: (() -> Void)? = nil,
         @ViewBuilder actions: () -> Actions) {
        self.text = text
        self.closeName = closeName
        self.close = close
        self.actions = actions()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Text(verbatim: text)
                    .font(Face.caption)
                    .foregroundStyle(Tone.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let close {
                    Button(action: close) {
                        Text(verbatim: "✕")
                            .font(Face.label)
                            .foregroundStyle(Tone.text)
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                            .accessibilityLabel(Text(verbatim: closeName))
                    }
                    .buttonStyle(.bare)
                }
            }
            if Actions.self != EmptyView.self {
                HStack(spacing: 8) { actions }
                    .buttonStyle(.block(.outline, height: 22))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background { Rectangle().fill(Tone.raised) }
    }
}

extension NoteBlock where Actions == EmptyView {
    init(_ text: String, closeName: String = "Close message", close: (() -> Void)? = nil) {
        self.init(text, closeName: closeName, close: close) { EmptyView() }
    }
}

struct RegionStrip: View {
    var cutoffHz: Double?
    var height: CGFloat = 18
    var named = true

    static func position(_ hz: Double) -> CGFloat {
        guard hz.isFinite, hz > 0 else { return 0 }
        return CGFloat(min(max(log10(hz / 20) / 3, 0), 1))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ForEach(Region.allCases) { region in
                    let from = Self.position(region.lower) * geo.size.width
                    let to = Self.position(region.upper) * geo.size.width
                    let cut = cutoffHz.map { $0 <= region.lower } ?? false
                    Rectangle().fill(region.ink)
                        .overlay {
                            if named && !cut {
                                Text(verbatim: region.name).font(Face.region).foregroundStyle(Tone.key).fixedSize()
                            }
                        }
                        .frame(width: to - from, height: height)
                        .offset(x: from)
                }
                if let cutoffHz, cutoffHz < 20000 {
                    let from = Self.position(cutoffHz) * geo.size.width
                    Rectangle().fill(Tone.stage)
                        .overlay(alignment: .leading) { Rectangle().fill(Tone.text).frame(width: 2) }
                        .overlay { Rectangle().strokeBorder(Tone.edge, lineWidth: 1) }
                        .frame(width: geo.size.width - from, height: height)
                        .offset(x: from)
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct BlockMeter: View {
    let level: Double?
    var floor = -60.0
    var mark: Double?
    var count = 28
    var block = CGSize(width: 8, height: 7)
    var gap: CGFloat = 2

    static func lit(_ db: Double?, floor: Double, count: Int) -> Int {
        guard let db, db.isFinite else { return 0 }
        return min(max(Int(((db - floor) / -floor * Double(count)).rounded()), 0), count)
    }

    static func tone(_ i: Int, lit on: Int) -> Tone { i < on ? .text : .raised }

    private func lit(_ db: Double?) -> Int { Self.lit(db, floor: floor, count: count) }

    var body: some View {
        Canvas { context, _ in
            let on = lit(level)
            for i in 0..<count {
                let rect = CGRect(x: CGFloat(i) * (block.width + gap), y: 0, width: block.width, height: block.height)
                context.fill(Path(rect), with: .style(Self.tone(i, lit: on)))
            }
            if let mark {
                let x = CGFloat(lit(mark)) * (block.width + gap) - gap / 2
                context.fill(Path(CGRect(x: x - 0.5, y: 0, width: 1, height: block.height)), with: .style(Tone.edge))
            }
        }
        .frame(width: CGFloat(count) * (block.width + gap) - gap, height: block.height)
        .accessibilityHidden(true)
    }
}

struct InkThumbnail: View {
    let bands: [QxEqBandValue]
    var span = 9.0

    var body: some View {
        Canvas { context, size in
            let points = max(Int(size.width), 2)
            let curve = EQCurve.response(bands: bands, preGain: 0, count: points)
            let middle = size.height / 2
            func y(_ db: Double) -> CGFloat { middle - CGFloat(min(max(db.isFinite ? db : 0, -span), span) / span) * (middle - 1) }
            var line = Path(), area = Path()
            area.move(to: CGPoint(x: 0, y: middle))
            for (i, db) in curve.enumerated() {
                let point = CGPoint(x: CGFloat(i) / CGFloat(points - 1) * size.width, y: y(db))
                if i == 0 { line.move(to: point) } else { line.addLine(to: point) }
                area.addLine(to: point)
            }
            area.addLine(to: CGPoint(x: size.width, y: middle))
            area.closeSubpath()
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .style(Tone.panel))
            for region in Region.allCases {
                let from = RegionStrip.position(region.lower) * size.width
                let to = RegionStrip.position(region.upper) * size.width
                var slice = context
                slice.clip(to: Path(CGRect(x: from, y: 0, width: to - from, height: size.height)))
                slice.fill(area, with: .style(region.ink))
            }
            context.fill(Path(CGRect(x: 0, y: middle - 0.5, width: size.width, height: 1)), with: .style(Tone.edge))
            context.stroke(line, with: .style(Tone.text), lineWidth: 1.2)
        }
        .accessibilityHidden(true)
    }
}

struct InkBar: View {
    let value: Double
    let limit: Double
    var ink: Region?
    var height: CGFloat = 8

    var body: some View {
        Canvas { context, size in
            let middle = size.width / 2
            let share = CGFloat(min(max((value.isFinite ? value : 0) / max(limit, 0.001), -1), 1))
            let end = middle + share * middle
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .style(Tone.raised))
            let filled = Path(CGRect(x: min(middle, end), y: 0, width: abs(end - middle), height: size.height))
            if let ink { context.fill(filled, with: .style(ink.ink)) } else { context.fill(filled, with: .style(Tone.text)) }
            context.fill(Path(CGRect(x: middle - 0.5, y: 0, width: 1, height: size.height)), with: .style(Tone.edge))
            context.fill(Path(CGRect(x: min(max(end - 1.5, 0), size.width - 3), y: 0, width: 3, height: size.height)), with: .style(Tone.text))
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct PaneLink {
    var open: @MainActor (PopoverView.Pane, Int) -> Void = { _, _ in }
}

private struct PaneLinkKey: EnvironmentKey { static let defaultValue = PaneLink() }

extension EnvironmentValues {
    var paneLink: PaneLink {
        get { self[PaneLinkKey.self] }
        set { self[PaneLinkKey.self] = newValue }
    }
}

extension View {
    func printed() -> some View {
        foregroundStyle(Tone.text)
            .font(Face.body)
            .tint(Tone.text)
            .background { Rectangle().fill(Tone.stage).ignoresSafeArea() }
    }
}
