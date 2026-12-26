import SwiftUI

struct SlotOverwriteConfirmation: ViewModifier {
    @EnvironmentObject var controller: QudelixController
    @Binding var pending: Int?

    func body(content: Content) -> some View {
        content.confirmationDialog(Text(PresetsView.overwriteTitle(
                                       name: pending.flatMap { controller.presetNames[$0] })),
                                   isPresented: Binding(
                                       get: { pending != nil },
                                       set: { if !$0 { pending = nil } }),
                                   titleVisibility: .visible,
                                   presenting: pending) { slot in
            Button(PresetsView.saveHereLabel, role: .destructive) {
                controller.savePreset(slot)
                pending = nil
            }
            Button("Cancel", role: .cancel) { pending = nil }
        } message: { slot in
            Text(verbatim: PresetsView.overwriteMessage(
                slot: slot, name: controller.presetNames[slot]))
        }
    }
}

extension View {
    func slotOverwriteConfirmation(_ pending: Binding<Int?>) -> some View {
        modifier(SlotOverwriteConfirmation(pending: pending))
    }
}

struct SlotEntries: View {
    let pick: (Int) -> Void
    @EnvironmentObject private var controller: QudelixController

    init(_ pick: @escaping (Int) -> Void) {
        self.pick = pick
    }

    var body: some View {
        ForEach(0..<QudelixController.presetCount, id: \.self) { slot in
            Button { pick(slot) } label: {
                Text(verbatim: controller.presetLabel(slot))
            }
        }
    }
}

struct SlotMenu: View {
    let title: String
    let kind: BlockButtonStyle.Kind
    let height: CGFloat
    let pick: (Int) -> Void
    @EnvironmentObject private var controller: QudelixController

    init(title: String, kind: BlockButtonStyle.Kind = .outline, height: CGFloat = Metric.control,
         pick: @escaping (Int) -> Void) {
        self.title = title
        self.kind = kind
        self.height = height
        self.pick = pick
    }

    var body: some View {
        Menu {
            SlotEntries(pick).environmentObject(controller)
        } label: {
            Text(verbatim: title.uppercased()).accessibilityLabel(Text(verbatim: title))
        }
        .menuStyle(.button)
        .buttonStyle(.block(kind, height: height))
        .menuIndicator(.hidden)
        .fixedSize()
    }
}
