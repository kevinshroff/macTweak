@testable import BreezeCore
import XCTest

final class FanPolicyTests: XCTestCase {
    private let fans = [
        FanState(id: 0, name: "Left fan", actual: 0, target: 0, minimum: 1499, maximum: 5348, mode: 3),
        FanState(id: 1, name: "Right fan", actual: 0, target: 0, minimum: 1499, maximum: 5776, mode: 3),
    ]

    private func snapshot(cpu: Double?, palm: Double? = 30, at date: Date = Date()) -> ThermalSnapshot {
        ThermalSnapshot(timestamp: date, cpu: cpu, cpuHottest: cpu, gpu: cpu.map { $0 - 5 }, palmRest: palm, fans: fans)
    }

    /// Feeds a constant reading for `seconds`, one poll per second, and returns the last command.
    private func run(_ policy: inout FanPolicy, cpu: Double?, palm: Double? = 30, seconds: Int, start: Date) -> FanCommand {
        var command = FanCommand.automatic
        for second in 0..<seconds {
            let now = start.addingTimeInterval(Double(second))
            command = policy.command(for: snapshot(cpu: cpu, palm: palm, at: now), now: now)
        }
        return command
    }

    private func targets(_ command: FanCommand) -> [Double]? {
        if case .manual(let targets) = command { return targets }
        return nil
    }

    func testAutomaticModeLeavesFansToMacOS() {
        var policy = FanPolicy()
        policy.mode = .automatic
        XCTAssertEqual(policy.command(for: snapshot(cpu: 95)), .automatic)
    }

    func testMaxModeUsesEachFansOwnMaximum() {
        var policy = FanPolicy()
        policy.mode = .max
        XCTAssertEqual(policy.command(for: snapshot(cpu: 40)), .manual([5348, 5776]))
    }

    func testFixedModeClampsToEachFansRange() {
        var policy = FanPolicy()
        policy.mode = .fixed
        policy.fixedRPM = 5500
        XCTAssertEqual(policy.command(for: snapshot(cpu: 40)), .manual([5348, 5500]))
        policy.fixedRPM = 800
        XCTAssertEqual(policy.command(for: snapshot(cpu: 40)), .manual([1499, 1499]))
    }

    func testBoostStaysWithMacOSWhenCool() {
        var policy = FanPolicy()
        policy.mode = .boost
        XCTAssertEqual(run(&policy, cpu: 48, palm: 29, seconds: 120, start: Date()), .automatic)
        XCTAssertEqual(policy.driver, .system)
    }

    func testBoostSpinsUpUnderSustainedLoadThatStockIgnores() {
        // Measured: macOS kept the fans off with the CPU at 66–68 °C.
        var policy = FanPolicy()
        policy.mode = .boost
        let command = run(&policy, cpu: 67, palm: 30, seconds: 90, start: Date())
        let rpm = try? XCTUnwrap(targets(command))
        XCTAssertNotNil(rpm)
        XCTAssertGreaterThan(rpm?[0] ?? 0, 1900)
        XCTAssertLessThan(rpm?[0] ?? .infinity, 3000, "balanced boost should stay fairly quiet at moderate load")
        XCTAssertEqual(policy.driver, .chip)
    }

    func testBriefSpikeDoesNotStartTheFans() {
        var policy = FanPolicy()
        policy.mode = .boost
        let start = Date()
        _ = run(&policy, cpu: 48, seconds: 30, start: start)
        let spike = run(&policy, cpu: 80, seconds: 3, start: start.addingTimeInterval(30))
        XCTAssertEqual(spike, .automatic)
    }

    func testWarmPalmRestDrivesTheFansEvenWhenTheChipIsCool() {
        // Measured: palm rest at 38 °C with the chip at 55 °C while macOS idled the fans at minimum.
        var policy = FanPolicy()
        policy.mode = .boost
        let command = run(&policy, cpu: 52, palm: 38, seconds: 120, start: Date())
        let rpm = targets(command)
        XCTAssertNotNil(rpm)
        XCTAssertGreaterThan(rpm?[0] ?? 0, 2500)
        XCTAssertEqual(policy.driver, .palmRest)
    }

    func testPalmRestCanBeIgnored() {
        var policy = FanPolicy()
        policy.mode = .boost
        policy.watchPalmRest = false
        XCTAssertEqual(run(&policy, cpu: 50, palm: 38, seconds: 120, start: Date()), .automatic)
    }

    func testHysteresisHoldsMinimumBeforeHandingBack() {
        var policy = FanPolicy()
        policy.mode = .boost
        let start = Date()
        XCTAssertNotNil(targets(run(&policy, cpu: 70, seconds: 60, start: start)))
        // Just below the onset: stays on.
        let justBelow = run(&policy, cpu: policy.boost.chipOnset - 2, seconds: 120, start: start.addingTimeInterval(60))
        XCTAssertNotNil(targets(justBelow))
        // Well below and long enough: back to macOS.
        let cool = run(&policy, cpu: 45, seconds: 240, start: start.addingTimeInterval(180))
        XCTAssertEqual(cool, .automatic)
    }

    func testTargetsRampInsteadOfJumping() {
        var policy = FanPolicy()
        policy.mode = .boost
        let start = Date()
        let early = targets(run(&policy, cpu: 99, seconds: 3, start: start))
        let later = targets(run(&policy, cpu: 99, seconds: 120, start: start.addingTimeInterval(3)))
        XCTAssertNotNil(early, "a hot chip engages within seconds")
        XCTAssertLessThan(early?[0] ?? .infinity, 3000, "but the speed ramps up rather than jumping")
        XCTAssertEqual(later?[0] ?? 0, 5348, accuracy: 30)
    }

    func testStrongerBoostMeansMoreAirflow() {
        for celsius in stride(from: 50.0, through: 95, by: 5) {
            let gentle = BoostCurve(strength: 0.2).rpm(forChip: celsius, minimum: 1499, maximum: 5348) ?? 0
            let strong = BoostCurve(strength: 0.8).rpm(forChip: celsius, minimum: 1499, maximum: 5348) ?? 0
            XCTAssertGreaterThanOrEqual(strong, gentle, "at \(celsius) °C")
        }
    }

    func testBoostIsNeverQuieterThanStockOnceTheChipIsHot() {
        let curve = BoostCurve(strength: 0)
        for celsius in stride(from: 75.0, through: 102, by: 1) {
            let stock = StockCurveEstimate.rpm(forChip: celsius, minimum: 1499, maximum: 5348) ?? 0
            let boost = curve.rpm(forChip: celsius, minimum: 1499, maximum: 5348) ?? 0
            XCTAssertGreaterThanOrEqual(boost, stock, "at \(celsius) °C")
        }
    }

    func testHotFirstReadingAfterLaunchIsNotTrustedOnItsOwn() {
        var policy = FanPolicy()
        policy.mode = .boost
        let start = Date()
        // Launching the app briefly spikes the CPU; that alone must not start the fans.
        _ = run(&policy, cpu: 66, seconds: 1, start: start)
        XCTAssertEqual(run(&policy, cpu: 50, seconds: 120, start: start.addingTimeInterval(1)), .automatic)
    }

    func testGenuineHeatAtLaunchStillEngagesQuickly() {
        var policy = FanPolicy()
        policy.mode = .boost
        XCTAssertNotNil(targets(run(&policy, cpu: 85, seconds: 5, start: Date())))
    }

    func testMissingChipReadingFallsBackToMacOS() {
        var policy = FanPolicy()
        policy.mode = .boost
        XCTAssertEqual(policy.command(for: snapshot(cpu: nil)), .automatic)
    }
}
