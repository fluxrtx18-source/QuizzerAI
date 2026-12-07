import SwiftUI

/// Nori — QuizzerAI's Spatial Glass Bot mascot (iOS 26 / iPadOS 26).
///
/// Ceramic-glass pebble chassis, deep obsidian visor, glowing theme-adaptive eyes,
/// and floating camera viewfinder brackets above the head. Respects Reduce Motion.
struct MascotView: View {
    var size: CGFloat = 120
    /// When true, renders a compact avatar without floating animation.
    var isAvatar: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isFloating = false
    @State private var isBlinking = false

    private var glowColors: [Color] {
        switch AppTheme.current {
        case .solarAmber:
            return [Color(hex: "#FBBF24"), Color(hex: "#F59E0B")]
        case .pureGlass, .deepOcean, .signalLime:
            return [Color(hex: "#2DD4BF"), Color(hex: "#A3E635")]
        }
    }

    private var haloAccent: Color {
        switch AppTheme.current {
        case .solarAmber: Color(hex: "#F59E0B")
        case .signalLime: Color(hex: "#A3E635")
        case .pureGlass, .deepOcean: Color(hex: "#14B8A6")
        }
    }

    var body: some View {
        let s = size
        ZStack {
            // Soft ambient floor shadow
            if !isAvatar {
                Ellipse()
                    .fill(haloAccent.opacity(0.24))
                    .frame(width: s * 0.56, height: s * 0.09)
                    .blur(radius: s * 0.03)
                    .offset(y: s * 0.43)
            }

            VStack(spacing: s * 0.035) {
                // Floating camera viewfinder halo above head
                ViewfinderHalo(width: s * 0.50, height: s * 0.11, accent: haloAccent)

                // Ceramic-glass pebble body + acoustic pods + obsidian visor
                ZStack {
                    // Side acoustic pods
                    HStack(spacing: s * 0.66) {
                        Capsule()
                            .fill(Color(hex: "#94A3B8"))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.6), lineWidth: 1))
                            .frame(width: s * 0.065, height: s * 0.19)
                        Capsule()
                            .fill(Color(hex: "#94A3B8"))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.6), lineWidth: 1))
                            .frame(width: s * 0.065, height: s * 0.19)
                    }

                    // Main pebble chassis
                    RoundedRectangle(cornerRadius: s * 0.24, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: "#F8FAFC"), Color(hex: "#CBD5E1"), Color(hex: "#64748B")],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: s * 0.24, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.85), lineWidth: max(1.2, s * 0.013))
                        )
                        .frame(width: s * 0.68, height: s * 0.60)
                        .shadow(color: .black.opacity(0.16), radius: s * 0.06, y: s * 0.03)

                    // Deep obsidian glass visor
                    RoundedRectangle(cornerRadius: s * 0.15, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: "#0F172A"), Color(hex: "#04080F")],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: s * 0.15, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.32), lineWidth: max(1, s * 0.008))
                        )
                        .frame(width: s * 0.53, height: s * 0.35)
                        .offset(y: -s * 0.025)

                    // Eyes + happy smile inside visor
                    VStack(spacing: s * 0.04) {
                        HStack(spacing: s * 0.12) {
                            NoriEye(width: s * 0.11, height: s * 0.135, colors: glowColors, isBlinking: isBlinking)
                            NoriEye(width: s * 0.11, height: s * 0.135, colors: glowColors, isBlinking: isBlinking)
                        }

                        NoriSmile()
                            .stroke(glowColors.first ?? Color(hex: "#2DD4BF"), style: StrokeStyle(lineWidth: max(1.5, s * 0.016), lineCap: .round))
                            .frame(width: s * 0.11, height: s * 0.03)
                    }
                    .offset(y: -s * 0.02)

                    // Subtle chin glass reflection
                    Capsule()
                        .fill(Color.white.opacity(0.68))
                        .frame(width: s * 0.28, height: max(2, s * 0.018))
                        .offset(y: s * 0.22)
                }
            }
            .offset(y: (!isAvatar && isFloating) ? -s * 0.035 : 0)
        }
        .frame(width: s, height: s)
        .accessibilityHidden(true)
        .task(id: reduceMotion) {
            guard !isAvatar, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) {
                isFloating = true
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3.6))
                guard !Task.isCancelled else { break }
                withAnimation(.easeInOut(duration: 0.10)) { isBlinking = true }
                try? await Task.sleep(for: .milliseconds(130))
                withAnimation(.easeInOut(duration: 0.12)) { isBlinking = false }
            }
        }
    }
}

// MARK: - Sub-shapes

private struct NoriEye: View {
    let width: CGFloat
    let height: CGFloat
    let colors: [Color]
    let isBlinking: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            Capsule()
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: width, height: isBlinking ? max(2.5, height * 0.16) : height)
                .shadow(color: (colors.first ?? .teal).opacity(0.55), radius: width * 0.35)

            if !isBlinking {
                Circle()
                    .fill(Color.white.opacity(0.92))
                    .frame(width: width * 0.34, height: width * 0.34)
                    .offset(x: width * 0.18, y: height * 0.16)
            }
        }
        .frame(width: width, height: height)
    }
}

private struct NoriSmile: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.midX, y: rect.maxY)
        )
        return p
    }
}

private struct ViewfinderHalo: View {
    let width: CGFloat
    let height: CGFloat
    let accent: Color

    var body: some View {
        HStack {
            CornerBracket(isRight: false)
                .stroke(accent, style: StrokeStyle(lineWidth: max(2, width * 0.036), lineCap: .round, lineJoin: .round))
                .frame(width: height * 0.85, height: height * 0.85)
            Spacer()
            Circle()
                .fill(Color(hex: "#A3E635"))
                .frame(width: max(5, height * 0.45), height: max(5, height * 0.45))
                .shadow(color: Color(hex: "#A3E635").opacity(0.6), radius: 4)
            Spacer()
            CornerBracket(isRight: true)
                .stroke(accent, style: StrokeStyle(lineWidth: max(2, width * 0.036), lineCap: .round, lineJoin: .round))
                .frame(width: height * 0.85, height: height * 0.85)
        }
        .frame(width: width, height: height)
    }
}

private struct CornerBracket: Shape {
    let isRight: Bool
    func path(in rect: CGRect) -> Path {
        var p = Path()
        if isRight {
            p.move(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        } else {
            p.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        }
        return p
    }
}
