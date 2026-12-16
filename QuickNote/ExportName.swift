import Foundation

enum ExportName {
    static func title(_ firstLine: String) -> String {
        let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".#"))
        var title = firstLine
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .filter { !$0.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) }
            .trimmingCharacters(in: trim)
        title = String(title.prefix(40)).trimmingCharacters(in: trim)
        return title.isEmpty ? "QuickNote" : title
    }
}
