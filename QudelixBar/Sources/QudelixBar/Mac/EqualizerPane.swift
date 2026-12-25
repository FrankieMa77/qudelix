import SwiftUI

struct EqualizerPane: View {
    @Binding var part: Int
    @Binding var selected: Int?
    @Binding var editing: Int?
    @EnvironmentObject private var controller: QudelixController
    @EnvironmentObject private var automation: EqAutomation
    @State private var confirmingSave: Int?

    var body: some View {
        let writable = controller.eqControlsEnabled
        let shown = EQBands.shown(controller.bands, selected: selected, count: controller.bandCount)
        let session = controller.byEarSessionActive
        let locked = !controller.eqEnabled || automation.following || session
        VStack(spacing: 0) {
            graph(tagBand: part == 1 ? shown : nil, session: session)
            RegionStrip()
            if part == 1 {
                EQTable(selected: $selected, editing: $editing, shown: shown, locked: locked)
            } else {
                inspector(shown, locked: locked)
                if part == 2 {
                    AutomationPanel(reference: true)
                } else {
                    EQFaders(selected: $selected, editing: $editing, shown: shown, locked: locked)
                    AutomationPanel()
                    Color.clear.frame(height: 6)
                }
            }
            EQPreGainRow()
            EQViewBar(part: $part, writable: writable) { saveToSlot($0) }
            Color.clear.frame(height: 6)
        }
        .frame(width: Metric.width, height: Metric.pane, alignment: .top)
        .slotOverwriteConfirmation($confirmingSave)
        .onChange(of: editing) { controller.holdUndoStep(editing != nil) }
        .onDisappear {
            editing = nil
            controller.holdUndoStep(false)
        }
    }

    @ViewBuilder
    private func inspector(_ shown: Int?, locked: Bool) -> some View {
        if let shown, controller.bands.indices.contains(shown) {
            EQInspector(index: shown, band: controller.bands[shown], editing: $editing,
                        following: automation.following, locked: locked)
        } else {
            Color.clear.frame(height: 80)
        }
    }

    private func graph(tagBand: Int?, session: Bool) -> some View {
        let lines = AutomationReadout.lines(AutomationReadout.inputs(automation, controller))
        let readOnly = automation.following || session
        let zero: ((Int) -> Void)? = readOnly ? nil : { controller.zeroBand($0) }
        let change: ((Int, QxEqBandValue) -> Void)? = readOnly
            ? nil : { controller.updateBand($0, $1) }
        return EQCurveView(bands: controller.bands,
                           preGain: controller.preGain,
                           highlighted: editing,
                           requested: lines.reference == nil ? controller.requestedCorrection : nil,
                           reference: lines.reference,
                           trimLine: lines.trim,
                           readOnly: readOnly,
                           mutedBands: controller.mutedBands,
                           enabled: controller.eqEnabled,
                           selectedBand: selected,
                           following: automation.following,
                           morphKey: EQMorphKey(preset: controller.activePreset,
                                                group: controller.eqGroup,
                                                source: controller.currentSourceName),
                           tagBand: tagBand,
                           onSelectBand: { selected = $0 },
                           onZeroBand: zero,
                           onBandChanged: change,
                           onDragBand: { editing = $0 })
            .frame(width: Metric.width, height: EQGraph.height)
    }

    private func saveToSlot(_ slot: Int) {
        if controller.presetNames[slot] != nil {
            confirmingSave = slot
        } else {
            controller.savePreset(slot)
        }
    }
}
