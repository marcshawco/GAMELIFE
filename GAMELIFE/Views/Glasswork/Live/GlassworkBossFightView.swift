//
//  GlassworkBossFightView.swift
//  GAMELIFE
//
//  Live Boss Fight detail — ringed sigil, boss meta, HP bar, strike log
//  (micro-tasks · tappable, with inline add), goal logging for manual goals,
//  and RETREAT / STRIKE NOW. STRIKE completes the first pending micro-task.
//  Defeating the boss swaps in the victory screen.
//

import SwiftUI

struct GlassworkBossFightView: View {
    @EnvironmentObject var gameEngine: GameEngine
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let bossID: UUID
    /// Captured once: the list recolours by position when a boss is removed.
    @State private var hue: Double

    @State private var flashDamage = false
    @State private var hitPulse = false
    /// The engine removes a defeated boss, so keep a copy for the victory screen.
    @State private var lastSeenBoss: BossFight?
    @State private var openedAt = Date()
    @State private var newStrikeTitle = ""
    @State private var newStrikeDifficulty: QuestDifficulty = .normal
    @State private var showProgressPrompt = false
    @State private var progressText = ""

    init(bossID: UUID, hue: Double) {
        self.bossID = bossID
        _hue = State(initialValue: hue)
    }

    private var boss: BossFight? {
        gameEngine.activeBossFights.first(where: { $0.id == bossID })
    }

    /// Distinguishes a kill from a boss that was abandoned or synced away.
    private var wasDefeated: Bool {
        guard let lastSeenBoss else { return false }
        return gameEngine.recentActivity.contains {
            $0.type == .bossDefeated && $0.title == lastSeenBoss.title && $0.timestamp >= openedAt
        }
    }

    var body: some View {
        ZStack {
            GW.bg.ignoresSafeArea()
            tintedAurora(glow: Color.hsl(hue, 80, 60)).ignoresSafeArea()
            GWDotGrid(opacity: 0.06).opacity(0.55).ignoresSafeArea()

            if let b = boss {
                content(boss: b)
                    .transition(.opacity)
            } else {
                endScreen
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .foregroundStyle(GW.ink)
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: boss == nil)
        .onAppear { lastSeenBoss = boss ?? lastSeenBoss }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden)
    }

    // MARK: end screen

    private var endScreen: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: wasDefeated ? "crown.fill" : "bolt.shield")
                .font(.system(size: 60, weight: .semibold))
                .foregroundStyle(wasDefeated ? GW.gold : GW.mute)
                .shadow(color: GW.gold.opacity(wasDefeated ? 0.5 : 0), radius: 20)
            VStack(spacing: 6) {
                Text(wasDefeated ? "[ BOSS DEFEATED ]" : "[ FIGHT OVER ]")
                    .font(GW.mono(10, weight: .medium))
                    .tracking(3)
                    .foregroundStyle(wasDefeated ? GW.gold : GW.mute)
                Text(lastSeenBoss?.title ?? "This boss is gone")
                    .font(GW.display(28, weight: .bold))
                    .tracking(-0.5)
                    .multilineTextAlignment(.center)
            }
            if wasDefeated, let fallen = lastSeenBoss {
                HStack(spacing: 18) {
                    Text("+\(fallen.xpReward) XP").foregroundStyle(GW.cyan)
                    Text("+\(fallen.goldReward) g").foregroundStyle(GW.amber)
                }
                .font(GW.display(18, weight: .bold))
                Text("A loot box is waiting on your Status tab.")
                    .font(GW.sans(13))
                    .foregroundStyle(GW.mute)
            }
            Spacer()
            GWButton(label: "CONTINUE", variant: .primary) { dismiss() }
                .padding(.bottom, 32)
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity)
    }

    // MARK: fight

    private func content(boss b: BossFight) -> some View {
        let glow = Color.hsl(hue, 80, 60)
        let pct = b.hpPercentage
        let pending = b.microTasks.filter { !$0.isCompleted }

        return ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                topBar(boss: b)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                sigilRing(boss: b, glow: glow)
                    .padding(.top, 24)

                VStack(spacing: 4) {
                    Text(b.targetStats.first.map { $0.rawValue } ?? "BOSS")
                        .font(GW.mono(10, weight: .medium))
                        .tracking(3)
                        .foregroundStyle(glow)
                    Text(b.title)
                        .font(GW.display(26, weight: .bold))
                        .tracking(-0.5)
                        .foregroundStyle(GW.ink)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    Text(b.description)
                        .font(GW.sans(12))
                        .foregroundStyle(GW.mute)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
                .padding(.top, 18)
                .padding(.horizontal, 16)

                VStack(spacing: 6) {
                    HStack {
                        Text("BOSS HP")
                            .font(GW.mono(10))
                            .tracking(1)
                            .foregroundStyle(GW.mute)
                        Spacer()
                        Text("\(b.remainingHP.formatted()) / \(b.maxHP.formatted())")
                            .font(GW.mono(10))
                            .tracking(1)
                            .foregroundStyle(glow)
                            .contentTransition(.numericText())
                            .animation(.default, value: b.remainingHP)
                    }
                    GWBar(pct: pct,
                          height: 8,
                          gradient: AnyShapeStyle(
                              LinearGradient(colors: [glow, GW.pink],
                                             startPoint: .leading, endPoint: .trailing)
                          ),
                          glow: false)
                }
                .padding(.top, 16)
                .padding(.horizontal, 22)

                VStack(spacing: 12) {
                    if let goal = b.dynamicGoal {
                        goalCard(goal, boss: b)
                    }
                    strikeLog(boss: b, pending: pending)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 20)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                GWButton(label: "RETREAT", variant: .ghost) { dismiss() }
                GWButton(label: pending.isEmpty ? "NO STRIKES" : "STRIKE NOW",
                         variant: .danger) {
                    guard let task = pending.first else { return }
                    strike(task)
                }
                .layoutPriority(1.6)
                .opacity(pending.isEmpty ? 0.45 : 1)
                .disabled(pending.isEmpty)
            }
            .padding(.horizontal, 22)
            .padding(.top, 10)
            .padding(.bottom, 16)
            .background(GW.bg.opacity(0.9).ignoresSafeArea())
        }
        .onChange(of: b.remainingHP) { _, _ in lastSeenBoss = b }
        .alert("Log progress", isPresented: $showProgressPrompt) {
            TextField("Current value", text: $progressText)
                .keyboardType(.decimalPad)
            Button("Cancel", role: .cancel) { }
            Button("Save") { logProgress() }
        } message: {
            if let goal = b.dynamicGoal {
                Text("Enter your current total (\(goal.unitLabel)). Target: \(goal.targetValue.formatted()).")
            }
        }
    }

    // MARK: actions

    private func strike(_ task: MicroTask) {
        // The engine plays the matching hit or defeat haptic.
        guard let result = gameEngine.completeMicroTask(bossId: bossID, taskId: task.id),
              !result.bossDefeated else { return }

        withAnimation(.easeOut(duration: 0.18)) { flashDamage = true }
        if !reduceMotion {
            withAnimation(.spring(response: 0.15, dampingFraction: 0.5)) { hitPulse = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.45)) { hitPulse = false }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            withAnimation(.easeIn(duration: 0.2)) { flashDamage = false }
        }
    }

    private func addStrike() {
        let title = newStrikeTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            gameEngine.addMicroTask(to: bossID, title: title, difficulty: newStrikeDifficulty)
        }
        HapticManager.shared.selection()
        newStrikeTitle = ""
    }

    private func logProgress() {
        // Accepts "1,5" as well as "1.5", depending on the keyboard's locale.
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        let trimmed = progressText.trimmingCharacters(in: .whitespaces)
        guard let value = formatter.number(from: trimmed)?.doubleValue ?? Double(trimmed),
              value.isFinite, value >= 0 else {
            SystemMessageHelper.showWarning("That isn't a number. Progress was not changed.")
            return
        }
        gameEngine.updateDynamicBossCurrentValue(bossId: bossID, currentValue: value)
        HapticManager.shared.success()
    }

    // MARK: subviews

    private func topBar(boss b: BossFight) -> some View {
        let days = max(0, Calendar.current.dateComponents([.day], from: b.createdAt, to: Date()).day ?? 0)
        let span: String = {
            if let dl = b.deadline {
                let total = max(1, Calendar.current.dateComponents([.day], from: b.createdAt, to: dl).day ?? 30)
                return "\(days) / \(total)"
            }
            return "\(days)"
        }()
        return HStack {
            Button { dismiss() } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(GW.surface)
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(GW.hairline))
                    Text("‹").font(GW.mono(18)).foregroundStyle(GW.mute)
                }
                .frame(width: 36, height: 36)
            }
            .buttonStyle(GWPressStyle())
            .accessibilityLabel("Back")
            Spacer()
            Text("BOSS · DAY \(span)")
                .font(GW.mono(9, weight: .medium))
                .tracking(2)
                .foregroundStyle(GW.mute)
            Spacer()
            Color.clear.frame(width: 36, height: 36)
        }
    }

    private func sigilRing(boss b: BossFight, glow: Color) -> some View {
        ZStack {
            Circle()
                .stroke(GW.hairlineHi, lineWidth: 1.5)
                .frame(width: 200, height: 200)
            Circle()
                .trim(from: 0, to: b.hpPercentage)
                .stroke(
                    LinearGradient(colors: [glow, GW.pink],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    style: StrokeStyle(lineWidth: 3, lineCap: .round)
                )
                .frame(width: 200, height: 200)
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.6), value: b.hpPercentage)

            Canvas { ctx, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                for i in 0..<60 {
                    let a = CGFloat(i) / 60 * .pi * 2 - .pi / 2
                    let r1: CGFloat = 86, r2: CGFloat = 90
                    let start = CGPoint(x: center.x + cos(a) * r1, y: center.y + sin(a) * r1)
                    let end   = CGPoint(x: center.x + cos(a) * r2, y: center.y + sin(a) * r2)
                    var p = Path(); p.move(to: start); p.addLine(to: end)
                    ctx.stroke(p, with: .color(GW.hairlineHi), lineWidth: 1)
                }
            }
            .frame(width: 220, height: 220)

            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color.hsl(hue, 65, 50), Color.hsl(hue, 60, 18)],
                            center: UnitPoint(x: 0.3, y: 0.3),
                            startRadius: 4,
                            endRadius: 140
                        )
                    )
                    .overlay(Circle().stroke(Color.white.opacity(0.12), lineWidth: 1))
                    .shadow(color: glow.opacity(0.45), radius: 40)
                Text(String(b.title.prefix(1)).uppercased())
                    .font(GW.display(64, weight: .bold))
                    .foregroundStyle(GW.ink)
                    .shadow(color: .black.opacity(0.6), radius: 4, y: 2)
            }
            .frame(width: 144, height: 144)
            .scaleEffect(hitPulse ? 0.9 : 1)

            if flashDamage {
                Text("−\(b.lastDamageDealt) HP")
                    .font(GW.mono(11, weight: .bold))
                    .foregroundStyle(GW.ink)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(GW.gradDanger))
                    .shadow(color: GW.danger.opacity(0.45), radius: 12)
                    .rotationEffect(.degrees(8))
                    .offset(x: 84, y: -92)
                    .transition(.opacity.combined(with: .scale))
            }
        }
        .frame(width: 220, height: 220)
    }

    private func goalCard(_ goal: DynamicBossGoal, boss b: BossFight) -> some View {
        GWCard(paddingX: 14, paddingY: 12) {
            HStack(spacing: 12) {
                Image(systemName: goal.type.icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(GW.cyan)
                VStack(alignment: .leading, spacing: 2) {
                    Text(goal.type.displayName)
                        .font(GW.sans(13, weight: .medium))
                    Text("\(goal.currentValue.formatted(.number.precision(.fractionLength(0...1)))) of \(goal.targetValue.formatted(.number.precision(.fractionLength(0...1)))) \(goal.unitLabel)")
                        .font(GW.mono(10))
                        .foregroundStyle(GW.mute)
                }
                Spacer(minLength: 6)
                // Health overwrites its own goals, so only manual ones are editable.
                if goal.type.isHealthKitDriven {
                    GWPill(text: "HEALTH")
                } else {
                    Button {
                        progressText = ""
                        showProgressPrompt = true
                    } label: {
                        GWPill(text: "LOG",
                               color: GW.cyan,
                               bg: GW.cyan.opacity(0.07),
                               border: GW.cyan.opacity(0.33))
                            .frame(minWidth: 54, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(GWPressStyle())
                    .accessibilityLabel("Log progress for \(b.title)")
                }
            }
        }
    }

    private var addStrikeRow: some View {
        HStack(spacing: 8) {
            TextField("Add a strike", text: $newStrikeTitle)
                .font(GW.sans(13))
                .textFieldStyle(.plain)
                .submitLabel(.done)
                .onSubmit(addStrike)
            Menu {
                Picker("Difficulty", selection: $newStrikeDifficulty) {
                    ForEach(QuestDifficulty.allCases, id: \.self) { level in
                        Text(level.rawValue).tag(level)
                    }
                }
            } label: {
                Text(newStrikeDifficulty.rawValue.uppercased())
                    .font(GW.mono(9, weight: .medium))
                    .tracking(1)
                    .foregroundStyle(GW.mute)
                    .frame(minHeight: 44)
            }
            .accessibilityLabel("Strike difficulty, \(newStrikeDifficulty.rawValue)")
            Button(action: addStrike) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(GW.cyan)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(GWPressStyle())
            .disabled(newStrikeTitle.trimmingCharacters(in: .whitespaces).isEmpty)
            .accessibilityLabel("Add strike")
        }
    }

    private func strikeLog(boss b: BossFight, pending: [MicroTask]) -> some View {
        GWCard(paddingX: 14, paddingY: 12) {
            VStack(spacing: 10) {
                HStack {
                    Text("STRIKES · \(pending.count) READY")
                        .font(GW.mono(9, weight: .medium))
                        .tracking(2)
                        .foregroundStyle(GW.mute)
                    Spacer()
                    if b.lastDamageDealt > 0 {
                        Text("−\(b.lastDamageDealt) HP")
                            .font(GW.mono(9, weight: .medium))
                            .tracking(2)
                            .foregroundStyle(GW.danger)
                    }
                }

                if b.microTasks.isEmpty {
                    Text("No strikes yet. Link a daily quest or add one below to start dealing damage.")
                        .font(GW.sans(12))
                        .foregroundStyle(GW.mute)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(spacing: 8) {
                        // Ready strikes first, then the most recent hits.
                        ForEach(pending + b.microTasks.filter(\.isCompleted).suffix(4).reversed()) { task in
                            strikeRow(task: task)
                        }
                    }
                }
                Divider().overlay(GW.hairline)
                addStrikeRow
            }
        }
    }

    private func strikeRow(task: MicroTask) -> some View {
        let done = task.isCompleted
        return Button { strike(task) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(done ? "✓" : "◇")
                    .font(GW.mono(11, weight: .bold))
                    .foregroundStyle(done ? GW.good : GW.cyan)
                    .frame(width: 18, alignment: .leading)
                Text(task.title)
                    .font(GW.sans(12))
                    .foregroundStyle(done ? GW.mute : GW.inkSoft)
                    .strikethrough(done)
                Spacer(minLength: 6)
                Text(done ? "DEALT" : "−\(task.damage(playerLevel: gameEngine.player.level))")
                    .font(GW.mono(10))
                    .foregroundStyle(done ? GW.mute : GW.danger)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(GWPressStyle(scale: 0.98))
        .disabled(done)
    }

    private func tintedAurora(glow: Color) -> some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            func ellipse(_ center: CGPoint, _ rx: CGFloat, _ ry: CGFloat, _ c: Color) {
                let rect = CGRect(x: center.x - rx, y: center.y - ry, width: rx * 2, height: ry * 2)
                let g = Gradient(colors: [c, c.opacity(0)])
                ctx.fill(Path(ellipseIn: rect),
                         with: .radialGradient(g, center: center,
                                               startRadius: 0,
                                               endRadius: max(rx, ry)))
            }
            ellipse(CGPoint(x: w * 0.5, y: h * 0.3), w * 0.8, h * 0.5,
                    Color.hsl(hue, 70, 35).opacity(0.6))
            ellipse(CGPoint(x: w * 0.8, y: h * 1.0), w * 0.6, h * 0.4,
                    GW.pink.opacity(0.2))
        }
    }
}
