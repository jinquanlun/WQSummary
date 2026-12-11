import SwiftUI
import UIKit

// MARK: - Appearance Preference

enum AppAppearance: String, CaseIterable, Identifiable {
    case system = "跟随系统"
    case light = "浅色 · 白绿"
    case dark = "深色 · 黑绿"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// MARK: - WeChat & Fomo Minimalist Design System (White+Green / Black+Green)

enum WQTheme {
    private static func dynamic(light: UIColor, dark: UIColor) -> Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }

    /// Primary WeChat / Fomo Emerald Green: #07C160 (light) / #1AD978 (dark)
    static let accent = dynamic(
        light: UIColor(red: 0.027, green: 0.757, blue: 0.376, alpha: 1),
        dark: UIColor(red: 0.102, green: 0.851, blue: 0.471, alpha: 1)
    )

    /// Primary CTA button fill: rich emerald in light, vibrant Fomo green in dark
    static let accentBlue = dynamic(
        light: UIColor(red: 0.027, green: 0.757, blue: 0.376, alpha: 1),
        dark: UIColor(red: 0.082, green: 0.808, blue: 0.431, alpha: 1)
    )

    /// Secondary emerald/mint highlight
    static let emerald = dynamic(
        light: UIColor(red: 0.024, green: 0.690, blue: 0.341, alpha: 1),
        dark: UIColor(red: 0.165, green: 0.878, blue: 0.514, alpha: 1)
    )

    /// Jade / Sage Teal for OCR, cache & metadata
    static let teal = dynamic(
        light: UIColor(red: 0.055, green: 0.620, blue: 0.525, alpha: 1),
        dark: UIColor(red: 0.173, green: 0.800, blue: 0.678, alpha: 1)
    )

    /// Refined Forest-Mint for Inspirations / Q&A (harmonized with green theme)
    static let violet = dynamic(
        light: UIColor(red: 0.078, green: 0.545, blue: 0.416, alpha: 1),
        dark: UIColor(red: 0.251, green: 0.824, blue: 0.627, alpha: 1)
    )

    /// Warm Amber for stars, warnings & night-owl crown
    static let amber = dynamic(
        light: UIColor(red: 0.878, green: 0.569, blue: 0.055, alpha: 1),
        dark: UIColor(red: 0.980, green: 0.706, blue: 0.200, alpha: 1)
    )

    /// Clean Coral-Red for high priority, outgoing bills & errors
    static let coral = dynamic(
        light: UIColor(red: 0.898, green: 0.243, blue: 0.243, alpha: 1),
        dark: UIColor(red: 0.973, green: 0.365, blue: 0.365, alpha: 1)
    )

    /// Soft Rose for unrecognized / secondary alerts
    static let pink = dynamic(
        light: UIColor(red: 0.820, green: 0.310, blue: 0.430, alpha: 1),
        dark: UIColor(red: 0.941, green: 0.439, blue: 0.553, alpha: 1)
    )

    /// Page canvas: crisp WeChat light gray-white (#F4F5F6) / Fomo deep obsidian black (#070908)
    static var pageBackground: Color {
        dynamic(
            light: UIColor(red: 0.957, green: 0.965, blue: 0.961, alpha: 1),
            dark: UIColor(red: 0.031, green: 0.039, blue: 0.035, alpha: 1)
        )
    }

    /// Elevated card surface: pure white (#FFFFFF) / sleek carbon black (#111513)
    static var cardBackground: Color {
        dynamic(
            light: UIColor.white,
            dark: UIColor(red: 0.075, green: 0.092, blue: 0.084, alpha: 1)
        )
    }

    /// Subtle inner surface for pills, search fields, quote callouts
    static var surfaceMuted: Color {
        dynamic(
            light: UIColor(red: 0.925, green: 0.941, blue: 0.933, alpha: 1),
            dark: UIColor(red: 0.125, green: 0.149, blue: 0.137, alpha: 1)
        )
    }

    /// Foreground color for primary green CTA button labels
    static var onAccent: Color {
        dynamic(
            light: UIColor.white,
            dark: UIColor(red: 0.02, green: 0.10, blue: 0.05, alpha: 1)
        )
    }

    static func categoryColor(_ cat: ChatCategory) -> Color {
        switch cat {
        case .work: return accent
        case .group: return emerald
        case .direct: return teal
        case .openIM: return Color(red: 0.12, green: 0.65, blue: 0.72)
        case .official: return amber
        case .unrecognized: return pink
        }
    }
}

// MARK: - Clean Fomo / WeChat Backdrop

struct RexBackdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            WQTheme.pageBackground

            if scheme == .dark {
                RadialGradient(
                    colors: [Color(red: 0.03, green: 0.76, blue: 0.38).opacity(0.11), .clear],
                    center: .topLeading,
                    startRadius: 10,
                    endRadius: 380
                )
                RadialGradient(
                    colors: [Color(red: 0.05, green: 0.55, blue: 0.35).opacity(0.07), .clear],
                    center: .topTrailing,
                    startRadius: 20,
                    endRadius: 340
                )
            } else {
                RadialGradient(
                    colors: [Color(red: 0.03, green: 0.76, blue: 0.38).opacity(0.055), .clear],
                    center: .topLeading,
                    startRadius: 10,
                    endRadius: 420
                )
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Crisp Fomo / WeChat Bento Card

struct RexCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var padding: CGFloat = 15
    var cornerRadius: CGFloat = 20

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .padding(padding)
            .background(shape.fill(WQTheme.cardBackground))
            .overlay(
                shape.strokeBorder(
                    scheme == .dark
                        ? Color.white.opacity(0.085)
                        : Color.black.opacity(0.055),
                    lineWidth: 0.8
                )
            )
            .shadow(
                color: Color.black.opacity(scheme == .dark ? 0.28 : 0.035),
                radius: scheme == .dark ? 10 : 8,
                x: 0,
                y: scheme == .dark ? 4 : 2
            )
    }
}

extension View {
    func rexCard(padding: CGFloat = 15, cornerRadius: CGFloat = 20) -> some View {
        modifier(RexCardModifier(padding: padding, cornerRadius: cornerRadius))
    }
}

// MARK: - Ticket Perforation Divider

struct RexTicketDivider: View {
    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(WQTheme.pageBackground)
                .frame(width: 14, height: 14)
                .offset(x: -22)

            GeometryReader { geo in
                Path { path in
                    path.move(to: CGPoint(x: 0, y: geo.size.height / 2))
                    path.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height / 2))
                }
                .stroke(style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                .foregroundStyle(Color.primary.opacity(0.14))
            }
            .frame(height: 14)

            Circle()
                .fill(WQTheme.pageBackground)
                .frame(width: 14, height: 14)
                .offset(x: 22)
        }
        .frame(height: 14)
    }
}

// MARK: - Weekly Activity Bar Chart (Emerald Fomo Bars)

struct RexWeeklyBarChart: View {
    let values: [Double] // 7 values
    private let labels = ["一", "二", "三", "四", "五", "六", "日"]

    var body: some View {
        let maxVal = max(values.max() ?? 1, 1)
        HStack(alignment: .bottom, spacing: 7) {
            ForEach(0..<min(values.count, 7), id: \.self) { idx in
                let ratio = max(0.14, min(1.0, values[idx] / maxVal))
                VStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: ratio > 0.55
                                    ? [WQTheme.accent, WQTheme.teal]
                                    : [WQTheme.accent.opacity(0.55), WQTheme.accent.opacity(0.25)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 14, height: CGFloat(ratio) * 56)
                    Text(labels[idx])
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Segmented Storage Bar

struct RexSegmentedBar: View {
    struct Segment: Identifiable {
        let id = UUID()
        let label: String
        let count: Int
        let weight: Double
        let color: Color
    }

    let segments: [Segment]

    var body: some View {
        let total = max(segments.reduce(0) { $0 + $1.weight }, 0.001)
        VStack(alignment: .leading, spacing: 11) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(segments.filter { $0.weight > 0 }) { seg in
                        Rectangle()
                            .fill(seg.color)
                            .frame(width: max(6, geo.size.width * CGFloat(seg.weight / total)))
                    }
                    Spacer(minLength: 0)
                }
                .background(WQTheme.surfaceMuted)
                .clipShape(Capsule())
            }
            .frame(height: 14)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), alignment: .leading)], spacing: 6) {
                ForEach(segments) { seg in
                    HStack(spacing: 5) {
                        Circle().fill(seg.color).frame(width: 7, height: 7)
                        Text("\(seg.label) \(seg.count)")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
    }
}

// MARK: - Topic Heat Bar (For Group Daily Report)

struct HeatProgressBar: View {
    let title: String
    let percent: Int
    let countText: String?
    var color: Color = WQTheme.accent

    var body: some View {
        let clamped = max(4, min(100, percent))
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer()
                if let countText, !countText.isEmpty {
                    Text(countText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text("\(percent)%")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(color)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(WQTheme.surfaceMuted)
                    Capsule()
                        .fill(LinearGradient(colors: [color, color.opacity(0.7)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(12, geo.size.width * CGFloat(clamped) / 100.0))
                }
            }
            .frame(height: 7)
        }
    }
}

// MARK: - Wrapping Flow Layout (For Word Cloud & Tag Pills)

struct WrapFlowLayout: Layout {
    var spacing: CGFloat = 7
    var lineSpacing: CGFloat = 7

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxWidth, x), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Badges, Status Dots & Refined Avatars

struct RexBadge: View {
    let text: String
    var icon: String? = nil
    var color: Color = WQTheme.accent

    var body: some View {
        HStack(spacing: 3.5) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .bold))
            }
            Text(text)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(color.opacity(0.14))
        .foregroundStyle(color)
        .clipShape(Capsule())
    }
}

struct RexStatusDot: View {
    let text: String
    let active: Bool

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(active ? WQTheme.accent : WQTheme.amber)
                .frame(width: 7.5, height: 7.5)
                .shadow(color: (active ? WQTheme.accent : WQTheme.amber).opacity(0.55), radius: 3)
            Text(text)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

struct ChatAvatarView: View {
    let name: String
    let category: ChatCategory
    let isGroup: Bool
    var isUnrecognized: Bool = false
    var size: CGFloat = 44

    /// Picks the first meaningful Chinese character or letter, skipping brackets/punctuation/leading numbers.
    private var smartGlyph: String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        for scalar in trimmed.unicodeScalars {
            if CharacterSet.letters.contains(scalar) && !isBracketOrPunctuation(scalar) {
                return String(scalar).uppercased()
            }
        }
        for scalar in trimmed.unicodeScalars where CharacterSet.decimalDigits.contains(scalar) {
            return String(scalar)
        }
        return trimmed.first.map { String($0) }
    }

    private func isBracketOrPunctuation(_ s: UnicodeScalar) -> Bool {
        let skip: Set<UnicodeScalar> = ["【", "】", "[", "]", "「", "」", "『", "』", "(", ")", "（", "）", "《", "》", "<", ">", "#", "@", "★", "☆", "·", "-", "_"]
        return skip.contains(s) || CharacterSet.punctuationCharacters.contains(s) || CharacterSet.symbols.contains(s)
    }

    var body: some View {
        let base = WQTheme.categoryColor(category)
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [base.opacity(0.20), base.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size, height: size)
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .strokeBorder(base.opacity(0.30), lineWidth: 1)
                )
                .overlay {
                    if isUnrecognized {
                        Image(systemName: isGroup ? "person.2.questionmark" : "questionmark.bubble.fill")
                            .font(.system(size: size * 0.40, weight: .semibold))
                            .foregroundStyle(base)
                    } else if let g = smartGlyph {
                        Text(g)
                            .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
                            .foregroundStyle(base)
                    }
                }

            if isGroup && !isUnrecognized {
                Circle()
                    .fill(base)
                    .frame(width: 15, height: 15)
                    .overlay(
                        Image(systemName: "person.2.fill")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(.white)
                    )
                    .offset(x: 2, y: 2)
            }
        }
    }
}

struct StatPillCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(color)
                Spacer()
            }
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .rexCard(padding: 13, cornerRadius: 18)
    }
}

// MARK: - Native Block Markdown Renderer

struct MarkdownBlocksView: View {
    let markdown: String

    private struct Item: Identifiable {
        enum Kind { case h(Int), bullet, quote, p }
        let id: Int
        let kind: Kind
        let text: String
    }

    private var items: [Item] {
        var result: [Item] = []
        let lines = markdown.components(separatedBy: .newlines)
        for (idx, rawLine) in lines.enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line == "---" { continue }
            if line.hasPrefix("### ") {
                result.append(Item(id: idx, kind: .h(3), text: String(line.dropFirst(4))))
            } else if line.hasPrefix("## ") {
                result.append(Item(id: idx, kind: .h(2), text: String(line.dropFirst(3))))
            } else if line.hasPrefix("# ") {
                result.append(Item(id: idx, kind: .h(1), text: String(line.dropFirst(2))))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                result.append(Item(id: idx, kind: .bullet, text: String(line.dropFirst(2))))
            } else if line.hasPrefix("> ") || line.hasPrefix(">") {
                let q = line.hasPrefix("> ") ? String(line.dropFirst(2)) : String(line.dropFirst(1))
                result.append(Item(id: idx, kind: .quote, text: q.trimmingCharacters(in: .whitespaces)))
            } else {
                result.append(Item(id: idx, kind: .p, text: line))
            }
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(items) { item in
                switch item.kind {
                case .h(let level):
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(WQTheme.accent)
                            .frame(width: 3.5, height: level <= 2 ? 16 : 13)
                        Text(inlineMarkdown(item.text))
                            .font(level <= 2 ? .headline : .subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                    .padding(.top, level <= 2 ? 6 : 2)

                case .bullet:
                    HStack(alignment: .top, spacing: 8) {
                        Circle()
                            .fill(WQTheme.accent.opacity(0.85))
                            .frame(width: 5.5, height: 5.5)
                            .padding(.top, 7)
                        Text(inlineMarkdown(item.text))
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                case .quote:
                    HStack(alignment: .top, spacing: 10) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(WQTheme.accent.opacity(0.75))
                            .frame(width: 3)
                        Text(inlineMarkdown(item.text))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 7)
                    .padding(.horizontal, 10)
                    .background(WQTheme.surfaceMuted)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))

                case .p:
                    Text(inlineMarkdown(item.text))
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .textSelection(.enabled)
    }

    private func inlineMarkdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }
}
