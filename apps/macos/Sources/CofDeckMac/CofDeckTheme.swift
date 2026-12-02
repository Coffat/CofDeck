import AppKit
import CofDeckCore
import SwiftUI

// MARK: - Color Hex Helper

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

// MARK: - Warm Cream (Light) & Warm Espresso (Dark) Palette

struct CofDeckPalette: Sendable {
    let canvas: Color
    let surface: Color
    let well: Color
    let ink: Color
    let muted: Color
    let line: Color
    let caramel: Color
    let sage: Color
    let amber: Color
    let terracotta: Color
    let urlTileTint: Color
    let fileTileTint: Color
    let appTileTint: Color

    static let light = CofDeckPalette(
        canvas: Color(hex: 0xF5F1EA),
        surface: Color(hex: 0xFBF9F5),
        well: Color(hex: 0xF1EAE0),
        ink: Color(hex: 0x292923),
        muted: Color(hex: 0x77766F),
        line: Color(hex: 0xE5DED3),
        caramel: Color(hex: 0x9A7453),
        sage: Color(hex: 0x4F7A5B),
        amber: Color(hex: 0xB37B2D),
        terracotta: Color(hex: 0xB35B45),
        urlTileTint: Color(hex: 0xE3ECE4),
        fileTileTint: Color(hex: 0xF2E6D4),
        appTileTint: Color(hex: 0xEDE4D7)
    )

    static let dark = CofDeckPalette(
        canvas: Color(hex: 0x1B1815),
        surface: Color(hex: 0x25211D),
        well: Color(hex: 0x2F2923),
        ink: Color(hex: 0xF4EFE7),
        muted: Color(hex: 0xA99F92),
        line: Color(hex: 0x3B342C),
        caramel: Color(hex: 0xC49A74),
        sage: Color(hex: 0x6FA37E),
        amber: Color(hex: 0xD49B4B),
        terracotta: Color(hex: 0xD47A63),
        urlTileTint: Color(hex: 0x243129),
        fileTileTint: Color(hex: 0x332A20),
        appTileTint: Color(hex: 0x2E2822)
    )

    static func resolve(_ colorScheme: ColorScheme) -> CofDeckPalette {
        colorScheme == .dark ? .dark : .light
    }

    func quotaColor(remainingPercent: Double) -> Color {
        if remainingPercent >= 40 {
            return sage
        } else if remainingPercent >= 15 {
            return amber
        } else {
            return terracotta
        }
    }
}

// MARK: - Reusable Components

struct CofDeckCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    let padding: CGFloat
    @ViewBuilder let content: () -> Content

    init(padding: CGFloat = 16, @ViewBuilder content: @escaping () -> Content) {
        self.padding = padding
        self.content = content
    }

    var body: some View {
        let palette = CofDeckPalette.resolve(colorScheme)
        content()
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(palette.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(palette.line, lineWidth: 1)
            )
    }
}

struct CofDeckPill: View {
    let text: String
    let tint: Color
    var dot: Bool = false

    var body: some View {
        HStack(spacing: 5) {
            if dot {
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
            }
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            Capsule(style: .continuous)
                .fill(tint.opacity(0.14))
        )
    }
}

struct CofDeckProgressBar: View {
    @Environment(\.colorScheme) private var colorScheme
    let progress: Double
    let tint: Color
    var height: CGFloat = 6

    var body: some View {
        let palette = CofDeckPalette.resolve(colorScheme)
        let clamped = min(max(progress, 0), 1)
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(palette.well)
                Capsule(style: .continuous)
                    .fill(tint)
                    .frame(width: max(clamped > 0 ? height : 0, proxy.size.width * clamped))
            }
        }
        .frame(height: height)
    }
}

struct CofDeckPrimaryButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let palette = CofDeckPalette.resolve(colorScheme)
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .semibold))
            .foregroundStyle(Color(hex: 0xFBF9F5))
            .padding(.horizontal, compact ? 11 : 14)
            .padding(.vertical, compact ? 6 : 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(palette.caramel.opacity(configuration.isPressed ? 0.82 : (isEnabled ? 1.0 : 0.45)))
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct CofDeckSecondaryButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    var compact: Bool = false
    var destructive: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let palette = CofDeckPalette.resolve(colorScheme)
        let fg = destructive ? palette.terracotta : palette.ink
        let border = destructive ? palette.terracotta.opacity(0.35) : palette.line
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .medium))
            .foregroundStyle(fg.opacity(isEnabled ? 1.0 : 0.45))
            .padding(.horizontal, compact ? 10 : 13)
            .padding(.vertical, compact ? 6 : 7)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(palette.well.opacity(configuration.isPressed ? 0.72 : 1.0))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(border, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Kofi Avatar View (Statically Cached)

@MainActor
private enum KofiAvatarCache {
    static let image: NSImage? = loadAvatar()

    private static func loadAvatar() -> NSImage? {
        if let bundleURL = Bundle.main.url(forResource: "KofiAvatar", withExtension: "png"),
           let img = NSImage(contentsOf: bundleURL) {
            return img
        }

        // Graceful fallback for `swift run` dev mode
        let fm = FileManager.default
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        let candidates = [
            cwd.appendingPathComponent("Resources/KofiAvatar.png"),
            cwd.appendingPathComponent("apps/macos/Resources/KofiAvatar.png"),
            Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Resources/KofiAvatar.png"),
        ]
        for url in candidates where fm.fileExists(atPath: url.path) {
            if let img = NSImage(contentsOf: url) {
                return img
            }
        }
        return nil
    }
}

struct KofiAvatarView: View {
    @Environment(\.colorScheme) private var colorScheme
    let size: CGFloat

    var body: some View {
        let palette = CofDeckPalette.resolve(colorScheme)
        if let avatar = KofiAvatarCache.image {
            Image(nsImage: avatar)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .stroke(palette.line, lineWidth: 1)
                )
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(palette.well)
                    .overlay(
                        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                            .stroke(palette.line, lineWidth: 1)
                    )
                VStack(spacing: size * 0.06) {
                    HStack(spacing: size * 0.18) {
                        Circle().fill(palette.ink).frame(width: size * 0.11, height: size * 0.11)
                        Circle().fill(palette.ink).frame(width: size * 0.11, height: size * 0.11)
                    }
                    Capsule()
                        .fill(palette.caramel)
                        .frame(width: size * 0.22, height: size * 0.07)
                }
            }
            .frame(width: size, height: size)
        }
    }
}

// MARK: - Shared Formatting Helpers

enum CofDeckFormatters {
    static func bytesToGB(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        return String(format: "%.1f", gb)
    }

    static func compactRate(_ bytesPerSec: Double?) -> String {
        guard let value = bytesPerSec, value.isFinite, value >= 0 else { return "—" }
        if value >= 1_048_576 {
            return String(format: "%.1fM", value / 1_048_576.0)
        } else if value >= 1_024 {
            return String(format: "%.0fK", value / 1_024.0)
        } else {
            return String(format: "%.0fB", value)
        }
    }

    static func rateWithUnit(_ bytesPerSec: Double?) -> String {
        guard let value = bytesPerSec, value.isFinite, value >= 0 else { return "—" }
        if value >= 1_048_576 {
            return String(format: "%.1f MB/s", value / 1_048_576.0)
        } else if value >= 1_024 {
            return String(format: "%.0f KB/s", value / 1_024.0)
        } else {
            return String(format: "%.0f B/s", value)
        }
    }

    static func providerDisplayName(_ providerID: String) -> String {
        switch providerID.lowercased() {
        case "openai": return "Codex"
        case "claude": return "Claude"
        case "gemini": return "Gemini"
        case "antigravity": return "Antigravity"
        default: return providerID.capitalized
        }
    }

    static func remainingPercent(for window: QuotaWindow) -> Double? {
        guard let used = window.usedPercent else { return nil }
        return min(100, max(0, 100 - used))
    }

    static func statusLabel(for obs: ProviderObservation) -> String {
        switch obs.status {
        case .available:
            return "Live"
        case .authenticationRequired:
            return "Sign in"
        case .unavailable:
            if obs.safeErrorCode == "NOT_YET_OBSERVED" {
                return "Checking…"
            }
            return "Unavailable"
        case .unsupported:
            return "Disabled"
        case .rateLimited:
            return "Rate limited"
        case .deferred:
            return "Deferred"
        case .error:
            return "Error"
        }
    }

    static func countdownString(until date: Date?, now: Date = Date()) -> String? {
        guard let date else { return nil }
        let seconds = Int(date.timeIntervalSince(now))
        if seconds <= 0 { return "Resetting" }
        let days = seconds / 86_400
        let hours = (seconds % 86_400) / 3_600
        let mins = (seconds % 3_600) / 60
        if days > 0 {
            return "\(days)d \(hours)h"
        } else if hours > 0 {
            return "\(hours)h \(mins)m"
        } else {
            return "\(max(1, mins))m"
        }
    }

    static func relativeTime(_ date: Date, now: Date = Date()) -> String {
        let delta = max(0, Int(now.timeIntervalSince(date)))
        if delta < 10 { return "Just now" }
        if delta < 60 { return "\(delta)s ago" }
        if delta < 3_600 { return "\(delta / 60)m ago" }
        if delta < 86_400 { return "\(delta / 3_600)h ago" }
        return "\(delta / 86_400)d ago"
    }

    static func thermalLabel(_ state: SystemThermalState) -> String {
        switch state {
        case .nominal: return "Nominal"
        case .fair: return "Warm"
        case .serious: return "Hot"
        case .critical: return "Critical"
        }
    }

    static func formattedPIN(_ pin: String) -> String {
        guard pin.count == 6 else { return pin }
        let mid = pin.index(pin.startIndex, offsetBy: 3)
        return "\(pin[..<mid]) \(pin[mid...])"
    }
}
