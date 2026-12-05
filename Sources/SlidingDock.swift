import SwiftUI

enum DockPage: Int, CaseIterable, Hashable {
    case home, connection, carPlay

    var title: String {
        switch self {
        case .home: return "首页"
        case .connection: return "连接车机"
        case .carPlay: return "CarPlay"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house"
        case .connection: return "antenna.radiowaves.left.and.right"
        case .carPlay: return "car"
        }
    }

    var identifier: String {
        switch self {
        case .home: return "homeDock"
        case .connection: return "connectVehicle"
        case .carPlay: return "carPlayDock"
        }
    }
}

struct SlidingDock: View {
    let selection: DockPage
    let accent: Color
    let onSelect: (DockPage) -> Void

    @GestureState private var touch: DockTouch?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var itemHeight = 49.0
    @ScaledMetric(relativeTo: .caption) private var iconSize = 19.0
    private let pages = DockPage.allCases
    private let inset: CGFloat = 5

    var body: some View {
        GeometryReader { geometry in
            let slot = (geometry.size.width - 2 * inset) / CGFloat(pages.count)
            dockGlass(slotWidth: slot)
                .overlay { dockLabels(slotWidth: slot) }
                .contentShape(Capsule())
                .highPriorityGesture(touchGesture(slotWidth: slot))
                .animation(reduceMotion ? nil : .snappy(duration: 0.27), value: selection)
        }
        .frame(height: itemHeight + 2 * inset)
        .frame(maxWidth: 376)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func dockGlass(slotWidth: CGFloat) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            GlassEffectContainer(spacing: 0) {
                glassSurfaces(slotWidth: slotWidth)
            }
        } else {
            glassSurfaces(slotWidth: slotWidth)
        }
    }

    private func glassSurfaces(slotWidth: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(.clear)
                .frame(height: itemHeight + 2 * inset)
                .modifier(DockGlass())
                .allowsHitTesting(false)

            lens(slotWidth: slotWidth)
                .offset(x: inset + lensOffset(slotWidth: slotWidth))
                .allowsHitTesting(false)
                .accessibilityHidden(true)

        }
    }

    // Use a foreground overlay so the glass's shared sampling region only
    // refracts the page beneath it and does not sample the dock labels.
    private func dockLabels(slotWidth: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(pages, id: \.self) { page in
                button(page).frame(width: slotWidth)
            }
        }
        .padding(inset)
    }

    private func lens(slotWidth: CGFloat) -> some View {
        let pressed = touch != nil
        return lensSurface(pressed: pressed)
            .frame(width: slotWidth, height: itemHeight)
            .modifier(SelectionGlass(active: pressed, accent: accent))
            .scaleEffect(x: pressed && !reduceMotion ? 1.12 : 1,
                         y: pressed && !reduceMotion ? 1.27 : 1)
            .animation(reduceMotion ? nil : .spring(duration: 0.23, bounce: 0.24), value: pressed)
    }

    private func lensSurface(pressed: Bool) -> some View {
        Capsule()
            .fill(.primary.opacity(pressed ? 0.11 : 0.14))
            .overlay {
                Capsule().strokeBorder(
                    LinearGradient(colors: [.white.opacity(pressed ? 0.65 : 0.20), accent.opacity(pressed ? 0.40 : 0.10)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: pressed ? 1 : 0.5
                )
            }
    }

    private func lensOffset(slotWidth: CGFloat) -> CGFloat {
        let slot = CGFloat(touch?.startIndex ?? selection.rawValue)
        let shift = touch?.movement.width ?? 0
        return max(0, min(slotWidth * CGFloat(pages.count - 1), slotWidth * slot + shift))
    }

    private func index(at x: CGFloat, slotWidth: CGFloat) -> Int {
        guard slotWidth > 0 else { return selection.rawValue }
        return min(max(0, Int((x - inset) / slotWidth)), pages.count - 1)
    }

    private func touchGesture(slotWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touch) { value, state, _ in
                let movement = value.translation
                if abs(movement.height) > max(12, abs(movement.width)) { return }
                state = DockTouch(startIndex: index(at: value.startLocation.x, slotWidth: slotWidth), movement: movement)
            }
            .onEnded { value in
                guard slotWidth > 0 else { return }
                let movement = value.translation
                let start = index(at: value.startLocation.x, slotWidth: slotWidth)
                if hypot(movement.width, movement.height) <= 12 {
                    onSelect(pages[start])
                    return
                }
                guard abs(movement.width) > abs(movement.height) else { return }
                let actual = movement.width / slotWidth
                let predicted = value.predictedEndTranslation.width / slotWidth
                let nearest = Int(actual.rounded())
                let advance = nearest == 0 && abs(predicted) >= 0.42 ? (movement.width > 0 ? 1 : -1) : nearest
                let index = min(max(0, start + advance), pages.count - 1)
                onSelect(pages[index])
            }
    }

    private struct DockTouch {
        let startIndex: Int
        let movement: CGSize
    }

    private func button(_ page: DockPage) -> some View {
        Button { onSelect(page) } label: {
            VStack(spacing: 3) {
                Image(systemName: page == selection && page == .home ? "house.fill" : page.icon)
                    .font(.system(size: iconSize, weight: .semibold))
                Text(page.title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(selection == page ? accent : .primary)
            .frame(maxWidth: .infinity, minHeight: itemHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(page.identifier)
        .accessibilityAddTraits(selection == page ? .isSelected : [])
        .accessibilityHint("也可以在底栏左右滑动切换")
    }
}


private struct SelectionGlass: ViewModifier {
    let active: Bool
    let accent: Color
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            content.glassEffect(active ? .clear.tint(accent.opacity(0.20)).interactive() : .identity, in: Capsule())
        } else {
            content
        }
    }
}
