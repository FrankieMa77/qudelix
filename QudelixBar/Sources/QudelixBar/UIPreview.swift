#if DEBUG
import Foundation

enum UIPreview {
    @MainActor
    static func runIfRequested() {
        let args = CommandLine.arguments
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        let flags = ["--render-shots", "--leak-check", "--redraw-cost", "--write-contract"]
        guard flags.contains(where: args.contains) else { return }
        guard ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] != nil else {
            print("Set CFFIXED_USER_HOME to an empty folder first.")
            exit(2)
        }
        Shots.prepare()
        if args.contains("--leak-check") { Shots.leakCheck() }
        if args.contains("--redraw-cost") { Shots.redrawCost() }
        if let areas = value("--write-contract") {
            WriteContract.run(Set(areas.split(separator: ",").map(String.init)))
        }
        guard let dir = value("--render-shots") else { exit(2) }
        let shard = value("--shard")?.split(separator: "/").compactMap { Int($0) }
        Shots.render(into: URL(fileURLWithPath: dir, isDirectory: true),
                     only: value("--only")?.split(separator: ",").map(String.init),
                     shard: shard?.count == 2 ? (shard![0], shard![1]) : nil,
                     paneOnly: args.contains("--pane-only"),
                     highContrast: args.contains("--high-contrast"))
    }
}
#endif
