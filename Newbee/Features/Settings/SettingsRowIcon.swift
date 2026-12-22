import NewbeeShared
import SwiftUI

/// The glyph in a Settings row's icon tile: an SF Symbol or one of Newbee's feed icons.
enum SettingsGlyph {
    case system(String)
    case feed(FeedGlyph)
}

/// A soft tinted tile with the glyph in its ink color, like iOS Settings but in the app's
/// pastel feed colors (docs/UX_SPEC.md §3.10).
struct SettingsRowIcon: View {
    let glyph: SettingsGlyph
    /// Pastel fill behind the glyph.
    let tint: Color
    /// Glyph color (the darker ink of `tint` in light mode, for contrast).
    let ink: Color

    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 30

    var body: some View {
        Group {
            switch glyph {
            case .system(let name):
                Image(systemName: name)
                    .font(.system(size: side * 0.52, weight: .semibold))
            case .feed(let feed):
                FeedIcon(feed, fixedSize: side * 0.66)
            }
        }
        .foregroundStyle(ink)
        .frame(width: side, height: side)
        .background(tint.opacity(0.26), in: RoundedRectangle(cornerRadius: side * 0.27, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// A Settings row's look: each page row's icon and its colors.
struct SettingsRowStyle {
    let glyph: SettingsGlyph
    let tint: Color
    let ink: Color
}

/// A Label with its icon in a `SettingsRowIcon` tile.
struct SettingsLabelStyle: LabelStyle {
    let style: SettingsRowStyle

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: NBSpacing.m) {
            SettingsRowIcon(glyph: style.glyph, tint: style.tint, ink: style.ink)
            configuration.title
                // Row separators start under the title, as with iOS Settings' icons.
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
    }
}
