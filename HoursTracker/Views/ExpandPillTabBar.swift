import SwiftUI

/// One entry in `ExpandPillTabBar`.
struct ExpandPillTabItem<Tab: Hashable>: Identifiable {
    let tab: Tab
    let title: String
    let systemImage: String
    /// Kept identical to the old native tab items ("tab.home" …) so UI tests and
    /// accessibility tooling find the same identifiers.
    let identifier: String

    var id: String { identifier }
}

/// 2027 tab bar: only the selected tab is expanded into an accent pill with its
/// name; the others are icon-only and share the remaining width. The pill slides
/// between tabs (`matchedGeometryEffect`) instead of the selection jumping.
///
/// Why it exists: five labelled tabs make every icon small and the labels long
/// in Hebrew / Arabic / Russian. Showing one name at a time keeps the targets big.
///
/// Selection goes through the same `Binding` the native `TabView` uses, so the
/// "unsaved Settings changes" guard in `MainTabView.tabSelection` still runs.
/// The tab content stays inside the real `TabView` (hidden native bar), so the
/// per-tab state, pop-to-root and deep links are untouched.
///
/// Motion is scoped to this view with `.animation(_, value:)` — never
/// `withAnimation` — so it cannot leak into `TabView`'s own transition (see the
/// notes in `MainTabView` and `PayslipsTabView`).
struct ExpandPillTabBar<Tab: Hashable>: View {
    let items: [ExpandPillTabItem<Tab>]
    @Binding var selection: Tab
    var accent: Color

    @Namespace private var pillNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items) { item in
                tabButton(item)
            }
        }
        .padding(6)
        .background(.ultraThinMaterial, in: Capsule())
        .background(DS.Palette.raised.opacity(0.7), in: Capsule())
        .overlay(Capsule().strokeBorder(DS.Palette.hairline, lineWidth: 1))
        .padding(.horizontal, DS.Space.md)
        .padding(.bottom, DS.Space.xxs)
        .animation(DS.Motion.animation(DS.Motion.state, reduceMotion: reduceMotion), value: selection)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func tabButton(_ item: ExpandPillTabItem<Tab>) -> some View {
        let isOn = item.tab == selection
        return Button {
            selection = item.tab
        } label: {
            HStack(spacing: 8) {
                Image(systemName: item.systemImage)
                    .font(.system(size: 20, weight: .semibold))
                if isOn {
                    Text(item.title)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .transition(.opacity)
                }
            }
            .foregroundStyle(isOn ? DS.Palette.ink : DS.Palette.textSecondary)
            .padding(.horizontal, isOn ? 16 : 0)
            .frame(maxWidth: isOn ? nil : .infinity)
            .frame(minWidth: 44, minHeight: 46)
            .background {
                if isOn {
                    Capsule()
                        .fill(accent)
                        .matchedGeometryEffect(id: "pill", in: pillNamespace)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .layoutPriority(isOn ? 1 : 0)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(item.identifier)
    }
}
