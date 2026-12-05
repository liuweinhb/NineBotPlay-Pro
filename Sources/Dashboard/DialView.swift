import SwiftUI

/// One fixed 240x320 renderer for the editor, exported frames and vehicle output.
struct DialView: View {
    let configuration: DialConfiguration
    let snapshot: DialSnapshot
    private var c: DialConfiguration { configuration.normalized() }
    private var color: Color { c.accent.color }
    private var fields: [DialField] { [c.primary] + c.secondary }
    private let background = Color(red: 0.025, green: 0.035, blue: 0.055)
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(c.theme == .terminal ? "> N/RIDE" : "N / RIDE").font(.system(size: 12, weight: .black, design: .monospaced))
                Spacer()
                Text(snapshot.demo ? "DEMO" : "LIVE").font(.system(size: 10, weight: .bold, design: .monospaced))
                Circle().fill(color).frame(width: 4, height: 4)
            }.foregroundStyle(color).frame(height: 20)
            layout.frame(width: 212, height: 260).clipped()
            HStack {
                Text(snapshot.demo ? "演示数据" : "手机数据 / — 为未接入")
                Spacer(); Text("02.4")
            }.font(.system(size: 9, weight: .medium, design: .monospaced)).foregroundStyle(.white.opacity(0.5)).frame(height: 16)
        }.padding(.horizontal, 14).padding(.vertical, 12)
            .frame(width: 240, height: 320).foregroundStyle(.white).background(background)
            .clipped().environment(\.colorScheme, .dark)
    }
    @ViewBuilder private var layout: some View {
        switch c.theme {
        case .pulse: pulse
        case .track: track
        case .cockpit: cockpit
        case .split: split
        case .matrix: matrix
        case .flip: flip
        case .analog: analog
        case .terminal: terminal
        }
    }
    private func value(_ field: DialField) -> String { snapshot.value(field, custom: c.customText) }
    private func readout(_ field: DialField, size: CGFloat, alignment: HorizontalAlignment = .center) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            if c.showLabels { Text(field.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.65)).lineLimit(1) }
            Text(value(field)).font(.system(size: field == .custom ? min(size, 26) : size, weight: .black, design: c.theme == .terminal ? .monospaced : .rounded))
                .monospacedDigit().lineLimit(field == .custom ? 2 : 1).minimumScaleFactor(field == .custom ? 0.5 : 0.25).accessibilityLabel(field.title + " " + value(field) + " " + field.unit)
            if !field.unit.isEmpty { Text(field.unit).font(.system(size: 12, weight: .bold)).foregroundStyle(color) }
        }.frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .center)
    }
    private func small(_ field: DialField, index: Int = 0) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if c.showLabels { Text(field.title).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.62)).lineLimit(1).minimumScaleFactor(0.8) }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value(field)).font(.system(size: field == .custom ? 12 : 22, weight: .bold, design: .rounded)).monospacedDigit().minimumScaleFactor(field == .custom ? 0.85 : 0.35).lineLimit(field == .custom ? 2 : 1)
                if !field.unit.isEmpty { Text(field.unit).font(.system(size: 9, weight: .semibold)).foregroundStyle(color).lineLimit(1) }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private var extras: some View {
        HStack(spacing: 8) { ForEach(c.secondary) { field in small(field) } }
            .frame(height: c.secondary.isEmpty ? 0 : 50)
    }
    private var pulse: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().trim(from: 0.12, to: 0.88).stroke(color.opacity(0.12), style: StrokeStyle(lineWidth: 11, lineCap: .round)).rotationEffect(.degrees(90))
                Circle().trim(from: 0.12, to: 0.12 + 0.76 * (snapshot.progress(c.primary) ?? 0)).stroke(color, style: StrokeStyle(lineWidth: 11, lineCap: .round)).rotationEffect(.degrees(90))
                Circle().stroke(color.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [2, 7])).padding(14)
                readout(c.primary, size: 67).padding(25)
            }.frame(height: c.secondary.isEmpty ? 236 : 194)
            extras
        }.frame(maxHeight: .infinity)
    }
    private var track: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                ForEach(0..<12) { index in
                    Rectangle().fill(color.opacity(Double(index) / 12 < (snapshot.progress(c.primary) ?? 0) ? 1 : 0.12))
                        .frame(height: CGFloat(8 + index * 2)).rotationEffect(.degrees(-16))
                }
            }.frame(height: 34)
            ZStack(alignment: .bottomLeading) {
                Path { p in p.move(to: CGPoint(x: 80, y: 0)); p.addLine(to: CGPoint(x: 212, y: 0)); p.addLine(to: CGPoint(x: 132, y: 135)); p.addLine(to: CGPoint(x: 0, y: 135)); p.closeSubpath() }
                    .fill(color.opacity(0.10))
                readout(c.primary, size: 94, alignment: .leading).padding(.horizontal, 8)
            }.frame(height: 140)
            Rectangle().fill(color).frame(height: 3)
            extras
        }.frame(maxHeight: .infinity)
    }
    private var cockpit: some View {
        VStack(spacing: 8) {
            HStack { Text("◁  TARGET"); Spacer(); Text("HUD  ▷") }.font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(color)
            ZStack {
                Canvas { ctx, size in
                    var p = Path()
                    for y in stride(from: 20.0, through: Double(size.height), by: 26) {
                        p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: 14, y: y))
                        p.move(to: CGPoint(x: size.width - 14, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
                    }
                    ctx.stroke(p, with: .color(color.opacity(0.7)), lineWidth: 1)
                    var brackets = Path()
                    for x in [0.0, Double(size.width)] { for y in [0.0, Double(size.height)] {
                        let dx = x == 0 ? 24.0 : -24.0, dy = y == 0 ? 22.0 : -22.0
                        brackets.move(to: CGPoint(x: x, y: y + dy)); brackets.addLine(to: CGPoint(x: x, y: y)); brackets.addLine(to: CGPoint(x: x + dx, y: y))
                    } }
                    ctx.stroke(brackets, with: .color(color), lineWidth: 3)
                }
                readout(c.primary, size: 76).padding(.horizontal, 18)
            }.frame(height: c.secondary.isEmpty ? 210 : 150)
            if !c.secondary.isEmpty {
                VStack(spacing: 4) { ForEach(c.secondary) { field in
                    HStack {
                        if c.showLabels { Text(field.title).foregroundStyle(.white.opacity(0.6)) }
                        Spacer(); Text(value(field)).fontWeight(.bold); Text(field.unit).foregroundStyle(color)
                    }.font(.system(size: 13, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.6)
                } }.padding(.horizontal, 4).frame(height: 66)
            }
        }.frame(maxHeight: .infinity)
    }
    private var split: some View {
        VStack(spacing: 7) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 5)
                readout(c.primary, size: 74, alignment: .leading)
            }.padding(10).frame(height: c.secondary.isEmpty ? 245 : 133).background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
            if let first = c.secondary.first {
                HStack(spacing: 10) {
                    Text("02").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(color)
                    readout(first, size: 45, alignment: .leading)
                }.padding(10).frame(height: c.secondary.count > 1 ? 70 : 110).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
            }
            if c.secondary.count > 1 {
                HStack(spacing: 8) { ForEach(Array(c.secondary.dropFirst())) { small($0) } }.frame(height: 40)
            }
        }.frame(maxHeight: .infinity)
    }
    private var matrix: some View {
        VStack(spacing: 7) {
            HStack { Text("SYSTEM / DATA"); Spacer(); Text("\(fields.count) CH") }.font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(color)
            if fields.count == 1 {
                tile(c.primary, index: 0).frame(height: 226)
            } else if fields.count == 2 {
                ForEach(Array(fields.enumerated()), id: \.element) { index, field in tile(field, index: index).frame(height: 109) }
            } else {
                HStack(spacing: 7) { tile(fields[0], index: 0); tile(fields[1], index: 1) }.frame(height: 109)
                HStack(spacing: 7) {
                    tile(fields[2], index: 2)
                    if fields.count > 3 { tile(fields[3], index: 3) }
                }.frame(height: 109)
            }
        }.frame(maxHeight: .infinity)
    }
    private func tile(_ field: DialField, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack { Text(String(format: "%02d", index + 1)); Spacer(); Circle().fill(color).frame(width: 3, height: 3) }.font(.system(size: 9, design: .monospaced)).foregroundStyle(color)
            Spacer(minLength: 0)
            readout(field, size: 40, alignment: .leading)
            Spacer(minLength: 0)
        }.padding(10).frame(maxWidth: .infinity).background(color.opacity(index == 0 ? 0.13 : 0.05), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(color.opacity(index == 0 ? 0.75 : 0.25)))
    }
    private var flip: some View {
        VStack(spacing: 12) {
            if c.showLabels { Text(c.primary.title).font(.system(size: 13, weight: .medium)).tracking(3).foregroundStyle(color) }
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.085))
                VStack(spacing: 0) { Spacer(); Rectangle().fill(.black).frame(height: 3); Spacer() }
                Text(value(c.primary)).font(.system(size: c.primary == .custom ? 26 : 70, weight: .black, design: .rounded)).monospacedDigit().minimumScaleFactor(c.primary == .custom ? 0.75 : 0.3).lineLimit(c.primary == .custom ? 2 : 1).padding(12)
                HStack { Capsule().fill(color).frame(width: 4, height: 18); Spacer(); Capsule().fill(color).frame(width: 4, height: 18) }.padding(.horizontal, 4)
            }.frame(height: c.secondary.isEmpty ? 196 : 146)
            if !c.primary.unit.isEmpty { Text(c.primary.unit).font(.system(size: 12, weight: .bold)).foregroundStyle(color) }
            extras
        }.frame(maxHeight: .infinity)
    }
    private var analog: some View {
        VStack(spacing: 5) {
            ZStack {
                Canvas { ctx, size in
                    let center = CGPoint(x: size.width / 2, y: 97.0), r = 88.0
                    for tick in 0...40 {
                        let angle = (Double(tick) / 40 * 270 + 135) * Double.pi / 180
                        let length = tick % 5 == 0 ? 12.0 : 5.0
                        var p = Path(); p.move(to: CGPoint(x: center.x + cos(angle) * (r - length), y: center.y + sin(angle) * (r - length)))
                        p.addLine(to: CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r))
                        ctx.stroke(p, with: .color(tick % 5 == 0 ? color : .white.opacity(0.35)), lineWidth: tick % 5 == 0 ? 3 : 1)
                    }
                    if let progress = snapshot.progress(c.primary) {
                        let angle = (progress * 270 + 135) * Double.pi / 180
                        var needle = Path(); needle.move(to: center); needle.addLine(to: CGPoint(x: center.x + cos(angle) * 70, y: center.y + sin(angle) * 70))
                        ctx.stroke(needle, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    }
                    ctx.fill(Path(ellipseIn: CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10)), with: .color(color))
                }
                VStack { Spacer(); readout(c.primary, size: 47).padding(.horizontal, 30) }.padding(.bottom, 3)
            }.frame(height: 195)
            extras
        }.frame(maxHeight: .infinity)
    }
    private var terminal: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Text("SYS.READY"); Spacer(); Text("▰▰▰") }.font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(color)
            Rectangle().fill(color).frame(height: 2)
            readout(c.primary, size: 40, alignment: .leading).frame(height: 80)
            ForEach(Array(c.secondary.enumerated()), id: \.element) { index, field in
                HStack(alignment: .center, spacing: 6) {
                    Text(String(format: "%02d", index + 1)).font(.system(size: 10, design: .monospaced)).foregroundStyle(color)
                    if c.showLabels { Text(field.title).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)) }
                    Spacer(minLength: 0)
                    Text(value(field)).font(.system(size: 22, weight: .bold, design: .monospaced)).minimumScaleFactor(0.35).lineLimit(1)
                    Text(field.unit).font(.system(size: 9)).foregroundStyle(color)
                }.frame(height: 32).overlay(alignment: .bottom) { Rectangle().fill(color.opacity(0.2)).frame(height: 1) }
            }
            Spacer(minLength: 0)
            Text("_ YOUR RIDE. YOUR RULES.").font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(color.opacity(0.7))
        }.padding(.vertical, 6)
    }
}
