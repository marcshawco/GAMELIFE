//
//  PenaltyManager.swift
//  GAMELIFE
//
//  [SYSTEM]: Penalty enforcement module activated.
//  Failure has consequences, Hunter.
//

import Foundation
import UserNotifications
import SwiftUI
import Combine

// MARK: - Penalty Manager

/// Manages the penalty system - consequences for missed quests and failures
/// Inspired by Solo Leveling's "Penalty Zone"
@MainActor
class PenaltyManager: ObservableObject {

    static let shared = PenaltyManager()

    // MARK: - Published Properties

    @Published var activePenalties: [PenaltyQuest] = []
    @Published var isInPenaltyZone = false
    @Published var penaltyZoneEndTime: Date?
    @Published var showPenaltyWarning = false
    @Published var currentPenaltyMessage: String = ""

    // MARK: - Constants

    private let penaltyZoneDurationHours = 24
    private let maxActivePenalties = 3

    // MARK: - Initialization

    private init() {
        loadPenalties()
        checkPenaltyStatus()
    }

    // MARK: - Penalty Application

    /// Apply a penalty based on the reason
    func applyPenalty(reason: PenaltyReason, to player: inout Player) {
        // Increment penalty count
        player.penaltyCount += 1

        // Generate appropriate penalty quest
        let penalty = generatePenalty(for: reason)
        activePenalties.append(penalty)

        // Enter penalty zone if too many penalties
        if activePenalties.count >= maxActivePenalties {
            enterPenaltyZone(player: &player)
        }

        // Send notification
        sendPenaltyNotification(penalty: penalty, reason: reason)

        // Save
        savePenalties()
    }

    /// Generate a penalty quest based on the reason
    private func generatePenalty(for reason: PenaltyReason) -> PenaltyQuest {
        let penalties = DefaultQuests.penaltyQuests
        guard !penalties.isEmpty else {
            return PenaltyQuest(
                title: "Recovery Protocol",
                description: "Complete a short recovery task to restore momentum.",
                penaltyType: .physical
            )
        }

        // Select based on reason severity
        switch reason {
        case .missedDailyQuests(let count):
            if count >= 3 {
                // Severe - physical penalty
                return penalties.first { $0.penaltyType == .physical } ?? penalties[0]
            } else {
                // Moderate - any penalty
                return penalties.randomElement() ?? penalties[0]
            }

        case .dungeonFailed:
            // Physical punishment for abandoning
            return penalties.first { $0.penaltyType == .physical } ?? penalties[0]

        case .streakBroken:
            // Social accountability
            return penalties.first { $0.penaltyType == .social } ?? penalties[0]

        case .custom:
            return penalties.randomElement() ?? penalties[0]
        }
    }

    // MARK: - Penalty Zone

    /// Enter the penalty zone - severe consequences
    private func enterPenaltyZone(player: inout Player) {
        isInPenaltyZone = true
        player.inPenaltyZone = true
        penaltyZoneEndTime = Date().addingTimeInterval(TimeInterval(penaltyZoneDurationHours * 3600))

        // Send urgent notification
        sendPenaltyZoneNotification()

        // Schedule penalty zone reminders
        schedulePenaltyZoneReminders()
    }

    /// Exit the penalty zone after completing penalties
    func exitPenaltyZone(player: inout Player) {
        isInPenaltyZone = false
        player.inPenaltyZone = false
        penaltyZoneEndTime = nil

        // Cancel reminders
        cancelPenaltyZoneReminders()

        // Reward for completing penalties
        player.currentXP += 50 // Redemption XP
    }

    // MARK: - Penalty Completion

    /// Complete a penalty quest
    func completePenalty(_ penalty: PenaltyQuest, player: inout Player) {
        guard let index = activePenalties.firstIndex(where: { $0.id == penalty.id }) else { return }

        activePenalties[index].isCompleted = true
        activePenalties.remove(at: index)

        // Check if can exit penalty zone
        if isInPenaltyZone && activePenalties.isEmpty {
            exitPenaltyZone(player: &player)
        }

        // Award small redemption bonus
        player.currentXP += 25
        player.gold += 5

        savePenalties()
    }

    /// Check if a penalty has expired
    func checkExpiredPenalties(player: inout Player) {
        var expiredCount = 0

        for penalty in activePenalties {
            if penalty.isExpired && !penalty.isCompleted {
                expiredCount += 1
            }
        }

        // Remove expired penalties but add new ones
        activePenalties.removeAll { $0.isExpired }

        // Double the penalties for not completing them
        for _ in 0..<expiredCount {
            applyPenalty(reason: .custom("Failed to complete penalty in time"), to: &player)
        }
    }

    // MARK: - Notifications

    /// Send a notification about a new penalty
    private func sendPenaltyNotification(penalty: PenaltyQuest, reason: PenaltyReason) {
        let content = UNMutableNotificationContent()
        content.title = "[SYSTEM] PENALTY IMPOSED"
        content.body = "\(reason.description). Complete: \(penalty.title)"
        content.sound = .default
        content.categoryIdentifier = "PENALTY"

        // Add custom sound for dramatic effect
        // content.sound = UNNotificationSound(named: UNNotificationSoundName("penalty_alert.wav"))

        let request = UNNotificationRequest(
            identifier: "penalty_\(penalty.id.uuidString)",
            content: content,
            trigger: nil // Immediate
        )

        UNUserNotificationCenter.current().add(request)
    }

    /// Send penalty zone warning notification
    private func sendPenaltyZoneNotification() {
        let content = UNMutableNotificationContent()
        content.title = "⚠️ PENALTY ZONE ACTIVATED ⚠️"
        content.body = "You have entered the Penalty Zone. Complete all penalties within 24 hours or face severe consequences."
        content.sound = UNNotificationSound.defaultCritical
        content.interruptionLevel = .critical
        content.categoryIdentifier = "PENALTY_ZONE"

        let request = UNNotificationRequest(
            identifier: "penalty_zone_start",
            content: content,
            trigger: nil
        )

        UNUserNotificationCenter.current().add(request)
    }

    /// Schedule reminders while in penalty zone
    private func schedulePenaltyZoneReminders() {
        let reminderIntervals = [6, 12, 18, 23] // Hours

        for hours in reminderIntervals {
            let content = UNMutableNotificationContent()
            content.title = "[SYSTEM] PENALTY ZONE WARNING"

            let remainingHours = penaltyZoneDurationHours - hours
            content.body = "You have \(remainingHours) hours remaining to complete your penalties."
            content.sound = .default
            content.categoryIdentifier = "PENALTY_REMINDER"

            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: TimeInterval(hours * 3600),
                repeats: false
            )

            let request = UNNotificationRequest(
                identifier: "penalty_reminder_\(hours)",
                content: content,
                trigger: trigger
            )

            UNUserNotificationCenter.current().add(request)
        }
    }

    /// Cancel penalty zone reminders
    private func cancelPenaltyZoneReminders() {
        let identifiers = [6, 12, 18, 23].map { "penalty_reminder_\($0)" }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    // MARK: - Status Checking

    /// Check current penalty status
    private func checkPenaltyStatus() {
        // Check if penalty zone has expired
        if isInPenaltyZone, let endTime = penaltyZoneEndTime, Date() > endTime {
            // Penalty zone expired without completion - severe consequences
            handlePenaltyZoneFailure()
        }
    }

    /// Handle failure to complete penalty zone in time
    private func handlePenaltyZoneFailure() {
        // This is the ultimate failure state
        // Reset streak, deduct XP/gold, etc.
        currentPenaltyMessage = "PENALTY ZONE FAILED. Severe consequences applied."
        showPenaltyWarning = true

        // The actual stat modifications would happen in GameEngine
        // Post notification for GameEngine to handle
        NotificationCenter.default.post(
            name: .penaltyZoneFailed,
            object: nil
        )
    }

    // MARK: - Persistence

    private func savePenalties() {
        if let data = try? JSONEncoder().encode(activePenalties) {
            UserDefaults.standard.set(data, forKey: "activePenalties")
        }
        UserDefaults.standard.set(isInPenaltyZone, forKey: "isInPenaltyZone")
        UserDefaults.standard.set(penaltyZoneEndTime, forKey: "penaltyZoneEndTime")
    }

    private func loadPenalties() {
        if let data = UserDefaults.standard.data(forKey: "activePenalties"),
           let penalties = try? JSONDecoder().decode([PenaltyQuest].self, from: data) {
            activePenalties = penalties
        }
        isInPenaltyZone = UserDefaults.standard.bool(forKey: "isInPenaltyZone")
        penaltyZoneEndTime = UserDefaults.standard.object(forKey: "penaltyZoneEndTime") as? Date
    }
}

// MARK: - Notification Names

extension Notification.Name {
    static let penaltyZoneFailed = Notification.Name("penaltyZoneFailed")
    static let penaltyApplied = Notification.Name("penaltyApplied")
}

// MARK: - GameEngine Extension

extension GameEngine {
    /// Apply penalty (implementation)
    func applyPenalty(reason: PenaltyReason) {
        PenaltyManager.shared.applyPenalty(reason: reason, to: &player)
        save()
    }
}
