import Foundation
public func CWL(_ text: String, _ arguments: [String] = []) -> String {
    arguments.enumerated().reduce(text) { $0.replacingOccurrences(of: "{\($1.offset + 1)}", with: $1.element) }
}
