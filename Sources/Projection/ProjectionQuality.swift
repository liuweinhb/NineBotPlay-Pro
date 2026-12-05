import SwiftUI

enum ProjectionQuality: String, CaseIterable, Identifiable {
    case compatible = "兼容"
    case clear = "高清"
    var id: Self { self }
    var bitRate: Int32 { self == .compatible ? 128_000 : 240_000 }
}

enum ProjectionFrameRate: String, CaseIterable, Identifiable {
    case automatic = "自适应 10–20 帧"
    case compatible = "兼容 10 帧"

    var id: Self { self }
    var ceiling: Int { self == .automatic ? 20 : 10 }
}

struct ProjectionFramePacing {
    private static let rates = [10, 12, 15, 18, 20]
    private var level = 0
    private let ceiling: Int
    private var nextFrame: TimeInterval = 0
    private var windowStart: TimeInterval
    private var sent = 0
    private var stalled = 0
    private var longestEncode = 0
    private(set) var outgoingFPS = 0.0

    var target: Int { Self.rates[level] }

    init(at now: TimeInterval = 0, ceiling: Int = 10) {
        windowStart = now
        nextFrame = now
        self.ceiling = ceiling
    }

    mutating func takeSlot(at now: TimeInterval, ready: Bool) -> Bool {
        let window = now - windowStart
        if window >= 2 {
            outgoingFPS = Double(sent) / window
            if stalled >= 3 || longestEncode > 700 / target {
                level = max(0, level - 1)
            } else if stalled == 0, outgoingFPS >= Double(target) * 0.88,
                      longestEncode <= 550 / target, level + 1 < Self.rates.count,
                      Self.rates[level + 1] <= ceiling {
                level += 1
            }
            windowStart = now
            sent = 0; stalled = 0; longestEncode = 0
        }
        guard now >= nextFrame else { return false }
        let interval = 1 / Double(target)
        nextFrame = max(nextFrame + interval, now + interval * 0.75)
        if !ready { stalled += 1 }
        return true
    }

    mutating func sentFrame(milliseconds: Int) {
        sent += 1
        longestEncode = max(longestEncode, milliseconds)
    }

    mutating func returnToCompatibility(at now: TimeInterval) {
        self = Self(at: now, ceiling: 10)
    }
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
