import SwiftUI

struct HitTargetLayout: Layout {
    let minimumSide: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews,
                      cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(.unspecified) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        guard let button = subviews.first else { return }
        let natural = button.sizeThatFits(.unspecified)
        button.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center,
                     proposal: ProposedViewSize(width: max(natural.width, minimumSide),
                                                height: max(natural.height, minimumSide)))
    }
}

struct GlyphButton<Label: View>: View {
    let action: () -> Void
    let label: Label

    init(action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.action = action
        self.label = label()
    }

    var body: some View {
        HitTargetLayout(minimumSide: 20) {
            Button(action: action) {
                label.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.borderless)
        }
    }
}
