import Foundation

struct LyricTimeline: Equatable {
    struct Cue: Equatable {
        let time: TimeInterval
        let text: String
    }

    let cues: [Cue]

    init(_ source: String) {
        var offset = 0.0
        var entries: [Cue] = []
        let pattern = try! NSRegularExpression(pattern: #"^([0-9]{1,3}):([0-9]{1,2})(?:[.:]([0-9]{1,3}))?$"#)
        for rawLine in source.split(whereSeparator: \.isNewline) {
            var line = String(rawLine).trimmingCharacters(in: .whitespaces)
            var times: [Double] = []
            while line.first == "[", let end = line.firstIndex(of: "]") {
                let tag = String(line[line.index(after: line.startIndex)..<end])
                line.removeSubrange(...end)
                if tag.lowercased().hasPrefix("offset:"),
                   let millis = Double(tag.dropFirst(7)), millis.isFinite {
                    offset = max(-30, min(30, millis / 1000))
                }
                guard let match = pattern.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
                      let minutes = Range(match.range(at: 1), in: tag).flatMap({ Double(tag[$0]) }),
                      let seconds = Range(match.range(at: 2), in: tag).flatMap({ Double(tag[$0]) }),
                      seconds < 60 else { continue }
                let fraction = Range(match.range(at: 3), in: tag).flatMap { Double("0." + tag[$0]) } ?? 0
                times.append(minutes * 60 + seconds + fraction)
            }
            let text = String(line.trimmingCharacters(in: .whitespaces).prefix(240))
            if !text.isEmpty { for time in times { entries.append(.init(time: time, text: text)) } }
        }
        let sorted = entries.enumerated().sorted { a, b in
            a.element.time == b.element.time ? a.offset < b.offset : a.element.time < b.element.time
        }
        var compact: [Cue] = []
        for (_, cue) in sorted {
            let time = max(0, cue.time + offset)
            if let last = compact.last, last.time == time {
                if last.text != cue.text && last.text.count < 240 {
                    compact[compact.count - 1] = .init(time: time, text: String((last.text + "\n" + cue.text).prefix(240)))
                }
            } else {
                compact.append(.init(time: time, text: cue.text))
            }
        }
        cues = compact
    }

    func lyrics(at time: TimeInterval) -> (current: String, next: String) {
        var lower = 0, upper = cues.count
        while lower < upper {
            let mid = (lower + upper) / 2
            if cues[mid].time <= time { lower = mid + 1 } else { upper = mid }
        }
        let next = lower < cues.count ? cues[lower].text : ""
        guard lower > 0 else { return ("", next) }
        let current = cues[lower - 1]
        if current.text.count <= 24 { return (current.text, next) }
        let pages = stride(from: 0, to: current.text.count, by: 24).map {
            String(current.text.dropFirst($0).prefix(24)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let duration = max(0.1, lower < cues.count ? cues[lower].time - current.time : 12)
        let fraction = max(0, min(1, (time - current.time) / duration))
        let index = min(pages.count - 1, Int(fraction * Double(pages.count)))
        return (pages[index], index + 1 < pages.count ? pages[index + 1] : next)
    }
}
