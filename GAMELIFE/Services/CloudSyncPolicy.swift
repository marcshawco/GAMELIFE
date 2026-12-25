//
//  CloudSyncPolicy.swift
//  GAMELIFE
//
//  Decides when a device may upload its state and when it should accept the
//  cloud's. Kept free of CloudKit so the rules can be unit tested.
//

import Foundation

/// Everything that is shared between devices.
struct CloudSyncContent: Codable {
    var player: Player
    var dailyQuests: [DailyQuest]
    var bossFights: [BossFight]
    var recentActivity: [ActivityLogEntry]
    var questHistory: [QuestHistoryRecord]
    var trackedLocations: [TrackedLocation]
    var pendingLootBoxes: [LootBox]
}

enum CloudSyncPolicy {

    /// Last writer wins, where "written" means changed by the player on that
    /// device, not merely saved.
    static func shouldApplyRemote(
        remoteUpdatedAt: Date,
        lastSyncedAt: Date?,
        localModifiedAt: Date?,
        tolerance: TimeInterval
    ) -> Bool {
        // Never synced on this install (new phone, reinstall): restore the backup.
        guard let lastSyncedAt else { return true }
        // Already seen this one.
        guard remoteUpdatedAt > lastSyncedAt.addingTimeInterval(tolerance) else { return false }
        // Unsent local changes survive unless the remote ones are more recent.
        guard let localModifiedAt else { return true }
        return remoteUpdatedAt > localModifiedAt
    }

    /// Comparable form of the state: equal data means nothing the player did has
    /// changed. Keys are sorted because JSON key order is otherwise unstable.
    static func fingerprint(of content: CloudSyncContent) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(normalized(content))
    }

    /// Strip values that move without the player doing anything (Health metrics
    /// and targets recalculated from the date). Each device derives these itself,
    /// so they don't count as a local change.
    static func normalized(_ content: CloudSyncContent) -> CloudSyncContent {
        var content = content

        for index in content.dailyQuests.indices {
            if content.dailyQuests[index].trackingType == .healthKit {
                content.dailyQuests[index].currentProgress = 0
            }
            if content.dailyQuests[index].linkedDynamicBossID != nil {
                content.dailyQuests[index].targetValue = 0
            }
        }

        for index in content.bossFights.indices {
            guard let goal = content.bossFights[index].dynamicGoal else { continue }
            content.bossFights[index].dynamicGoal?.lastUpdatedAt = nil
            if goal.type.isDailyHealthMetric {
                // HP follows the metric; damage dealt stays in the comparison.
                content.bossFights[index].dynamicGoal?.currentValue = 0
                content.bossFights[index].currentHP = 0
                content.bossFights[index].status = .available
            }
        }

        return content
    }
}

private extension DynamicBossGoalType {
    /// Health metrics that drift all day. Weight and body fat are excluded:
    /// they can be logged by hand, which is a real change.
    var isDailyHealthMetric: Bool {
        switch self {
        case .stepCount, .sleepConsistency, .hydration, .mindfulness, .distance, .workoutConsistency:
            return true
        case .weight, .bodyFat, .savings:
            return false
        }
    }
}
