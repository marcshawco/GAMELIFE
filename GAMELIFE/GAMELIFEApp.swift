//
//  GAMELIFEApp.swift
//  GAMELIFE
//
//  [SYSTEM]: Application core initialized.
//  Welcome to the Game of Life.
//
//  Created by Marcus Shaw II on 2/5/26.
//

import SwiftUI

@main
struct GAMELIFEApp: App {

    // MARK: - State Objects

    @StateObject private var gameEngine = GameEngine.shared
    @StateObject private var deepLinkManager = DeepLinkManager.shared
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @AppStorage("useSystemAppearance") private var useSystemAppearance = true
    @AppStorage("preferDarkMode") private var preferDarkMode = true
    @AppStorage("useCustomAppFont") private var useCustomAppFont = false
    @AppStorage("preferredLanguageCode") private var preferredLanguageCode = AppLanguage.system.rawValue

    // MARK: - Environment

    init() {
        // [SYSTEM]: Configure app defaults
        SettingsManager.shared.setDefaults()
        SystemTypography.ensureCustomFontRegistered()
        _ = CloudKitSyncManager.shared
        AnalyticsManager.shared.trackAppLaunch()

        // [SYSTEM]: Configure appearance
        configureAppearance()
    }

    // MARK: - Body

    var body: some Scene {
        WindowGroup {
            RootView(hasCompletedOnboarding: $hasCompletedOnboarding)
                .environmentObject(gameEngine)
                .environmentObject(deepLinkManager)
                .preferredColorScheme(resolvedColorScheme)
                .environment(\.locale, resolvedLocale)
                .id("\(useCustomAppFont)-\(preferredLanguageCode)")
                .onOpenURL { url in
                    deepLinkManager.handle(url)
                }
                .onAppear {
                    configureAppearance()
                }
                .onChange(of: useCustomAppFont) { _, _ in
                    configureAppearance()
                }
            // [SYSTEM]: NO permission bombing - permissions are requested
            // via "Neural Link" setup quests in onboarding or settings
        }
    }

    private var resolvedColorScheme: ColorScheme? {
        guard !useSystemAppearance else { return nil }
        return preferDarkMode ? .dark : .light
    }

    private var resolvedLocale: Locale {
        AppLanguage(rawValue: preferredLanguageCode)?.locale ?? .autoupdatingCurrent
    }

    // MARK: - Configuration

    private func configureAppearance() {
        // Configure navigation bar appearance — Glasswork velvet/ivory
        // adaptive base. UIColor(SwiftUIColor) preserves the trait closure
        // when the source Color is built from UIColor { traits in ... },
        // so GW.bg drives both light and dark renders.
        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = UIColor(GW.bg)
        navAppearance.titleTextAttributes = [
            .foregroundColor: UIColor(GW.ink),
            .font: SystemTypography.uiFont(17, weight: .bold, design: .monospaced)
        ]
        navAppearance.largeTitleTextAttributes = [
            .foregroundColor: UIColor(GW.cyan),
            .font: SystemTypography.uiFont(34, weight: .bold, design: .monospaced)
        ]

        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().compactAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance

        // Configure tab bar appearance — use the raised Glasswork surface
        // so the tab dock reads as part of the same material as the cards.
        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithOpaqueBackground()
        tabAppearance.backgroundColor = UIColor(GW.bg2)

        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance

        // Make every UITableView (which backs SwiftUI Form/List) transparent
        // so the Glasswork aurora reads through. Cells inherit clear too —
        // each section appears as floating glass on the velvet/ivory base
        // rather than a stark white card.
        UITableView.appearance().backgroundColor = .clear
        UITableViewCell.appearance().backgroundColor = .clear
        UICollectionView.appearance().backgroundColor = .clear
    }
}

// MARK: - Root View

/// The root view that handles onboarding vs main app flow
struct RootView: View {
    @Binding var hasCompletedOnboarding: Bool
    @EnvironmentObject var gameEngine: GameEngine

    @State private var showSplash = true

    var body: some View {
        ZStack {
            if showSplash {
                SplashView()
                    .transition(.opacity)
            } else if !hasCompletedOnboarding {
                FirstLaunchSetupView {
                    hasCompletedOnboarding = true
                }
                    .transition(.opacity)
            } else {
                MainTabView()
                    .environmentObject(gameEngine)
                    .transition(.opacity)
            }
        }
        .onAppear {
            AnalyticsManager.shared.trackScreenView("splash")
            // Just long enough for the brand animation to land
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                withAnimation(.easeOut(duration: 0.35)) {
                    showSplash = false
                }
            }
        }
        .onChange(of: showSplash) { _, isShowingSplash in
            guard !isShowingSplash else { return }
            AnalyticsManager.shared.trackScreenView(hasCompletedOnboarding ? "main_tabs" : "onboarding")
        }
    }
}

// MARK: - Splash View

/// The initial splash screen with system initialization effect
struct SplashView: View {
    @State private var showBrand = false
    @State private var showStatus = false
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            GW.bg
                .ignoresSafeArea()
            GWAurora()
                .ignoresSafeArea()
                .opacity(showBrand ? 1 : 0.35)

            VStack(spacing: 18) {
                prismMark
                    .scaleEffect(showBrand ? 1 : 0.86)
                    .opacity(showBrand ? 1 : 0)

                Image("PraxisWordmarkGradient")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 190, height: 54)
                    .shadow(color: GW.cyan.opacity(0.28), radius: 18, x: 0, y: 8)
                    .opacity(showBrand ? 1 : 0)

                if showStatus {
                    Text("[ SYSTEM · INITIALIZING ]")
                        .font(GW.mono(12, weight: .medium))
                        .tracking(2.6)
                        .foregroundStyle(GW.mute)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .padding(.horizontal, 32)
            .offset(y: -8)
        }
        .onAppear {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.78)) {
                showBrand = true
            }
            withAnimation(.easeOut(duration: 0.45).delay(0.35)) {
                showStatus = true
            }
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.45).repeatForever(autoreverses: true).delay(0.25)) {
                pulse = true
            }
        }
    }

    private var prismMark: some View {
        ZStack {
            Circle()
                .fill(.ultraThinMaterial)
                .frame(width: 132, height: 132)
                .overlay(
                    Circle()
                        .stroke(GW.hairlineHi, lineWidth: 1)
                )
                .shadow(color: GW.pink.opacity(pulse ? 0.32 : 0.18), radius: pulse ? 34 : 22, x: 0, y: 18)
                .shadow(color: GW.cyan.opacity(pulse ? 0.30 : 0.16), radius: pulse ? 30 : 18, x: 0, y: -8)

            Circle()
                .strokeBorder(GW.grad, lineWidth: 2)
                .frame(width: 104, height: 104)
                .opacity(pulse ? 1 : 0.72)

            PrismGlyph()
                .frame(width: 58, height: 58)
                .shadow(color: GW.cyan.opacity(0.4), radius: pulse ? 18 : 10)
        }
        .accessibilityHidden(true)
    }
}

private struct PrismGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let top = CGPoint(x: size.width * 0.5, y: 0)
            let right = CGPoint(x: size.width, y: size.height * 0.5)
            let bottom = CGPoint(x: size.width * 0.5, y: size.height)
            let left = CGPoint(x: 0, y: size.height * 0.5)
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)

            func triangle(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> Path {
                var path = Path()
                path.move(to: a)
                path.addLine(to: b)
                path.addLine(to: c)
                path.closeSubpath()
                return path
            }

            ctx.fill(
                triangle(top, center, left),
                with: .linearGradient(
                    Gradient(colors: [GW.cyan.opacity(0.95), GW.pink.opacity(0.48)]),
                    startPoint: left,
                    endPoint: top
                )
            )
            ctx.fill(
                triangle(top, right, center),
                with: .linearGradient(
                    Gradient(colors: [GW.ink.opacity(0.82), GW.cyan.opacity(0.92)]),
                    startPoint: top,
                    endPoint: right
                )
            )
            ctx.fill(
                triangle(center, right, bottom),
                with: .linearGradient(
                    Gradient(colors: [GW.cyan.opacity(0.70), GW.pink.opacity(0.95)]),
                    startPoint: center,
                    endPoint: right
                )
            )
            ctx.fill(
                triangle(left, center, bottom),
                with: .linearGradient(
                    Gradient(colors: [GW.pink.opacity(0.56), GW.cyan.opacity(0.78)]),
                    startPoint: center,
                    endPoint: bottom
                )
            )

            var outline = Path()
            outline.move(to: top)
            outline.addLine(to: right)
            outline.addLine(to: bottom)
            outline.addLine(to: left)
            outline.closeSubpath()
            ctx.stroke(outline, with: .color(GW.ink.opacity(0.26)), lineWidth: 1)
            ctx.stroke(Path { path in
                path.move(to: top)
                path.addLine(to: center)
                path.addLine(to: bottom)
                path.move(to: left)
                path.addLine(to: center)
                path.addLine(to: right)
            }, with: .color(GW.ink.opacity(0.16)), lineWidth: 0.75)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - Preview

#Preview {
    RootView(hasCompletedOnboarding: .constant(true))
        .environmentObject(GameEngine.shared)
}
