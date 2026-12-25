#if DEBUG
import Foundation

extension ShotRig {
    func history(_ window: BatteryHistory.Window = .day) {
        defaults.set(window.rawValue, forKey: "batteryHistoryWindow")
        let start = Date().addingTimeInterval(-20 * 3600)
        func at(_ hours: Double) -> Date { start.addingTimeInterval(hours * 3600) }
        for step in 0...24 {
            controller.batteryLog.record(percent: 100 - step * 2, charging: false, at: at(Double(step) / 3))
        }
        for step in 1...12 {
            controller.batteryLog.record(percent: 52 + step * 3, charging: true, at: at(8 + Double(step) / 3))
        }
        controller.batteryLog.recordGap(at: at(12.2))
        for step in 0...20 {
            controller.batteryLog.record(percent: 86 - step, charging: false, at: at(14 + Double(step) * 0.3))
        }
        if controller.batteryPercent != nil {
            controller.batteryPercent = 66
            controller.charging = false
            controller.chargerConnected = false
        }
    }

    func powered(_ state: Int) {
        controller.chargerState = state
        controller.chargerEnabled = true
    }

    func checked(_ result: UpdateCheck.Result) { forms.device.updateResult = result }
}

extension Shot {
    @MainActor private static func deviceShot(_ name: String, _ part: Int = 0, scrolls: Bool = false,
                                              _ seed: @escaping @MainActor (ShotRig) -> Void = { _ in }) -> Shot {
        Shot(name: name, pane: .device, part: part, scrolls: scrolls) { rig in
            rig.forms.device.pinnedLines = (1...40).map { "sample line \($0): the device answered" }
            seed(rig)
        }
    }

    @MainActor static let device: [Shot] = [
        deviceShot("device") { $0.powered(1) },
        deviceShot("device-bluetooth") { rig in
            rig.bluetooth()
            rig.controller.usbFsMode = nil
            rig.powered(0)
        },
        deviceShot("device-plain") { rig in
            rig.controller.dacFilterType = nil
            rig.controller.batteryCare = nil
            rig.controller.crossfeedLevel = nil
            rig.controller.trimLeftDb = 0
            rig.controller.trimRightDb = 0
            rig.controller.volumeLimitDb = 0
        },
        deviceShot("device-away") { $0.away() },
        deviceShot("battery", 1) { $0.history() },
        deviceShot("battery-week", 1) { $0.history(.week) },
        deviceShot("battery-empty", 1),
        deviceShot("battery-away", 1) { rig in
            rig.away()
            rig.history()
        },
        deviceShot("this-app", 2),
        deviceShot("this-app-bluetooth", 2) { rig in
            ShotRig.pin(UUID().uuidString)
            rig.controller.refreshBluetoothPinState()
        },
        deviceShot("this-app-update", 2) { rig in
            if let newer = AppVersion("9.9.0") { rig.checked(.available(newer)) }
        },
        deviceShot("this-app-latest", 2) { rig in
            if let version = AppVersion("1.0.0") { rig.checked(.upToDate(latest: version, running: version)) }
        },
        deviceShot("this-app-diagnostics", 2, scrolls: true) { $0.forms.device.logOpen = true },
    ]
}
#endif
