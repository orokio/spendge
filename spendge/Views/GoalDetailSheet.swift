import SwiftUI

/// 历史月份的目标 / 预算：只读详情，不提供编辑。
/// 数据优先用月末固化下来的达成记录，没有记录时按当月账单实时算。
struct GoalDetailSheet: View {
    let goal: Goal
    let monthTitle: String
    let achievement: GoalAchievement?
    let progress: GoalProgress?

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            header
            details
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline) {
                Text("历史目标")
                    .font(Typography.label)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 12)
                Text(monthTitle)
                    .font(Typography.label)
                    .foregroundStyle(.secondary)
            }

            Text(goal.title)
                .font(Typography.bodyStrong)
                .foregroundStyle(Color.textPrimary)
        }
    }

    private var details: some View {
        VStack(spacing: 0) {
            pairRow("类型", kindText, "循环", goal.isRecurring ? "每月自动延续" : "只在当月")
            divider
            pairRow("目标", targetText, "范围", scopeText)
            divider
            pairRow("当月结果", currentText, "状态", statusText,
                    rightColor: isReached ? Color.brand : Color.danger,
                    rightWeight: .semibold)
        }
        .background(Color.surface, in: RoundedRectangle(cornerRadius: PageLayout.moduleRadius))
    }

    private func pairRow(_ leftLabel: String, _ leftValue: String,
                         _ rightLabel: String, _ rightValue: String,
                         rightColor: Color = Color.textPrimary,
                         rightWeight: Font.Weight = .regular) -> some View {
        HStack(alignment: .top, spacing: 16) {
            cell(leftLabel, leftValue)
            cell(rightLabel, rightValue, color: rightColor, weight: rightWeight)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    private func cell(_ label: String, _ value: String,
                      color: Color = Color.textPrimary,
                      weight: Font.Weight = .regular) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(Typography.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(Typography.body)
                .fontWeight(weight)
                .foregroundStyle(color)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.12))
            .frame(height: 0.5)
            .padding(.leading, 20)
    }

    // MARK: - 文案

    private var kindText: String {
        switch goal.kind {
        case .budget: return "预算"
        case .countLimit: return "次数上限"
        case .shareCap: return "占比上限"
        }
    }

    private var unit: GoalProgress.Unit {
        if let achievement { return achievement.unit }
        if let progress { return progress.unit }
        switch goal.kind {
        case .budget: return .cents
        case .shareCap: return .percent
        case .countLimit: return .count
        }
    }

    private var targetValue: Int {
        achievement?.targetValue ?? progress?.target ?? goal.targetValue
    }

    private var currentValue: Int? {
        if let achievement { return achievement.currentValue }
        return progress?.current
    }

    private var isReached: Bool {
        if let achievement { return achievement.achieved }
        return progress?.isReached ?? true
    }

    private var targetText: String { format(targetValue) }

    private var currentText: String {
        guard let currentValue else { return "—" }
        return format(currentValue)
    }

    private var scopeText: String {
        guard !goal.categoryCodes.isEmpty else {
            return goal.kind == .budget ? "全部支出" : "全部分类"
        }
        return goal.categoryCodes
            .map { CategoryCatalog.shared.category(code: $0)?.name ?? $0 }
            .joined(separator: "、")
    }

    private var statusText: String {
        switch goal.kind {
        case .budget: return isReached ? "没有超预算" : "超出预算"
        case .countLimit: return isReached ? "没有超出上限" : "超出上限"
        case .shareCap: return isReached ? "在范围内" : "超出上限"
        }
    }

    private func format(_ value: Int) -> String {
        switch unit {
        case .cents: return AmountFormat.string(cents: Int64(value))
        case .count: return "\(value) 次"
        case .percent: return "\(value)%"
        }
    }
}
