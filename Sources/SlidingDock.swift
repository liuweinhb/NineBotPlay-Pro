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

    @GestureState private var drag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var itemHeight = 49.0
    @ScaledMetric(relativeTo: .caption) private var iconSize = 19.0
    private let pages = DockPage.allCases
    private let inset: CGFloat = 5

    var body: some View {
        GeometryReader { geometry in
            let slot = (geometry.size.width - 2 * inset) / CGFloat(pages.count)
            let offset = max(0, min(slot * CGFloat(pages.count - 1), slot * CGFloat(selection.rawValue) + drag))
            HStack(spacing: 0) {
                ForEach(pages, id: \.self) { page in
                    button(page).frame(width: slot)
                }
            }
            .background(alignment: .leading) {
                Capsule()
                    .fill(.primary.opacity(drag == 0 ? 0.13 : 0.19))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
                    .frame(width: slot)
                    .offset(x: offset)
                    .accessibilityHidden(true)
            }
            .padding(inset)
            .contentShape(Capsule())
            .modifier(DockGlass())
            .highPriorityGesture(swipe(slotWidth: slot))
            .animation(reduceMotion ? nil : .snappy(duration: 0.26, extraBounce: 0), value: selection)
        }
        .frame(height: itemHeight + 2 * inset)
        .frame(maxWidth: 376)
        .frame(maxWidth: .infinity)
    }

    private func swipe(slotWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($drag) { value, state, transaction in
                let movement = value.translation
                guard abs(movement.width) > abs(movement.height) else { return }
                transaction.animation = nil
                state = movement.width
            }
            .onEnded { value in
                let movement = value.translation
                guard abs(movement.width) > 24, abs(movement.width) > abs(movement.height), slotWidth > 0 else { return }
                let actual = movement.width / slotWidth
                let predicted = value.predictedEndTranslation.width / slotWidth
                let nearest = Int(actual.rounded())
                let advance = nearest == 0 && abs(predicted) >= 0.42 ? (movement.width > 0 ? 1 : -1) : nearest
                let index = min(max(0, selection.rawValue + advance), pages.count - 1)
                if index != selection.rawValue { onSelect(pages[index]) }
            }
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
