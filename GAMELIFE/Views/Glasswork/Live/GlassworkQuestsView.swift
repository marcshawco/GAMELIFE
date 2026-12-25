//
//  GlassworkQuestsView.swift
//  GAMELIFE
//
//  Live Glasswork Quests tab — wired to GameEngine. Mirrors the Praxis Demo
//  prototype: header + day progress + filter chips + tappable quest cards
//  with checkbox completion → triggers the Quest Cleared modal with the
//  real reward payload. FAB opens the existing QuestFormSheet for create.
//

import SwiftUI

struct GlassworkQuestsView: View {
    @EnvironmentObject var gameEngine: GameEngine
    @ObservedObject private var deepLinks = DeepLinkManager.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filter: QuestFilter = .all
    @State private var editingQuest: DailyQuest?
    @State private var highlightedQuestID: UUID?
    /// Reward summary held back while the level-up screen is showing.
    @State private var messageAfterLevelUp: SystemMessage?
    @State private var showAddSheet = false
    @State private var clearedPayload: ClearedQuestPayload?
    @State private var expandedSubtaskQuestIDs: Set<UUID> = []
    @State private var questPendingDelete: DailyQuest?
    @State private var showDeleteConfirm = false

    enum QuestFilter: String, CaseIterable {
        case all = "ALL"
        case daily = "DAILY"
        case weekly = "WEEKLY+"
        case boss = "BOSS"

        func matches(_ quest: DailyQuest) -> Bool {
            switch self {
            case .all:
                return true
            case .daily:
                return quest.frequency == .hourly || quest.frequency == .daily
            case .weekly:
                return quest.frequency != .hourly && quest.frequency != .daily
            case .boss:
                return quest.linkedBossID != nil || quest.linkedDynamicBossID != nil
            }
        }
    }

    struct ClearedQuestPayload: Identifiable {
        let id = UUID()
        let title: String
        let primaryStat: String
        let xpAwarded: Int
        let goldAwarded: Int
        let statGains: [(StatType, Int)]
        let foundLoot: Bool
    }

    var body: some View {
        let quests = gameEngine.dailyQuests
        let doneCount = quests.filter { $0.status == .completed }.count
        let totalCount = quests.count
        let dayPct = totalCount == 0 ? 0 : Double(doneCount) / Double(totalCount)

        ZStack(alignment: .bottom) {
            ZStack {
                GW.bg.ignoresSafeArea()
                GWAurora().ignoresSafeArea()

                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 14) {
                            header(doneCount: doneCount, totalCount: totalCount)
                            dayProgressCard(pct: dayPct)
                            filterStrip
                            questList(quests: visibleQuests)
                            Color.clear.frame(height: 8)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 130)
                        .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.85),
                                   value: visibleQuests.map(\.id))
                    }
                    .refreshable {
                        await gameEngine.refreshExternalTrackingTransaction()
                    }
                    .onAppear { followDeepLink(proxy) }
                    .onChange(of: deepLinks.pendingLink) { _, _ in followDeepLink(proxy) }
                }
            }

            HStack {
                if gameEngine.canUndoLatestQuestCompletion {
                    undoPill
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                Spacer()
                Button { showAddSheet = true } label: {
                    Text("+")
                        .font(GW.display(28, weight: .regular))
                        .foregroundStyle(GW.bg)
                        .frame(width: 56, height: 56)
                        .background(Circle().fill(GW.grad))
                        .overlay(Circle().stroke(Color.white.opacity(0.1), lineWidth: 1))
                        .shadow(color: GW.pink.opacity(0.4), radius: 14, x: 0, y: 8)
                }
                .buttonStyle(GWPressStyle(scale: 0.9))
                .accessibilityLabel("Add quest")
            }
            .padding(.leading, 16)
            .padding(.trailing, 18)
            .padding(.bottom, 16)
            .animation(.spring(response: 0.35, dampingFraction: 0.85),
                       value: gameEngine.canUndoLatestQuestCompletion)
        }
        .foregroundStyle(GW.ink)
        
        .sheet(isPresented: $showAddSheet) {
            QuestFormSheet(mode: .add)
        }
        .sheet(item: $editingQuest) { quest in
            QuestFormSheet(mode: .edit(quest))
        }
        .onChange(of: gameEngine.showLevelUpAlert) { _, isShowing in
            guard !isShowing, let message = messageAfterLevelUp else { return }
            messageAfterLevelUp = nil
            SystemMessageHelper.show(message)
        }
        .fullScreenCover(item: $clearedPayload) { payload in
            GlassworkQuestClearedModal(
                questTitle: payload.title,
                primaryStat: payload.primaryStat,
                xpAwarded: payload.xpAwarded,
                goldAwarded: payload.goldAwarded,
                statGains: payload.statGains,
                foundLoot: payload.foundLoot,
                onClose: { clearedPayload = nil }
            )
            .presentationBackground(.clear)
        }
        .alert("Delete Quest?", isPresented: $showDeleteConfirm, presenting: questPendingDelete) { quest in
            Button("Cancel", role: .cancel) { questPendingDelete = nil }
            Button("Delete", role: .destructive) {
                gameEngine.deleteQuest(quest.id)
                questPendingDelete = nil
            }
        } message: { quest in
            Text("\"\(quest.title)\" will be removed. This action cannot be undone.")
        }
    }

    // MARK: - Header

    private func header(doneCount: Int, totalCount: Int) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text("QUEST LOG")
                    .font(GW.mono(10, weight: .medium))
                    .tracking(2)
                    .foregroundStyle(GW.mute)
                Text("Today")
                    .font(GW.display(26, weight: .semibold))
                    .tracking(-0.5)
                    .foregroundStyle(GW.ink)
            }
            Spacer()
            GWPill(text: totalCount == 0 ? "NO QUESTS" : "\(doneCount)/\(totalCount) CLEARED",
                   color: GW.cyan,
                   bg: GW.cyan.opacity(0.07),
                   border: GW.cyan.opacity(0.33))
        }
    }

    private func dayProgressCard(pct: Double) -> some View {
        GWCard(paddingX: 14, paddingY: 12) {
            VStack(spacing: 8) {
                HStack {
                    Text("DAY PROGRESS")
                        .font(GW.mono(10))
                        .tracking(1)
                        .foregroundStyle(GW.mute)
                    Spacer()
                    Text("\(Int(pct * 100))%")
                        .font(GW.mono(10))
                        .tracking(1)
                        .foregroundStyle(GW.mute)
                }
                GWBar(pct: pct, height: 6)
            }
        }
    }

    private var filterStrip: some View {
        HStack(spacing: 6) {
            ForEach(QuestFilter.allCases, id: \.self) { option in
                Button {
                    guard filter != option else { return }
                    HapticManager.shared.selection()
                    filter = option
                } label: {
                    GWFilterChip(label: option.rawValue, active: filter == option)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(GWPressStyle())
                .accessibilityAddTraits(filter == option ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.vertical, -8)
    }

    /// Open quests first, so what's left to do is never below what's done.
    private var visibleQuests: [DailyQuest] {
        let matching = gameEngine.dailyQuests.filter(filter.matches)
        return matching.filter { $0.status != .completed }
            + matching.filter { $0.status == .completed }
    }

    private var undoPill: some View {
        Button {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                _ = gameEngine.undoLastQuestCompletion()
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(GW.cyan)
                Text("Undo \(gameEngine.lastUndoQuestTitle ?? "completion")")
                    .font(GW.sans(13, weight: .medium))
                    .foregroundStyle(GW.ink)
                    .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            .background(Capsule().fill(.ultraThinMaterial))
            .overlay(Capsule().stroke(GW.hairlineHi, lineWidth: 1))
        }
        .buttonStyle(GWPressStyle())
    }

    private func followDeepLink(_ proxy: ScrollViewProxy) {
        guard let link = deepLinks.pendingLink,
              case .quests(let questID?) = link.route else { return }
        deepLinks.consume(link)
        guard gameEngine.dailyQuests.contains(where: { $0.id == questID }) else { return }

        filter = .all
        // Wait for the tab switch and any filter change to lay out.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) {
                proxy.scrollTo(questID, anchor: .center)
                highlightedQuestID = questID
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            withAnimation(.easeOut(duration: 0.5)) {
                if highlightedQuestID == questID { highlightedQuestID = nil }
            }
        }
    }

    // MARK: - Quest list

    @ViewBuilder
    private func questList(quests: [DailyQuest]) -> some View {
        if quests.isEmpty {
            GWCard(paddingX: 14, paddingY: 18) {
                VStack(spacing: 6) {
                    Text(gameEngine.dailyQuests.isEmpty ? "No quests yet" : "Nothing in this filter")
                        .font(GW.sans(14, weight: .semibold))
                        .foregroundStyle(GW.ink)
                    Text(gameEngine.dailyQuests.isEmpty
                         ? "Tap the + button to summon your first one."
                         : "Switch back to ALL to see every quest.")
                        .font(GW.sans(12))
                        .foregroundStyle(GW.mute)
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            ForEach(quests, id: \.id) { q in
                SwipeToDeleteContainer(cornerRadius: 18, onDelete: {
                    questPendingDelete = q
                    showDeleteConfirm = true
                }) {
                    questCard(q)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(GW.cyan, lineWidth: 2)
                                .opacity(highlightedQuestID == q.id ? 1 : 0)
                                .allowsHitTesting(false)
                        )
                }
                .id(q.id)
                .transition(.opacity)
                .contextMenu {
                    Button {
                        editingQuest = q
                    } label: {
                        Label("Edit Quest", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        questPendingDelete = q
                        showDeleteConfirm = true
                    } label: {
                        Label("Delete Quest", systemImage: "trash")
                    }
                }
            }
        }
    }

    private func questCard(_ q: DailyQuest) -> some View {
        let done = q.status == .completed
        let progress = q.normalizedProgress
        let active = !done && progress > 0
        let primaryStat = q.targetStats.first?.rawValue ?? "—"

        return GWCard(paddingX: 14, paddingY: 12) {
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    Button { tapComplete(q) } label: {
                        completionBadge(done: done, active: active, progress: progress)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(GWPressStyle(scale: 0.85))
                    .disabled(done)
                    // 44pt touch target without moving the 28pt badge.
                    .padding(-8)
                    .accessibilityLabel(done ? "\(q.title), completed" : "Complete \(q.title)")

                    VStack(alignment: .leading, spacing: 3) {
                        Text(q.title)
                            .font(GW.sans(13, weight: .medium))
                            .foregroundStyle(done ? GW.mute : GW.ink)
                            .strikethrough(done)
                        Text(q.description.uppercased())
                            .font(GW.mono(9))
                            .tracking(0.5)
                            .foregroundStyle(GW.mute)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("+\(q.xpReward)")
                            .font(GW.mono(10))
                            .foregroundStyle(GW.cyan)
                        // Optional quests pay XP only.
                        Text(q.isOptional ? "XP ONLY" : "+\(q.goldReward)g")
                            .font(GW.mono(9))
                            .foregroundStyle(q.isOptional ? GW.mute : GW.amber)
                    }
                }
                if active {
                    GWBar(pct: progress, height: 3, glow: false)
                }
                HStack(spacing: 8) {
                    Text("\(primaryStat) primary")
                        .font(GW.mono(8))
                        .tracking(1)
                        .foregroundStyle(GW.mute)

                    Spacer()

                    if q.hasSubtasks {
                        subtaskDropDownButton(for: q)
                    }
                }

                if q.hasSubtasks && expandedSubtaskQuestIDs.contains(q.id) {
                    subtaskDropDownList(for: q)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
        .opacity(done ? 0.55 : 1)
    }

    private func subtaskDropDownButton(for quest: DailyQuest) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                if expandedSubtaskQuestIDs.contains(quest.id) {
                    expandedSubtaskQuestIDs.remove(quest.id)
                } else {
                    expandedSubtaskQuestIDs.insert(quest.id)
                }
            }
            HapticManager.shared.selection()
        } label: {
            HStack(spacing: 5) {
                Text("\(quest.completedSubtaskCount)/\(quest.subtasks.count) STEPS")
                    .font(GW.mono(8, weight: .medium))
                    .tracking(1)
                Image(systemName: expandedSubtaskQuestIDs.contains(quest.id) ? "chevron.up" : "chevron.down")
                    .font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(GW.cyan)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Capsule().fill(GW.cyan.opacity(0.07)))
            .overlay(Capsule().stroke(GW.cyan.opacity(0.26), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Toggle subtasks")
    }

    private func subtaskDropDownList(for quest: DailyQuest) -> some View {
        VStack(spacing: 6) {
            ForEach(Array(quest.subtasks.enumerated()), id: \.element.id) { index, subtask in
                Button {
                    tapSubtask(subtask, in: quest)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: subtask.isCompleted ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(subtask.isCompleted ? GW.cyan : GW.mute)
                            .frame(width: 16)

                        Text(subtask.title.uppercased())
                            .font(GW.mono(8))
                            .tracking(0.7)
                            .foregroundStyle(subtask.isCompleted ? GW.mute : GW.ink)
                            .strikethrough(subtask.isCompleted)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Text(subtaskRewardText(for: quest, index: index))
                            .font(GW.mono(8))
                            .foregroundStyle(GW.cyan)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 7)
                    .padding(.horizontal, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(GW.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(GW.hairline, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .disabled(subtask.isCompleted || quest.status == .completed)
            }
        }
        .padding(.top, 2)
    }

    private func subtaskRewardText(for quest: DailyQuest, index: Int) -> String {
        let xp = quest.subtaskXPReward(at: index)
        let gold = quest.subtaskGoldReward(at: index)
        if gold > 0 {
            return "+\(xp) +\(gold)g"
        }
        return "+\(xp)"
    }

    private func completionBadge(done: Bool, active: Bool, progress: Double) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(done ? AnyShapeStyle(GW.grad)
                      : active ? AnyShapeStyle(GW.cyan.opacity(0.08))
                      : AnyShapeStyle(Color.clear))
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(done ? GW.cyan
                        : active ? GW.cyan.opacity(0.53)
                        : GW.hairlineHi,
                        lineWidth: 1.5)
            if done {
                Text("✓").font(GW.mono(10, weight: .bold)).foregroundStyle(GW.bg)
            } else if active {
                Text("\(Int(progress * 100))")
                    .font(GW.mono(10, weight: .bold))
                    .foregroundStyle(GW.cyan)
            } else {
                Text("◇").font(GW.mono(10, weight: .bold)).foregroundStyle(GW.cyan)
            }
        }
        .frame(width: 28, height: 28)
        .contentShape(Rectangle())
    }

    // MARK: - Actions

    private func tapComplete(_ q: DailyQuest) {
        guard q.status != .completed else { return }
        let result = gameEngine.completeQuest(q)
        guard result.success else { return }

        presentRewards(result, title: q.title, quest: q)
    }

    private func tapSubtask(_ subtask: QuestSubtask, in quest: DailyQuest) {
        guard !subtask.isCompleted, quest.status != .completed else { return }
        let result = gameEngine.completeQuestSubtask(questID: quest.id, subtaskID: subtask.id)
        guard result.success else { return }

        if result.isQuestComplete {
            presentRewards(result, title: quest.title, quest: quest)
        } else {
            // One step of several: confirm it without interrupting the next tap.
            SystemMessageHelper.show(SystemMessage(
                type: .success,
                title: "Step Cleared",
                message: rewardSummary(result, title: subtask.title),
                duration: 2
            ))
        }
    }

    /// The engine already plays the completion haptic.
    private func presentRewards(_ result: QuestCompletionResult, title: String, quest: DailyQuest) {
        if gameEngine.showLevelUpAlert {
            // Two full-screen covers can't present at once, and the level-up wins.
            messageAfterLevelUp = SystemMessage(
                type: .questComplete,
                title: "Quest Complete",
                message: rewardSummary(result, title: title)
            )
            return
        }
        clearedPayload = ClearedQuestPayload(
            title: title,
            primaryStat: quest.targetStats.first?.rawValue ?? "—",
            xpAwarded: result.xpAwarded,
            goldAwarded: result.goldAwarded,
            statGains: result.statGains,
            foundLoot: result.lootBox != nil
        )
    }

    private func rewardSummary(_ result: QuestCompletionResult, title: String) -> String {
        var summary = "\(title) · +\(result.xpAwarded) XP"
        if result.goldAwarded > 0 { summary += ", +\(result.goldAwarded) gold" }
        if result.lootBox != nil { summary += ", loot box" }
        return summary
    }
}
