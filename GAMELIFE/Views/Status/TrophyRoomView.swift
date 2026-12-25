//
//  TrophyRoomView.swift
//  GAMELIFE
//
//  Achievement grid, grouped by category.
//

import SwiftUI

struct TrophyRoomView: View {
    @EnvironmentObject private var gameEngine: GameEngine
    @State private var selectedDefinition: AchievementDefinition?

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    private var unlockedSet: Set<String> {
        Set(gameEngine.player.unlockedAchievements.map(\.id))
    }

    private var unlockedCount: Int {
        unlockedSet.count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Trophy Room")
                    .font(SystemTypography.titleSmall)
                    .foregroundStyle(SystemTheme.textPrimary)

                Text("\(unlockedCount)/\(AchievementCatalog.all.count) unlocked")
                    .font(SystemTypography.caption)
                    .foregroundStyle(SystemTheme.textSecondary)

                ForEach(AchievementCategory.allCases) { category in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(category.title)
                            .font(SystemTypography.headline)
                            .foregroundStyle(SystemTheme.textPrimary)

                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(AchievementCatalog.all.filter { $0.category == category }) { achievement in
                                let unlocked = unlockedSet.contains(achievement.id)
                                let progress = gameEngine.achievementProgress(for: achievement.id)

                                Button {
                                    selectedDefinition = achievement
                                } label: {
                                    TrophyBadgeCell(
                                        achievement: achievement,
                                        unlocked: unlocked,
                                        progress: progress
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(SystemSpacing.md)
        }
        .background(SystemTheme.backgroundPrimary.ignoresSafeArea())
        .navigationTitle("Trophies")
        .navigationBarTitleDisplayMode(.inline)
        .alert(item: $selectedDefinition) { achievement in
            let progress = gameEngine.achievementProgress(for: achievement.id)
            let unlocked = unlockedSet.contains(achievement.id)

            return Alert(
                title: Text(achievement.title),
                message: Text(
                    unlocked
                    ? "\(achievement.description)\n\nRewards: \(achievement.rewardSummary)\n\nUnlocked."
                    : "\(achievement.description)\n\n\(achievement.requirementText)\nProgress: \(progress.current)/\(progress.target)\n\nRewards: \(achievement.rewardSummary)"
                ),
                dismissButton: .default(Text("OK"))
            )
        }
    }
}

private struct TrophyBadgeCell: View {
    let achievement: AchievementDefinition
    let unlocked: Bool
    let progress: AchievementProgress

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Hexagon()
                    .fill(
                        unlocked
                        ? achievement.rarity.color.opacity(0.18)
                        : SystemTheme.backgroundSecondary.opacity(0.6)
                    )
                    .overlay(
                        Hexagon()
                            .stroke(
                                unlocked ? achievement.rarity.color : SystemTheme.textTertiary.opacity(0.4),
                                lineWidth: unlocked ? 2 : 1
                            )
                    )
                    .frame(width: 78, height: 84)

                Image(systemName: achievement.icon)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(unlocked ? achievement.rarity.color : SystemTheme.textTertiary)
            }

            Text(achievement.title)
                .font(SystemTypography.captionSmall)
                .foregroundStyle(unlocked ? SystemTheme.textPrimary : SystemTheme.textSecondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: .infinity)

            if unlocked {
                Text(achievement.rarity.displayName)
                    .font(SystemTypography.mono(10, weight: .bold))
                    .foregroundStyle(achievement.rarity.color)
            } else {
                Text("\(progress.current)/\(progress.target)")
                    .font(SystemTypography.mono(10, weight: .semibold))
                    .foregroundStyle(SystemTheme.textTertiary)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 148)
        .background(SystemTheme.backgroundTertiary)
        .clipShape(RoundedRectangle(cornerRadius: SystemRadius.medium))
        .overlay(
            RoundedRectangle(cornerRadius: SystemRadius.medium)
                .stroke(SystemTheme.borderSecondary, lineWidth: 1)
        )
    }
}

private struct Hexagon: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let points = [
            CGPoint(x: 0.5 * w, y: 0),
            CGPoint(x: w, y: 0.25 * h),
            CGPoint(x: w, y: 0.75 * h),
            CGPoint(x: 0.5 * w, y: h),
            CGPoint(x: 0, y: 0.75 * h),
            CGPoint(x: 0, y: 0.25 * h)
        ]

        var path = Path()
        path.move(to: points[0])
        for point in points.dropFirst() {
            path.addLine(to: point)
        }
        path.closeSubpath()
        return path
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        TrophyRoomView()
    }
    .environmentObject(GameEngine.shared)
}
