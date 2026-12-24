import AppKit
import EbbCore
import SwiftUI

/// How a provider is named in the UI. Its mark is `ProviderLogo`.
enum ProviderDisplay {
    static let menuBarProviderKey = "menuBarProvider"
    static let panelProviderKey = "panelProvider"

    private static let healthOnlyTitles = [
        "xai": "xAI", "gemini": "Gemini API", "gemini-interactions": "Gemini API", "vertex": "Vertex AI",
        "aistudio": "AI Studio", "gemini-cli": "Gemini CLI",
    ]

    static func title(_ provider: String) -> String {
        Providers.named(provider)?.title ?? healthOnlyTitles[provider] ?? provider
    }

    /// A colour close to the provider's logo, and unlike the others', for its band in the accounts list; grey for the rest.
    static func tint(_ provider: String) -> Color {
        switch provider {
        case "claude": Color(.sRGB, red: 0.85, green: 0.47, blue: 0.34)
        case "codex": Color(.sRGB, red: 0.45, green: 0.42, blue: 0.98)
        case "antigravity": Color(.sRGB, red: 0.10, green: 0.66, blue: 0.72)
        default: .gray
        }
    }

    static func shortWindow(_ provider: String?) -> ShortWindow {
        provider.flatMap(Providers.named)?.shortWindow ?? .fiveHours
    }
}

/// Provider branding sized to the row's text.
struct ProviderLogo: View {
    let provider: String

    @Environment(\.colorScheme) private var colorScheme

    private static let size: CGFloat = 14
    private static let letterFont = Font(NSFont.compactRounded(size: 7, weight: 600))
    private static let claudeOrange = Color(.sRGB, red: 217.0 / 255, green: 119.0 / 255, blue: 87.0 / 255)
    private static let images: [String: NSImage] = Dictionary(
        uniqueKeysWithValues: ["codex", "codex-dark", "antigravity"].compactMap { key in
            let name = "ProviderLogo-\(key)"
            let bundled = Bundle.main.url(forResource: name, withExtension: "png")
            let url = bundled ?? (Bundle.main.bundleURL.pathExtension == "app" ? nil : Bundle.module.url(forResource: name, withExtension: "png"))
            return url.flatMap { NSImage(contentsOf: $0) }.map { (key, $0) }
        }
    )

    private var asset: NSImage? {
        Self.images[provider == "codex" && colorScheme == .dark ? "codex-dark" : provider]
    }

    var body: some View {
        Group {
            if let asset {
                Image(nsImage: asset)
                    .renderingMode(.original)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                fallback
            }
        }
        .frame(width: Self.size, height: Self.size)
        .help(ProviderDisplay.title(provider))
        .accessibilityLabel(ProviderDisplay.title(provider))
    }

    @ViewBuilder private var fallback: some View {
        switch ProviderMark.forProvider(named: provider) ?? .letters(ProviderMark.letters(forName: ProviderDisplay.title(provider))) {
        case let .logo(icon):
            SimpleIconShape(icon: icon)
                .fill(icon.slug == "claude" ? Self.claudeOrange : Color.secondary)
                .padding(0.5)
        case let .letters(code):
            RoundedRectangle(cornerRadius: 4.25 * Self.size / 16, style: .continuous)
                .inset(by: 0.5)
                .overlay {
                    Text(code)
                        .font(Self.letterFont)
                        .tracking(-0.15)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
        }
    }
}

/// A Simple Icons path, fitted into the frame and centred.
private struct SimpleIconShape: Shape {
    /// Parsed once, by slug.
    private static let paths = Dictionary(uniqueKeysWithValues: SimpleIcon.all.map { icon in
        (icon.slug, SVGPath.cgPath(icon.pathData).map { Path($0) } ?? Path())
    })

    let path: Path

    init(icon: SimpleIcon) {
        path = Self.paths[icon.slug] ?? Path()
    }

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / SimpleIcon.viewBox
        let bounds = path.boundingRect
        return path.applying(
            CGAffineTransform(translationX: rect.midX - bounds.midX * scale, y: rect.midY - bounds.midY * scale)
                .scaledBy(x: scale, y: scale)
        )
    }
}
