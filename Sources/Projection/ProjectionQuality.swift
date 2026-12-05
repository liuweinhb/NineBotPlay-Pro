import SwiftUI

enum ProjectionQuality: String, CaseIterable, Identifiable {
    case compatible = "兼容"
    case clear = "高清"
    var id: Self { self }
    var bitRate: Int32 { self == .compatible ? 128_000 : 240_000 }
}

struct PrimaryActionLabel: View {
    let title: String
    let icon: String

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: icon).accessibilityHidden(true)
            Text(title).multilineTextAlignment(.center)
        }
        .font(.headline)
        .frame(maxWidth: .infinity, minHeight: 34, alignment: .center)
    }
}
