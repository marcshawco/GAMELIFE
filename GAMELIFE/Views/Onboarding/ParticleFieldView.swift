//
//  ParticleFieldView.swift
//  GAMELIFE
//
//  Animated background particles for first-launch setup.
//

import SwiftUI

// MARK: - Particle Field View

/// Animated background particles for atmosphere
struct ParticleFieldView: View {
    @State private var particles: [Particle] = []
    @State private var animationTimer: Timer?

    struct Particle: Identifiable {
        let id = UUID()
        var x: CGFloat
        var y: CGFloat
        var size: CGFloat
        var opacity: Double
        var speed: Double
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ForEach(particles) { particle in
                    Circle()
                        .fill(SystemTheme.primaryBlue)
                        .frame(width: particle.size, height: particle.size)
                        .position(x: particle.x, y: particle.y)
                        .opacity(particle.opacity)
                }
            }
            .onAppear {
                let size = geometry.size
                guard size.width > 0, size.height > 0 else { return }

                if particles.isEmpty {
                    particles = makeParticles(in: size)
                }

                animationTimer?.invalidate()
                animationTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
                    for i in particles.indices {
                        particles[i].y -= CGFloat(particles[i].speed)
                        if particles[i].y < -10 {
                            particles[i].y = size.height + 10
                            particles[i].x = CGFloat.random(in: 0...size.width)
                        }
                    }
                }
            }
            .onDisappear {
                animationTimer?.invalidate()
                animationTimer = nil
            }
        }
    }

    private func makeParticles(in size: CGSize) -> [Particle] {
        (0..<50).map { _ in
            Particle(
                x: CGFloat.random(in: 0...size.width),
                y: CGFloat.random(in: 0...size.height),
                size: CGFloat.random(in: 2...6),
                opacity: Double.random(in: 0.1...0.5),
                speed: Double.random(in: 0.5...2)
            )
        }
    }
}

// MARK: - Preview

#Preview {
    ParticleFieldView()
}
