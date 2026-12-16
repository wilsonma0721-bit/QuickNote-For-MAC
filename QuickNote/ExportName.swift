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

/// Keep the collision suffix and extension intact, even for multi-scalar emoji.
enum FileNameLimit {
    static func fit(_ stem: String, suffix: String = "", ext: String) -> String {
        let ending = suffix + (ext.isEmpty ? "" : "." + ext)
        var remaining = 255 - ending.utf8.count
        if stem.utf8.count <= remaining { return stem + ending }
        var prefix = ""
        for character in stem {
            let size = character.utf8.count
            guard size <= remaining else { break }
            prefix.append(character)
            remaining -= size
        }
        return (prefix.isEmpty ? "QuickNote" : prefix) + ending
    }
}
