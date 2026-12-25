import SwiftUI
import XCTest
@testable import QudelixBar

@MainActor
final class FindPaneTests: XCTestCase {
    private let entries = [AutoEqEntry(title: "Alder AR-5", source: "oratory1990",
                                       path: "oratory1990/over-ear/Alder%20AR-5"),
                           AutoEqEntry(title: "Alder AR-3", source: "crinacle",
                                       path: "crinacle/over-ear/Alder%20AR-3")]

    override func tearDown() {
        DeviceRig.cleanUp()
        super.tearDown()
    }

    private func service() async -> AutoEqService {
        let transport = PathTransport()
        transport.set("/entries", .success(catalogueJSON(["Alder AR-5": [["form": "over-ear", "rig": "GRAS 45BC-10",
                                                                          "source": "oratory1990"]]])))
        transport.set("/targets", .success(catalogueJSON([String]())))
        transport.set("/equalize", .success(equalizeResponse()))
        let service = AutoEqService(transport: transport)
        service.prepare()
        await service.loadTask?.value
        return service
    }

    private func form() async -> FindForm {
        let index = AutoEqIndex(fetcher: { _, _ in throw URLError(.notConnectedToInternet) })
        index.seedForPreview(entries, query: "AR")
        return FindForm(autoEq: index, optimizer: await service())
    }

    private func reader(_ controller: QudelixController, _ find: FindForm) -> ScreenReader {
        ScreenReader(ImportView(autoEq: find.autoEq, optimizer: find.optimizer)
            .environmentObject(controller)
            .environmentObject(StageState())
            .environmentObject(find)
            .frame(width: Metric.width, height: Metric.pane))
    }

    private func wait(_ done: () -> Bool) async {
        for _ in 0..<200 where !done() {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    func testChoosingAResultSendsNothingAndOffersApply() async {
        let rig = DeviceRig()
        await rig.connect()
        let find = await form()
        let screen = reader(rig.controller, find)
        defer { screen.close() }
        let before = rig.controller.sendTrace

        XCTAssertNil(screen.item("Apply to the 5K"))
        XCTAssertTrue(screen.press("Alder AR-5"))
        screen.settle(0.2)

        XCTAssertEqual(find.chosen?.title, "Alder AR-5")
        XCTAssertEqual(rig.controller.sendTrace, before)
        XCTAssertEqual(screen.item("Apply to the 5K")?.enabled, true)
    }

    func testApplySendsWhatApplyingTheSameFileSends() async throws {
        let rig = DeviceRig()
        await rig.connect()
        let other = DeviceRig()
        await other.connect()
        let find = await form()
        let candidate = try XCTUnwrap(find.optimizer.search("AR").first)
        find.chosen = candidate
        let screen = reader(rig.controller, find)
        defer { screen.close() }
        let before = rig.controller.sendTrace.count
        let otherBefore = other.controller.sendTrace.count

        XCTAssertTrue(screen.press("Apply to the 5K"))
        await wait { find.appliedID != nil && !find.applyGate.isBusy }

        let reference = await service()
        let result = try await reference.correction(
            for: candidate, shapedFor: .qudelix(bandCount: other.controller.bandCount),
            options: CorrectionOptions().quantized())
        other.controller.apply(result.file, named: candidate.title)

        let sent = Array(rig.controller.sendTrace.dropFirst(before))
        XCTAssertFalse(sent.isEmpty)
        XCTAssertEqual(sent, Array(other.controller.sendTrace.dropFirst(otherBefore)))
        XCTAssertEqual(find.appliedSummary, rig.controller.lastImportSummary)
    }

    func testApplyIsOffDuringATest() async {
        let rig = DeviceRig()
        await rig.connect()
        let tuner = ABTuner()
        tuner.start(rig.controller, chance: .seeded(7))
        XCTAssertTrue(rig.controller.byEarSessionActive)
        let find = await form()
        find.chosen = find.optimizer.search("AR").first
        let screen = reader(rig.controller, find)
        defer { screen.close() }

        XCTAssertEqual(screen.item("Apply to the 5K")?.enabled, false)
        XCTAssertEqual(screen.item("Paste")?.enabled, false)
    }

    func testApplyIsOffWithoutTheDevice() async {
        let find = await form()
        find.chosen = find.optimizer.search("AR").first
        let screen = reader(DeviceRig().controller, find)
        defer { screen.close() }

        XCTAssertEqual(screen.item("Apply to the 5K")?.enabled, false)
        XCTAssertEqual(screen.item("Export")?.enabled, false)
    }

    func testANewSearchDropsTheChoiceAndARefreshedListDoesNot() async {
        let find = await form()
        find.chosen = find.optimizer.search("AR").first
        find.autoEq.seedForPreview(entries, query: "AR")
        XCTAssertNotNil(find.chosen)
        find.autoEq.query = "AR-3"
        XCTAssertNil(find.chosen)
    }

    func testNoFormObjectHoldsAKey() {
        let forms = PopoverForms()
        for object in Mirror(reflecting: forms).children.map(\.value) {
            for field in Mirror(reflecting: object).children {
                let type = String(describing: type(of: field.value))
                if type.contains("String") {
                    XCTAssertFalse((field.label ?? "").lowercased().contains("key"), field.label ?? "")
                }
            }
        }
    }
}
