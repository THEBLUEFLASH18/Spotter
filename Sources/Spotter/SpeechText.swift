import Foundation

/// Turns the bar's text into something that sounds right when spoken: no markup, code read as words,
/// and split into sentences so a voice can breathe between them.
enum SpeechText {
    /// Symbols a voice stumbles over, and how to say them. Longest first, so "===" wins over "==".
    private static let spokenSymbols: [(String, String)] = [
        ("!==", " is not equal to "), ("===", " triple equals "), ("=>", " arrow "), ("->", " arrow "),
        ("!=", " is not equal to "),
        ("==", " double equals "), ("<=", " less than or equal to "), (">=", " greater than or equal to "),
        ("&&", " and "), ("||", " or "), ("++", " plus plus "), ("--", " minus minus "),
        ("→", " to "), ("←", " back "), ("✓", ""), ("…", "."), ("“", ""), ("”", ""),
    ]

    /// Written abbreviations and how to say them (regular expressions, matched whole).
    private static let abbreviations: [(String, String)] = [
        (#"\be\.g\.,?"#, "for example,"), (#"\bi\.e\.,?"#, "that is,"), (#"\betc\."#, "and so on"),
        (#"\bvs\.?(?=\s)"#, "versus"), (#"\ba\.m\."#, "A M"), (#"\bp\.m\."#, "P M"), (#"\bU\.S\."#, "U S"),
    ]

    static func spoken(_ text: String) -> String {
        var out = text.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        // Abbreviations first, or their full stops would be read as "dot" and taken for sentence ends.
        for (short, long) in abbreviations {
            out = out.replacingOccurrences(of: short, with: long, options: [.regularExpression, .caseInsensitive])
        }
        // "new Set()" is said "new Set", and "add()" just "add".
        out = out.replacingOccurrences(of: #"(?<=[A-Za-z0-9_])\(\)"#, with: "", options: .regularExpression)
        for (symbol, words) in spokenSymbols { out = out.replacingOccurrences(of: symbol, with: words) }
        // "fruits.size" is said "fruits dot size"; a full stop at the end of a sentence is left alone.
        out = out.replacingOccurrences(of: #"(?<=[A-Za-z0-9_\]\)])\.(?=[A-Za-z_])"#, with: " dot ", options: .regularExpression)
        // "items[0]" is said "items at 0".
        out = out.replacingOccurrences(of: #"(?<=[A-Za-z0-9_])\[([^\]\s]{1,12})\]"#, with: " at $1", options: .regularExpression)
        // Comparisons and multiplication between two operands are spoken, not dropped.
        let before = #"(?<=[A-Za-z0-9_\)\]])\s*"#, after = #"\s*(?=[A-Za-z0-9_\(])"#
        out = out.replacingOccurrences(of: before + "<" + after, with: " is less than ", options: .regularExpression)
        out = out.replacingOccurrences(of: before + ">" + after, with: " is greater than ", options: .regularExpression)
        out = out.replacingOccurrences(of: before + #"\*"# + after, with: " times ", options: .regularExpression)
        out = out.replacingOccurrences(of: "_", with: " ")
        for mark in ["`", "*", "#", "{", "}", "[", "]", "<", ">", "|", "\\", "~", "^"] {
            out = out.replacingOccurrences(of: mark, with: " ")
        }
        out = out.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        out = out.replacingOccurrences(of: #"\s+([.,!?;:])"#, with: "$1", options: .regularExpression)
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// Joins the parts of a step so each ends like a sentence, instead of running into the next.
    static func joined(_ parts: [String]) -> String {
        parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { part in
                guard let last = part.last else { return part }
                return ".!?:".contains(last) ? part : part + "."
            }
            .joined(separator: " ")
    }

    /// Splits spoken text into sentences. Very long ones are broken at a comma, and tiny fragments
    /// are attached to their neighbour so nothing is spoken as a lone word.
    static func sentences(_ text: String, maxLength: Int = 240) -> [String] {
        let cleaned = spoken(text)
        guard !cleaned.isEmpty else { return [] }
        var pieces: [String] = []
        var current = ""
        let characters = Array(cleaned)
        for (index, character) in characters.enumerated() {
            current.append(character)
            let atEnd = ".!?".contains(character)
            let nextIsSpace = index + 1 >= characters.count || characters[index + 1] == " "
            // "e.g." and "3.5" are not sentence ends: the next character must be a space or the end.
            if atEnd && nextIsSpace {
                pieces.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            }
        }
        if !current.trimmingCharacters(in: .whitespaces).isEmpty { pieces.append(current.trimmingCharacters(in: .whitespaces)) }

        var out: [String] = []
        for piece in pieces where !piece.isEmpty {
            if let last = out.last, last.count < 25 || piece.count < 12 {
                out[out.count - 1] = last + " " + piece
            } else {
                out.append(piece)
            }
        }
        return out.flatMap { split($0, maxLength: maxLength) }
    }

    private static func split(_ sentence: String, maxLength: Int) -> [String] {
        guard sentence.count > maxLength else { return [sentence] }
        let middle = sentence.index(sentence.startIndex, offsetBy: sentence.count / 2)
        // The comma or semicolon nearest the middle.
        let breaks = sentence.indices.filter { ",;".contains(sentence[$0]) }
        guard let cut = breaks.min(by: {
            abs(sentence.distance(from: $0, to: middle)) < abs(sentence.distance(from: $1, to: middle))
        }) else { return [sentence] }
        let head = String(sentence[...cut]).trimmingCharacters(in: .whitespaces)
        let tail = String(sentence[sentence.index(after: cut)...]).trimmingCharacters(in: .whitespaces)
        guard head.count > 20, tail.count > 20 else { return [sentence] }
        return split(head, maxLength: maxLength) + split(tail, maxLength: maxLength)
    }
}
