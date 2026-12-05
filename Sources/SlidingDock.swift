import SwiftUI

enum DockPage: Hashable {
    case connection, carPlay
}

struct SlidingDock: View {
    let selection: DockPage?
    let accent: Color
    let onSelect: (DockPage) -> Void

    @GestureState private var drag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            button(.connection, title: "连接车机", icon: "antenna.radiowaves.left.and.right", identifier: "connectVehicle")
            button(.carPlay, title: "CarPlay", icon: "car", identifier: "carPlayDock")
        }
        .padding(5)
        .background {
            GeometryReader { geometry in
                let slot = geometry.size.width / 2
                let start: CGFloat = selection == .connection ? 0 : selection == .carPlay ? slot : slot / 2
                let offset = max(0, min(slot, start + drag))
                Capsule()
                    .fill(accent.opacity(0.16))
                    .overlay(Capsule().strokeBorder(accent.opacity(0.42), lineWidth: 1))
                    .frame(width: slot)
                    .offset(x: offset)
                    .opacity(selection != nil || drag != 0 ? 1 : 0)
            }
            .accessibilityHidden(true)
        }
        .frame(maxWidth: 360)
        .contentShape(Capsule())
        .modifier(DockGlass())
        .highPriorityGesture(DragGesture(minimumDistance: 12)
            .updating($drag) { value, state, _ in
                let movement = value.translation
                if abs(movement.width) > abs(movement.height) { state = movement.width }
            }
            .onEnded { value in
                let movement = value.translation
                guard abs(movement.width) > 30, abs(movement.width) > abs(movement.height) else { return }
                onSelect(movement.width > 0 ? .carPlay : .connection)
            })
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: selection)
        .frame(maxWidth: .infinity)
    }

    private func button(_ page: DockPage, title: String, icon: String, identifier: String) -> some View {
        Button { onSelect(page) } label: {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selection == page ? accent : .primary)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(selection == page ? .isSelected : [])
        .accessibilityHint("也可以在底栏左右滑动切换")
    }
}
