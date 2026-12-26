import AppKit
import SwiftUI

struct ListSpan: Equatable {
    var offset: CGFloat = 0
    var content: CGFloat = 0

    static let shortest: CGFloat = 24

    func bar(in height: CGFloat) -> (top: CGFloat, length: CGFloat)? {
        guard height > 0, content > height + 1 else { return nil }
        let length = max(min(Self.shortest, height), height * height / content)
        let share = min(max(offset / (content - height), 0), 1)
        return (share * (height - length), length)
    }

    func offset(forBarTop top: CGFloat, in height: CGFloat) -> CGFloat? {
        guard let bar = bar(in: height), height > bar.length else { return nil }
        return min(max(top / (height - bar.length), 0), 1) * (content - height)
    }
}

@MainActor
private final class ListReach: ObservableObject {
    @Published var span = ListSpan()
    weak var marker: NSView?
    var grabbed: CGFloat?

    func scroll(to top: CGFloat) {
        guard let scroll = marker?.enclosingScrollView else { return }
        scroll.contentView.scroll(to: CGPoint(x: scroll.contentView.bounds.minX, y: top))
        scroll.reflectScrolledClipView(scroll.contentView)
    }
}

private struct ListMarker: NSViewRepresentable {
    let reach: ListReach

    private final class Marker: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func isAccessibilityElement() -> Bool { false }
    }

    func makeNSView(context: Context) -> NSView {
        let view = Marker()
        reach.marker = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { reach.marker = view }
}

private struct ListBar: View {
    @ObservedObject var reach: ListReach
    let inset: CGFloat

    var body: some View {
        GeometryReader { box in
            if let bar = reach.span.bar(in: box.size.height) {
                ZStack(alignment: .top) {
                    Rectangle().fill(Tone.rule)
                    Rectangle().fill(Tone.secondary).frame(height: bar.length).offset(y: bar.top)
                }
                .frame(width: 4, height: box.size.height)
                .frame(width: 12)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { pull($0, bar: bar, height: box.size.height) }
                    .onEnded { _ in reach.grabbed = nil })
                .offset(x: box.size.width - 8 + inset)
            }
        }
        .accessibilityHidden(true)
    }

    private func pull(_ drag: DragGesture.Value, bar: (top: CGFloat, length: CGFloat), height: CGFloat) {
        let start = drag.startLocation.y
        let held = reach.grabbed ?? (start >= bar.top && start <= bar.top + bar.length ? start - bar.top : bar.length / 2)
        reach.grabbed = held
        if let top = reach.span.offset(forBarTop: drag.location.y - held, in: height) { reach.scroll(to: top) }
    }
}

struct ListScroll<Content: View>: View {
    var inset: CGFloat = 0
    @ViewBuilder let content: () -> Content
    @Namespace private var space
    @State private var reach = ListReach()

    var body: some View {
        ScrollView {
            content()
                .background(ListMarker(reach: reach))
                .onGeometryChange(for: ListSpan.self) { box in
                    let frame = box.frame(in: .named(space))
                    return ListSpan(offset: -frame.minY, content: frame.height)
                } action: { reach.span = $0 }
        }
        .scrollIndicators(.never)
        .coordinateSpace(name: space)
        .overlay { ListBar(reach: reach, inset: inset) }
    }
}
