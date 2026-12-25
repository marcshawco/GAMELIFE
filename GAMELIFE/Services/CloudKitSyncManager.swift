//
//  CloudKitSyncManager.swift
//  GAMELIFE
//
//  Keeps game state synchronized across Apple devices using CloudKit.
//

import Foundation
import CloudKit
import Combine

@MainActor
final class CloudKitSyncManager: ObservableObject {

    static let shared = CloudKitSyncManager()

    @Published private(set) var isCloudKitAvailable = false
    @Published private(set) var lastSyncDate: Date?
    @Published private(set) var lastSyncEvent = "Cloud sync idle."

    private let container: CKContainer
    private let database: CKDatabase
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let defaults = UserDefaults.standard

    private let recordType = "GameStateSnapshot"
    private let payloadField = "payload"
    private let updatedAtField = "updatedAt"
    private let schemaField = "schemaVersion"
    private let deviceField = "deviceID"
    private let schemaVersion = 1
    private let uploadDebounceSeconds: TimeInterval = 1.5
    private let remoteClockTolerance: TimeInterval = 1.0
    private let maxSnapshotsToKeep = 25
    private let availabilityRetryInterval: TimeInterval = 300

    private let localStateUpdatedAtKey = "gamelife_local_state_updated_at"
    private let cloudSyncDeviceIDKey = "gamelife_cloud_sync_device_id"
    private let localModifiedAtKey = "gamelife_local_state_modified_at"

    private var didStart = false
    private var uploadWorkItem: DispatchWorkItem?
    /// Fingerprint of the state last seen locally, and of the upload in progress.
    private var currentFingerprint: Data?
    private var pendingFingerprint: Data?
    private var lastAvailabilityCheckDate: Date?

    private init(container: CKContainer = .default()) {
        self.container = container
        self.database = container.privateCloudDatabase
    }

    func start() {
        guard !didStart else { return }
        didStart = true

        guard !isSimulatorRuntime else {
            isCloudKitAvailable = false
            lastSyncEvent = "CloudKit sync disabled in Simulator."
            return
        }

        Task { @MainActor [weak self] in
            await self?.refreshAvailability()
        }
    }

    /// Record the state loaded from disk, so later saves can be compared with it.
    func establishBaseline(_ content: CloudSyncContent) {
        currentFingerprint = CloudSyncPolicy.fingerprint(of: content)
    }

    /// Called on every save. Uploads only when this device holds changes the
    /// cloud doesn't have. An idle device must stay quiet: re-uploading its old
    /// state with a fresh timestamp would overwrite progress made elsewhere.
    func queueUpload(_ content: CloudSyncContent, isUserChange: Bool) {
        guard !isSimulatorRuntime else { return }
        guard let fingerprint = CloudSyncPolicy.fingerprint(of: content) else {
            lastSyncEvent = "Cloud snapshot encoding failed."
            return
        }

        // Track changes even while offline, so they win over an older snapshot.
        if fingerprint != currentFingerprint {
            currentFingerprint = fingerprint
            if isUserChange {
                localModifiedAt = Date()
            }
        }

        guard localModifiedAt != nil else { return }
        guard isCloudKitAvailable else { return }
        guard fingerprint != pendingFingerprint else { return }

        let snapshot = CloudGameStateSnapshot(
            schemaVersion: schemaVersion,
            updatedAt: Date(),
            deviceID: deviceID,
            player: content.player,
            dailyQuests: content.dailyQuests,
            bossFights: content.bossFights,
            recentActivity: content.recentActivity,
            questHistory: content.questHistory,
            trackedLocations: content.trackedLocations,
            pendingLootBoxes: content.pendingLootBoxes
        )

        guard let payloadData = try? encoder.encode(snapshot) else {
            lastSyncEvent = "Cloud snapshot encoding failed."
            return
        }

        pendingFingerprint = fingerprint
        uploadWorkItem?.cancel()
        let uploadJob = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                await self?.performUpload(
                    snapshot: snapshot,
                    payloadData: payloadData,
                    fingerprint: fingerprint
                )
            }
        }
        uploadWorkItem = uploadJob
        DispatchQueue.main.asyncAfter(deadline: .now() + uploadDebounceSeconds, execute: uploadJob)
    }

    func fetchLatestSnapshotIfNewer() async -> CloudGameStateSnapshot? {
        guard !isSimulatorRuntime else { return nil }
        if !didStart {
            start()
        }
        if !isCloudKitAvailable && shouldRefreshAvailability() {
            await refreshAvailability()
        }
        guard isCloudKitAvailable else { return nil }

        do {
            guard let record = try await fetchLatestRecord() else {
                return nil
            }

            guard let payloadData = record[payloadField] as? Data else {
                lastSyncEvent = "Cloud snapshot payload missing."
                return nil
            }

            let snapshot = try decoder.decode(CloudGameStateSnapshot.self, from: payloadData)

            guard CloudSyncPolicy.shouldApplyRemote(
                remoteUpdatedAt: snapshot.updatedAt,
                lastSyncedAt: localStateUpdatedAt,
                localModifiedAt: localModifiedAt,
                tolerance: remoteClockTolerance
            ) else {
                return nil
            }

            return snapshot
        } catch {
            lastSyncEvent = "Cloud fetch failed: \(error.localizedDescription)"
            return nil
        }
    }

    /// Remote state now is the local state: nothing is left to upload.
    func markRemoteApplied(at date: Date, content: CloudSyncContent) {
        uploadWorkItem?.cancel()
        pendingFingerprint = nil
        currentFingerprint = CloudSyncPolicy.fingerprint(of: content)
        localModifiedAt = nil
        defaults.set(date, forKey: localStateUpdatedAtKey)
    }

    var localStateUpdatedAt: Date? {
        defaults.object(forKey: localStateUpdatedAtKey) as? Date
    }

    // MARK: - Private

    /// When this device last changed something it hasn't uploaded yet.
    private var localModifiedAt: Date? {
        get { defaults.object(forKey: localModifiedAtKey) as? Date }
        set { defaults.set(newValue, forKey: localModifiedAtKey) }
    }

    private var isSimulatorRuntime: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }

    private var deviceID: String {
        if let existing = defaults.string(forKey: cloudSyncDeviceIDKey), !existing.isEmpty {
            return existing
        }
        let generated = UUID().uuidString
        defaults.set(generated, forKey: cloudSyncDeviceIDKey)
        return generated
    }

    private func refreshAvailability() async {
        guard !isSimulatorRuntime else {
            isCloudKitAvailable = false
            lastSyncEvent = "CloudKit sync disabled in Simulator."
            return
        }

        lastAvailabilityCheckDate = Date()
        do {
            let status = try await accountStatus()
            isCloudKitAvailable = (status == .available)
            if status == .available {
                lastSyncEvent = "CloudKit available."
            } else {
                lastSyncEvent = "CloudKit unavailable (\(status.rawValue))."
            }
        } catch {
            isCloudKitAvailable = false
            lastSyncEvent = "CloudKit account check failed: \(error.localizedDescription)"
        }
    }

    private func shouldRefreshAvailability(now: Date = Date()) -> Bool {
        guard let lastAvailabilityCheckDate else { return true }
        return now.timeIntervalSince(lastAvailabilityCheckDate) >= availabilityRetryInterval
    }

    private func accountStatus() async throws -> CKAccountStatus {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<CKAccountStatus, Error>) in
            container.accountStatus { status, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: status)
            }
        }
    }

    private func performUpload(
        snapshot: CloudGameStateSnapshot,
        payloadData: Data,
        fingerprint: Data
    ) async {
        // Clearing this lets the next save retry if the upload didn't go through.
        defer {
            if pendingFingerprint == fingerprint {
                pendingFingerprint = nil
            }
        }
        guard isCloudKitAvailable else { return }

        let record = CKRecord(recordType: recordType)
        record[payloadField] = payloadData as CKRecordValue
        record[updatedAtField] = snapshot.updatedAt as CKRecordValue
        record[schemaField] = Int64(schemaVersion) as CKRecordValue
        record[deviceField] = deviceID as CKRecordValue

        do {
            try await saveRecord(record)
            defaults.set(snapshot.updatedAt, forKey: localStateUpdatedAtKey)
            // Keep the marker if something changed again while uploading.
            if currentFingerprint == fingerprint {
                localModifiedAt = nil
            }
            lastSyncDate = Date()
            lastSyncEvent = "Cloud snapshot uploaded."
            Task { @MainActor [weak self] in
                await self?.pruneOldSnapshots()
            }
        } catch {
            lastSyncEvent = "Cloud upload failed: \(error.localizedDescription)"
        }
    }

    private func saveRecord(_ record: CKRecord) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            database.save(record) { _, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: ())
            }
        }
    }

    private func fetchLatestRecord() async throws -> CKRecord? {
        let query = CKQuery(recordType: recordType, predicate: NSPredicate(value: true))
        query.sortDescriptors = [NSSortDescriptor(key: updatedAtField, ascending: false)]

        let records = try await performQuery(query: query, limit: 1)
        return records.first
    }

    private func pruneOldSnapshots() async {
        let query = CKQuery(recordType: recordType, predicate: NSPredicate(value: true))
        query.sortDescriptors = [NSSortDescriptor(key: updatedAtField, ascending: false)]

        do {
            let records = try await performQuery(query: query, limit: maxSnapshotsToKeep + 10)
            guard records.count > maxSnapshotsToKeep else { return }
            let staleIDs = records.dropFirst(maxSnapshotsToKeep).map(\.recordID)
            try await deleteRecords(ids: staleIDs)
        } catch {
            // Cleanup failures are non-fatal.
        }
    }

    private func performQuery(query: CKQuery, limit: Int) async throws -> [CKRecord] {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[CKRecord], Error>) in
            var fetched: [CKRecord] = []
            let lock = NSLock()

            let operation = CKQueryOperation(query: query)
            operation.resultsLimit = limit
            operation.recordMatchedBlock = { _, result in
                if case .success(let record) = result {
                    lock.lock()
                    fetched.append(record)
                    lock.unlock()
                }
            }
            operation.queryResultBlock = { result in
                switch result {
                case .success:
                    continuation.resume(returning: fetched)
                case .failure(let error):
                    continuation.resume(throwing: error)
                }
            }

            database.add(operation)
        }
    }

    private func deleteRecords(ids: [CKRecord.ID]) async throws {
        guard !ids.isEmpty else { return }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let operation = CKModifyRecordsOperation(recordsToSave: nil, recordIDsToDelete: ids)
            operation.modifyRecordsResultBlock = { result in
                switch result {
                case .success:
                    continuation.resume(returning: ())
                case .failure(let error):
                    continuation.resume(throwing: error)
                }
            }
            database.add(operation)
        }
    }
}

struct CloudGameStateSnapshot: Codable {
    let schemaVersion: Int
    let updatedAt: Date
    let deviceID: String
    let player: Player
    let dailyQuests: [DailyQuest]
    let bossFights: [BossFight]
    let recentActivity: [ActivityLogEntry]
    let questHistory: [QuestHistoryRecord]
    let trackedLocations: [TrackedLocation]
    /// Optional: snapshots from older app versions don't carry it.
    let pendingLootBoxes: [LootBox]?
}
