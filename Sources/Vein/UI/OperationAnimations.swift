import SwiftUI

extension BranchOperationKind {
    var tintColor: Color {
        switch self {
        case .pull, .fastForward, .batchUpdate:
            return VeinTheme.modText
        case .push:
            return VeinTheme.addText
        case .forcePush:
            return VeinTheme.delText
        case .fetch, .merge, .rebase, .checkout:
            return VeinTheme.accent
        }
    }
}

// MARK: - Crisp Rotating Arc Spinner (TimelineView-driven, immune to menu-close animation drops)

struct VeinSpinnerRing: View {
    var color: Color = VeinTheme.accent
    var size: CGFloat = 12
    var lineWidth: CGFloat = 1.75

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let angle = (t.truncatingRemainder(dividingBy: 0.82) / 0.82) * 360.0

            ZStack {
                Circle()
                    .stroke(color.opacity(0.20), lineWidth: lineWidth)

                Circle()
                    .trim(from: 0.06, to: 0.72)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [color.opacity(0.18), color]),
                            center: .center,
                            startAngle: .degrees(20),
                            endAngle: .degrees(260)
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(angle))
            }
            .frame(width: size, height: size)
        }
    }
}

// MARK: - Directional Animated Micro-Icon (Pull ↓ / Push ↑ / Merge / Fetch)

struct DirectionalOperationIcon: View {
    let kind: BranchOperationKind
    var color: Color? = nil
    var size: CGFloat = 9.5

    private var resolvedColor: Color {
        color ?? kind.tintColor
    }

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let cycle = t.truncatingRemainder(dividingBy: 0.95) / 0.95

            switch kind {
            case .pull, .fastForward, .batchUpdate:
                let yOffset = -3.2 + cycle * 6.4
                let opacity = sin(cycle * .pi)
                Image(systemName: "arrow.down")
                    .font(.system(size: size, weight: .bold))
                    .foregroundColor(resolvedColor)
                    .offset(y: yOffset)
                    .opacity(max(0.15, opacity))
                    .frame(width: size + 2, height: size + 3)
                    .clipped()

            case .push, .forcePush:
                let yOffset = 3.2 - cycle * 6.4
                let opacity = sin(cycle * .pi)
                Image(systemName: "arrow.up")
                    .font(.system(size: size, weight: .bold))
                    .foregroundColor(resolvedColor)
                    .offset(y: yOffset)
                    .opacity(max(0.15, opacity))
                    .frame(width: size + 2, height: size + 3)
                    .clipped()

            case .fetch:
                let angle = (t.truncatingRemainder(dividingBy: 0.95) / 0.95) * 360.0
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundColor(resolvedColor)
                    .rotationEffect(.degrees(angle))
                    .frame(width: size + 2, height: size + 3)

            case .merge, .rebase, .checkout:
                let pulse = 0.5 + 0.5 * sin(t * 5.2)
                Image(systemName: kind.symbolName)
                    .font(.system(size: size, weight: .semibold))
                    .foregroundColor(resolvedColor)
                    .scaleEffect(0.88 + 0.16 * pulse)
                    .opacity(0.65 + 0.35 * pulse)
                    .frame(width: size + 3, height: size + 3)
            }
        }
    }
}

// MARK: - Subtle Shimmer Highlight Background for Active Rows

struct OperationShimmerBackground: View {
    let color: Color
    var cornerRadius: CGFloat = 6

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let progress = t.truncatingRemainder(dividingBy: 1.45) / 1.45

            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let bandWidth = max(width * 0.42, 48)
                let x = -bandWidth + progress * (width + bandWidth * 2)

                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(color.opacity(0.10))

                    LinearGradient(
                        colors: [
                            color.opacity(0.0),
                            color.opacity(0.18),
                            color.opacity(0.0)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: bandWidth)
                    .offset(x: x - width * 0.5 + bandWidth * 0.5)

                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(color.opacity(0.32), lineWidth: 1)
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Indeterminate Sleek Progress Bar

struct IndeterminateProgressBar: View {
    let color: Color
    var height: CGFloat = 2

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let raw = t.truncatingRemainder(dividingBy: 1.25) / 1.25
            // Ease-in-out curve for smooth natural motion
            let eased = raw < 0.5
                ? 2 * raw * raw
                : 1 - pow(-2 * raw + 2, 2) / 2

            GeometryReader { geo in
                let total = max(geo.size.width, 1)
                let segmentWidth = max(total * 0.34, 32)
                let travel = total + segmentWidth
                let x = -segmentWidth + eased * travel

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(color.opacity(0.14))

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [color.opacity(0.25), color, color.opacity(0.7)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: segmentWidth, height: height)
                        .offset(x: x)
                }
                .clipShape(Capsule())
            }
            .frame(height: height)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Compact Branch Row Status & Completion Pills

struct BranchActivityPill: View {
    let kind: BranchOperationKind
    let label: String
    var fontScale: CGFloat = 1.0

    var body: some View {
        HStack(spacing: 3.5) {
            DirectionalOperationIcon(kind: kind, size: 8.8 * fontScale)
            Text(label)
                .font(.system(size: 9.4 * fontScale, weight: .semibold))
                .foregroundColor(kind.tintColor)
                .lineLimit(1)
        }
        .padding(.horizontal, 5.5)
        .padding(.vertical, 2)
        .background(kind.tintColor.opacity(0.14))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(kind.tintColor.opacity(0.28), lineWidth: 0.75)
        )
    }
}

struct BranchCompletionPill: View {
    let feedback: BranchCompletionFeedback
    var fontScale: CGFloat = 1.0

    private var color: Color {
        feedback.isSuccess ? VeinTheme.addText : VeinTheme.delText
    }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: feedback.isSuccess ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 9.2 * fontScale, weight: .semibold))
                .foregroundColor(color)
            Text(feedback.label)
                .font(.system(size: 9.3 * fontScale, weight: .semibold))
                .foregroundColor(color)
                .lineLimit(1)
        }
        .padding(.horizontal, 5.5)
        .padding(.vertical, 2)
        .background(color.opacity(0.14))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(color.opacity(0.28), lineWidth: 0.75)
        )
    }
}

// MARK: - Bottom Floating Activity Pill

struct FloatingActivityPill: View {
    let operation: ActiveGitOperation

    private var tint: Color {
        operation.kind.tintColor
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                VeinSpinnerRing(color: tint, size: 13.5, lineWidth: 1.9)

                Text(operation.title)
                    .font(.system(size: 11.8, weight: .medium))
                    .foregroundColor(VeinTheme.textPrimary)
                    .lineLimit(1)
                    .contentTransition(.numericText())

                DirectionalOperationIcon(kind: operation.kind, color: tint, size: 9.5)
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 6.5)

            IndeterminateProgressBar(color: tint, height: 2)
                .padding(.horizontal, 12)
                .padding(.bottom, 2)
        }
        .background(VeinTheme.elevated)
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(tint.opacity(0.32), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.28), radius: 14, y: 6)
    }
}

// MARK: - Animated Merge Flow Connector (for MergeIntoBranchSheet)

struct AnimatedMergeFlowConnector: View {
    let isActive: Bool
    let statusText: String?

    var body: some View {
        if isActive {
            VStack(spacing: 6) {
                TimelineView(.animation) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    HStack(spacing: 8) {
                        VeinSpinnerRing(color: VeinTheme.accent, size: 13, lineWidth: 1.8)

                        HStack(spacing: 2) {
                            ForEach(0..<3, id: \.self) { idx in
                                let phase = (t * 2.8 - Double(idx) * 0.25).truncatingRemainder(dividingBy: 1.0)
                                let normalized = phase < 0 ? phase + 1.0 : phase
                                let opacity = 0.25 + 0.75 * sin(normalized * .pi)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundColor(VeinTheme.accent.opacity(opacity))
                            }
                        }

                        Text(statusText ?? "正在更新并合并…")
                            .font(.system(size: 11.2, weight: .medium))
                            .foregroundColor(VeinTheme.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Spacer(minLength: 0)
                    }
                }

                IndeterminateProgressBar(color: VeinTheme.accent, height: 2.5)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(VeinTheme.accent.opacity(0.09))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(VeinTheme.accent.opacity(0.28), lineWidth: 1)
            )
            .transition(.opacity.combined(with: .scale(scale: 0.98)))
        } else {
            HStack {
                Spacer()
                Image(systemName: "arrow.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(VeinTheme.accent)
                Spacer()
            }
            .transition(.opacity)
        }
    }
}
