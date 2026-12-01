import SwiftData
import XCTest
@testable import spendge

/// 循环目标的跨月补发：只补一次、不重复、能补回落下的月份。
@MainActor
final class GoalRecurrenceTests: XCTestCase {
    private let key = "goal.carry.lastMonth"

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: key)
        TestStore.reset()
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: key)
        super.tearDown()
    }

    private func insertGoal(title: String,
                            kind: GoalKind = .budget,
                            codes: [String] = [],
                            month: Date,
                            target: Int,
                            recurring: Bool,
                            updatedAt: Date = .now) -> Goal {
        let goal = Goal(title: title,
                        kind: kind,
                        categoryCodes: codes,
                        period: .month,
                        periodStart: month,
                        ledgerID: DefaultData.defaultLedgerID(context: TestStore.context),
                        targetValue: target,
                        isRecurring: recurring,
                        updatedAt: updatedAt)
        TestStore.context.insert(goal)
        try? TestStore.context.save()
        return goal
    }

    private func activeGoals(inMonthOf date: Date) -> [Goal] {
        let calendar = Calendar.current
        let all = (try? TestStore.context.fetch(FetchDescriptor<Goal>())) ?? []
        return all.filter {
            $0.deletedAt == nil && $0.isActive
                && calendar.isDate($0.monthStart, equalTo: date, toGranularity: .month)
        }
    }

    func testCarryForwardCreatesNextMonthOnlyOnce() throws {
        insertGoal(title: "本月预算", month: TestStore.day(2026, 11, 1),
                   target: 200_000, recurring: true)
        let service = GoalService(context: TestStore.context)

        try service.carryForwardIfNeeded(asOf: TestStore.day(2026, 12, 2))
        XCTAssertEqual(activeGoals(inMonthOf: TestStore.day(2026, 12, 1)).count, 1)

        // 同月第二次调用不能再生一份
        try service.carryForwardIfNeeded(asOf: TestStore.day(2026, 12, 20))
        XCTAssertEqual(activeGoals(inMonthOf: TestStore.day(2026, 12, 1)).count, 1)
    }

    func testCarryForwardMergesDuplicateBudgetsAndKeepsRecurring() throws {
        insertGoal(title: "本月预算", month: TestStore.day(2026, 11, 1),
                   target: 200_000, recurring: false,
                   updatedAt: TestStore.day(2026, 11, 25))
        insertGoal(title: "本月预算", month: TestStore.day(2026, 11, 1),
                   target: 200_000, recurring: true,
                   updatedAt: TestStore.day(2026, 11, 27))

        let service = GoalService(context: TestStore.context)
        let merged = try service.mergeDuplicateGoals(inMonthOf: TestStore.day(2026, 11, 1))

        XCTAssertEqual(merged, 1)
        let remaining = activeGoals(inMonthOf: TestStore.day(2026, 11, 1))
        XCTAssertEqual(remaining.count, 1)
        XCTAssertTrue(remaining.first?.isRecurring == true)

        // 合并后仍能正常补发到 12 月
        try service.carryForwardIfNeeded(asOf: TestStore.day(2026, 12, 2))
        XCTAssertEqual(activeGoals(inMonthOf: TestStore.day(2026, 12, 1)).count, 1)
    }

    func testCarryForwardUsesMostRecentRecurringMonth() throws {
        insertGoal(title: "少喝奶茶", kind: .countLimit, codes: ["drink"],
                   month: TestStore.day(2026, 9, 1), target: 4, recurring: true)
        let service = GoalService(context: TestStore.context)

        try service.carryForwardIfNeeded(asOf: TestStore.day(2026, 12, 2))
        let december = activeGoals(inMonthOf: TestStore.day(2026, 12, 1))
        XCTAssertEqual(december.count, 1)
        XCTAssertEqual(december.first?.categoryCodes, ["drink"])
    }

    func testCarryForwardDoesNothingWithoutRecurringGoal() throws {
        insertGoal(title: "本月预算", month: TestStore.day(2026, 11, 1),
                   target: 200_000, recurring: false)
        let service = GoalService(context: TestStore.context)

        try service.carryForwardIfNeeded(asOf: TestStore.day(2026, 12, 2))
        XCTAssertTrue(activeGoals(inMonthOf: TestStore.day(2026, 12, 1)).isEmpty)
        // 没有可补的目标时不写月份标记，数据同步回来后还能补
        XCTAssertNil(UserDefaults.standard.string(forKey: key))
    }

    func testBackupAcceptsZeroTargetAchievement() throws {
        insertGoal(title: "点外卖 0 次", kind: .countLimit, codes: ["takeout"],
                   month: TestStore.day(2026, 10, 1), target: 0, recurring: false)
        let goalService = GoalService(context: TestStore.context)
        try goalService.materializeAchievements(asOf: TestStore.day(2026, 11, 2))

        let backup = BackupService(context: TestStore.context)
        let data = try backup.backupData()
        XCTAssertNoThrow(try backup.validateBackupData(data))
    }

    func testBackupRoundTripKeepsPeriodAndRecurrence() throws {
        let goal = insertGoal(title: "本月预算", month: TestStore.day(2026, 11, 1),
                              target: 200_000, recurring: true)
        let service = BackupService(context: TestStore.context)

        let data = try service.backupData()
        _ = try service.restore(from: data)

        let restored = try TestStore.context.fetch(FetchDescriptor<Goal>())
            .first { $0.id == goal.id }
        XCTAssertEqual(restored?.isRecurring, true)
        XCTAssertEqual(restored?.periodStart, TestStore.day(2026, 11, 1))
    }
}
