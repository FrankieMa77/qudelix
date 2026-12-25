import SwiftUI

struct ProfilesView: View {
    @EnvironmentObject var controller: QudelixController
    @EnvironmentObject var profileRules: ProfileRules

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                SectionHeader(title: "Profiles")
                    .help("Pairs an output device with an EQ preset, and offers to "
                        + "switch when that output becomes active. This matches the "
                        + "output device itself, not your headphones \u{2014} two pairs "
                        + "sharing one adapter will be treated as the same output.")
                bindButton
            }

            if profileRules.rules.isEmpty {
                Text("No profiles yet.")
                    .font(Face.caption)
                    .foregroundStyle(Tone.muted)
                    .frame(height: 30)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(profileRules.rules) { rule in
                            ruleRow(rule)
                        }
                    }
                }
                .scrollIndicators(.never)
                .frame(height: shownHeight)
            }
        }
    }

    private func otherMode(_ rule: ProfileRule) -> Bool {
        rule.standing(inGroup: profileRules.currentEqGroupRaw) == .wrongGroup
    }

    private var shownHeight: CGFloat {
        let heights: [CGFloat] = profileRules.rules.map { otherMode($0) ? 44 : 30 }
        guard heights.count > 3 else { return heights.reduce(0, +) }
        return heights[0] + heights[1] + heights[2] / 2
    }

    private var bindButton: some View {
        BlockButton("Link this output", height: 22) {
            guard let uid = profileRules.currentOutputUID,
                  let name = profileRules.currentOutputName,
                  let preset = controller.activePreset else { return }
            profileRules.bind(outputUID: uid, outputName: name, presetIndex: preset)
        }
        .fixedSize()
        .disabled(profileRules.currentOutputUID == nil || controller.activePreset == nil)
        .help(controller.activePreset == nil
              ? "Load or save a preset first \u{2014} there's no saved slot to bind yet."
              : "Remember the current output as the home for this preset.")
    }

    private func ruleRow(_ rule: ProfileRule) -> some View {
        let wrong = otherMode(rule)
        let line = wrong ? rule.outputName
            : rule.outputName + " loads " + controller.presetLabel(rule.presetIndex)
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: line)
                    .font(Face.caption)
                    .foregroundStyle(Tone.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(line)
                if wrong {
                    Text("Slot \(rule.presetIndex + 1), saved in "
                         + "\(rule.eqGroupRaw == 2 ? "20" : "10")-band mode \u{2014} "
                         + "not used while the device is in the other one")
                        .font(Face.note)
                        .foregroundStyle(Tone.muted)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            BlockToggle("Auto", isOn: Binding(
                get: { rule.automatic },
                set: { profileRules.setAutomatic($0, forUID: rule.outputUID) }), height: 22)
                .fixedSize()
                .disabled(!rule.confirmed)
                .help(rule.confirmed
                      ? "Switch to this preset automatically when this output "
                        + "becomes active \u{2014} no confirmation asked."
                      : "Confirm a switch for this output at least once before "
                        + "this can be turned on.")
            BlockButton("Remove", height: 22, spoken: "Remove this profile") {
                profileRules.removeRule(outputUID: rule.outputUID)
            }
            .fixedSize()
            .help("Remove this profile")
        }
        .frame(height: wrong ? 44 : 30)
    }
}
