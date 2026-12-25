//
//  GlassworkQuestClearedModal.swift
//  GAMELIFE
//
//  Burst-ring + diamond ✓ + rewards card overlay. Triggered when a quest
//  is tapped complete from the live Glasswork Quests tab. Ported from the
//  Praxis Demo's QuestClearedModal but parameterised over the real
//  QuestCompletionResult so XP / gold / stat gains reflect what just landed.
//

import SwiftUI

struct GlassworkQuestClearedModal: View {
    let questTitle: String
    let primaryStat: String
    let xpAwarded: Int
    let goldAwarded: Int
    let statGains: [(StatType, Int)]
    var foundLoot: Bool = false
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var burst = false
    @State private var rewardsShown = false
    @State private var diamondScale: CGFloat = 0.2
    @State private var diamondOpacity: Double = 0

    var body: some View {
        ZStack {
            GW.bg.opacity(0.85).ignoresSafeArea()
            GWAurora().opacity(0.4).ignoresSafeArea()

            // Burst rings
            ZStack {
                ForEach(Array([300, 220, 150, 90].enumerated()), id: \.offset) { idx, d in
                    let opacityHex = ["66", "44", "22", "11"][idx]
                    let isPink = idx % 2 != 0
                    let base = isPink ? GW.pink : GW.cyan
                    Circle()
                        .stroke(base.opacity(hexOpacity(opacityHex)), lineWidth: 1)
                        .frame(width: CGFloat(d), height: CGFloat(d))
                        .background(
                            Group {
                                if idx == 3 {
                                    Circle().fill(
                                        RadialGradient(colors: [GW.pink.opacity(0.33), .clear],
                                                       center: .center,
                                                       startRadius: 0,
                                                       endRadius: CGFloat(d) / 2)
                                    )
                                }
                            }
                        )
                        // Inner rings leave first, so the burst reads as a wave.
                        .scaleEffect(burst || reduceMotion ? 1 : 0.2)
                        .opacity(burst ? 1 : 0)
                        .animation(
                            .easeOut(duration: 0.6).delay(reduceMotion ? 0 : Double(3 - idx) * 0.07),
                            value: burst
                        )
                }
            }
            .offset(y: -160)

            VStack(spacing: 0) {
                VStack(spacing: 6) {
                    Text("[ SYSTEM · NOW ]")
                        .font(GW.mono(10, weight: .medium))
                        .tracking(3)
                        .foregroundStyle(GW.cyan)
                    Text("Quest Cleared")
                        .font(GW.display(30, weight: .semibold))
                        .tracking(-0.5)
                        .foregroundStyle(GW.ink)
                    Text("\(questTitle.uppercased()) · \(primaryStat)")
                        .font(GW.mono(11))
                        .tracking(1.2)
                        .foregroundStyle(GW.mute)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.top, 80)

                Spacer(minLength: 40)

                // Diamond glyph
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(GW.grad)
                        .frame(width: 96, height: 96)
                        .rotationEffect(.degrees(45))
                        .shadow(color: GW.pink.opacity(0.65), radius: 30)
                        .shadow(color: GW.cyan.opacity(0.35), radius: 60)
                    Text("✓")
                        .font(GW.mono(32, weight: .heavy))
                        .foregroundStyle(GW.bg)
                }
                .scaleEffect(diamondScale)
                .opacity(diamondOpacity)

                Spacer(minLength: 36)

                rewardsCard
                    .offset(y: rewardsShown || reduceMotion ? 0 : 24)
                    .opacity(rewardsShown ? 1 : 0)
                    .padding(.horizontal, 22)
                    .padding(.bottom, 16)

                HStack(spacing: 10) {
                    ShareLink(item: shareText) {
                        Text("SHARE")
                            .font(GW.sans(14, weight: .semibold))
                            .tracking(0.2)
                            .foregroundStyle(GW.ink)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity)
                            .background(Capsule().fill(GW.surface))
                            .overlay(Capsule().stroke(GW.hairline, lineWidth: 1))
                    }
                    .buttonStyle(GWPressStyle())
                    GWButton(label: "CONTINUE", variant: .primary) { onClose() }
                        .layoutPriority(1.4)
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 32)
            }
        }
        .foregroundStyle(GW.ink)
        
        .onAppear {
            burst = true
            if reduceMotion { diamondScale = 1 }
            withAnimation(reduceMotion
                          ? .easeOut(duration: 0.25)
                          : .spring(response: 0.5, dampingFraction: 0.6).delay(0.1)) {
                diamondScale = 1
                diamondOpacity = 1
            }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.85).delay(0.25)) {
                rewardsShown = true
            }
        }
    }

    private var shareText: String {
        "Quest cleared: \(questTitle) (+\(xpAwarded) XP) in PRAXIS"
    }

    private var rewardsCard: some View {
        GWCard(paddingX: 16, paddingY: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("REWARDS")
                    .font(GW.mono(9, weight: .medium))
                    .tracking(2)
                    .foregroundStyle(GW.mute)
                rewardRow("Experience", "+\(xpAwarded) XP",  GW.cyan)
                if goldAwarded > 0 {
                    rewardRow("Gold", "+\(goldAwarded) g", GW.amber)
                }
                if foundLoot {
                    rewardRow("Critical success", "Loot box", GW.gold)
                }
                ForEach(Array(statGains.enumerated()), id: \.offset) { _, gain in
                    rewardRow("\(gain.0.rawValue) stat", "+\(gain.1)", GW.pink)
                }
            }
        }
    }

    private func rewardRow(_ label: String, _ value: String, _ tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(GW.sans(13))
                .foregroundStyle(GW.inkSoft)
            Spacer()
            Text(value)
                .font(GW.display(18, weight: .bold))
                .foregroundStyle(tint)
        }
    }

    private func hexOpacity(_ hex: String) -> Double {
        var i: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&i)
        return Double(i) / 255
    }
}
