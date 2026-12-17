import AppKit

enum Editing {
    static let highlight = "QuickNote.disableSyntax"
    static let snippets = "QuickNote.disableSnippets"
    static let calculate = "QuickNote.disableCalculator"
    static let sizeKey = "QuickNote.textSize"
    static func enabled(_ key: String) -> Bool { !UserDefaults.standard.bool(forKey: key) }
    static var size: CGFloat {
        let n = UserDefaults.standard.double(forKey: sizeKey)
        return (9...40).contains(n) ? n : 13
    }
    static let templates = ["/frac": "\\frac{}{}", "/sqrt": "\\sqrt{}", "/sum": "\\sum_{}^{}",
                            "/int": "\\int_{}^{}", "/lim": "\\lim_{}", "/vec": "\\vec{}"]

    static func stats(_ text: String) -> [Int] {
        var han = 0, words = 0, breaks = 0
        var inWord = false
        for ch in text {
            if ch.isNewline { breaks += 1 }
            for scalar in ch.unicodeScalars {
                if scalar.properties.isIdeographic { han += 1 }
                switch scalar.value {
                case 65...90, 97...122:
                    if !inWord { words += 1 }
                    inWord = true
                case 39, 8217: break
                default: inWord = false
                }
            }
        }
        return [han, words, text.count, text.isEmpty ? 0 : breaks + 1]
    }
}

/// Only arithmetic, with a bounded input length and no evaluation of source code.
private struct Arithmetic {
    let bytes: [UInt8]
    var i = 0
    var usedOperator = false
    mutating func skipSpaces() {
        while i < bytes.count && (bytes[i] == 32 || bytes[i] == 9) { i += 1 }
    }
    mutating func take(_ c: UInt8) -> Bool {
        skipSpaces()
        guard i < bytes.count, bytes[i] == c else { return false }
        i += 1
        return true
    }
    mutating func factor() -> Double? {
        if take(45) { return factor().map { -$0 } }
        if take(43) { return factor() }
        if take(40) {
            guard let n = sum(), take(41) else { return nil }
            return n
        }
        let start = i
        while i < bytes.count && ((48...57).contains(bytes[i]) || bytes[i] == 46) { i += 1 }
        return Double(String(decoding: bytes[start..<i], as: UTF8.self))
    }
    mutating func product() -> Double? {
        guard var n = factor() else { return nil }
        while true {
            let multiply = take(42)
            guard multiply || take(47) else { return n }
            guard let v = factor(), multiply || v != 0 else { return nil }
            n = multiply ? n * v : n / v
            usedOperator = true
        }
    }
    mutating func sum() -> Double? {
        guard var n = product() else { return nil }
        while true {
            let plus = take(43)
            guard plus || take(45) else { return n }
            guard let v = product() else { return nil }
            n += plus ? v : -v
            usedOperator = true
        }
    }
    static func result(_ expression: String) -> String? {
        guard expression.utf8.count <= 192 else { return nil }
        var parser = Arithmetic(bytes: Array(expression.replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/").utf8))
        guard let n = parser.sum(), n.isFinite, parser.i == parser.bytes.count, parser.usedOperator else { return nil }
        return String(format: "%.15g", n)
    }
}

struct Suggestion {
    let replacement: String
    let length: Int
    let offset: Int

    static func at(_ text: NSString, cursor: Int) -> Suggestion? {
        guard cursor > 0, cursor <= text.length,
              cursor == text.length || [10,13,36].contains(text.character(at: cursor)) else { return nil }
        let end = text.character(at: cursor - 1)
        guard end == 61 || (97...122).contains(end) else { return nil }
        var start = cursor
        while start > 0 && cursor - start < 200 && ![10,13].contains(text.character(at: start - 1)) { start -= 1 }
        let line = text.substring(with: NSRange(location: start, length: cursor - start))
        if end == 61, Editing.enabled(Editing.calculate), cursor - start < 200,
           let value = Arithmetic.result(String(line.dropLast())) {
            return Suggestion(replacement: value, length: 0, offset: value.utf16.count)
        }
        guard Editing.enabled(Editing.snippets),
              let (command, body) = Editing.templates.first(where: { line.hasSuffix($0.key) }) else { return nil }
        let prefix = line.dropLast(command.count)
        guard prefix.last.map({ $0.isWhitespace || "$({[=+-".contains($0) }) ?? true else { return nil }
        let math = prefix.filter({$0 == "$"}).count % 2 == 1 || prefix.hasSuffix("$$") || prefix.hasSuffix("\\(") || prefix.hasSuffix("\\[")
        let replacement = math ? body : "$" + body + "$"
        return Suggestion(replacement: replacement, length: command.count, offset: replacement.prefix(through: replacement.firstIndex(of: "{")!).utf16.count)
    }
}

enum Syntax {
    private static let block = try! NSRegularExpression(pattern: #"(?ms)^[ \t]*(?:\x60{3}|~{3})[^\n]*\n(.*?)^[ \t]*(?:\x60{3}|~{3})"#)
    private static let source = try! NSRegularExpression(pattern: #"(?m)^[ \t]*(?:func |let |var |struct |enum |guard |import |class |def |async |from \w+ import |const |function |console\.log\(|print\(|if |for |return |@State |export )"#)
    private static let token = try! NSRegularExpression(pattern: #"(//[^\n]*|#[^\n]*)|("(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')|\b(\d+(?:\.\d+)?)\b|\b(?:let|var|if|else|elif|for|while|in|of|is|as|and|not|or|import|from|return|struct|class|enum|actor|protocol|extension|func|guard|switch|case|break|continue|do|try|catch|throw|throws|private|public|static|final|self|weak|nil|true|false|async|await|def|lambda|pass|with|except|True|False|None|const|function|new|this|export|default|null|undefined)\b"#)
    static func paint(_ editor: NoteEditor) {
        guard let layout = editor.layoutManager, let storage = editor.textStorage else { return }
        let all = NSRange(location: 0, length: storage.length)
        if editor.hasSyntax {
            layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: all)
            editor.hasSyntax = false
        }
        guard all.length > 0, all.length < 200_000, Editing.enabled(Editing.highlight) else { return }
        let text = storage.string
        var ranges = block.matches(in: text, range: all).map { $0.range(at: 1) }
        if ranges.isEmpty && source.firstMatch(in: text, range: all) != nil { ranges = [all] }
        var remaining = 5000
        for range in ranges where remaining > 0 {
            token.enumerateMatches(in: text, range: range) { match, _, stop in
                guard let match else { return }
                let color: NSColor
                if match.range(at: 1).location != NSNotFound { color = .systemGreen }
                else if match.range(at: 2).location != NSNotFound { color = .systemRed }
                else if match.range(at: 3).location != NSNotFound { color = .systemBlue }
                else { color = .systemPurple }
                editor.hasSyntax = true
                layout.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: match.range)
                remaining -= 1
                if remaining == 0 { stop.pointee = true }
            }
        }
    }
}
