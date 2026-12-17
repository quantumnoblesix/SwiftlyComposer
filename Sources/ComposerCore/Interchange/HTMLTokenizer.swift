/// A token of an HTML fragment.
enum HTMLToken: Equatable {
    case startTag(name: String, attributes: [String: String], selfClosing: Bool)
    case endTag(name: String)
    case text(String)
}

/// A forgiving tokenizer for the HTML fragments found in messages.
///
/// It understands tags, attributes, comments and character references, and
/// treats anything malformed as text. Tag and attribute names are lowercased.
enum HTMLTokenizer {
    static func tokenize(_ html: String) -> [HTMLToken] {
        let characters = Array(html.normalizingLineEndings())
        var tokens: [HTMLToken] = []
        var text = ""
        var index = 0

        func flushText() {
            if !text.isEmpty {
                tokens.append(.text(decodeCharacterReferences(text)))
                text = ""
            }
        }

        func starts(with prefix: String, at position: Int) -> Bool {
            var position = position
            for character in prefix {
                guard position < characters.count,
                      characters[position].lowercased() == String(character) else { return false }
                position += 1
            }
            return true
        }

        func skip(past terminator: String) {
            while index < characters.count, !starts(with: terminator, at: index) { index += 1 }
            index = min(characters.count, index + terminator.count)
        }

        func readName() -> String {
            var name = ""
            while index < characters.count {
                let character = characters[index]
                if character.isWhitespace || character == ">" || character == "/" || character == "=" { break }
                name.append(character)
                index += 1
            }
            return name.lowercased()
        }

        func skipWhitespace() {
            while index < characters.count, characters[index].isWhitespace { index += 1 }
        }

        while index < characters.count {
            guard characters[index] == "<", index + 1 < characters.count else {
                text.append(characters[index])
                index += 1
                continue
            }
            let next = characters[index + 1]

            if starts(with: "<!--", at: index) {
                flushText()
                skip(past: "-->")
            } else if next == "!" || next == "?" {
                flushText()
                skip(past: ">")
            } else if next == "/", index + 2 < characters.count, characters[index + 2].isLetter {
                flushText()
                index += 2
                let name = readName()
                skip(past: ">")
                tokens.append(.endTag(name: name))
            } else if next.isLetter {
                flushText()
                index += 1
                let name = readName()
                var attributes: [String: String] = [:]
                var selfClosing = false
                while index < characters.count {
                    skipWhitespace()
                    guard index < characters.count else { break }
                    if characters[index] == ">" {
                        index += 1
                        break
                    }
                    if characters[index] == "/" {
                        selfClosing = true
                        index += 1
                        continue
                    }
                    let attribute = readName()
                    if attribute.isEmpty {
                        index += 1
                        continue
                    }
                    skipWhitespace()
                    var value = ""
                    if index < characters.count, characters[index] == "=" {
                        index += 1
                        skipWhitespace()
                        if index < characters.count, characters[index] == "\"" || characters[index] == "'" {
                            let quote = characters[index]
                            index += 1
                            while index < characters.count, characters[index] != quote {
                                value.append(characters[index])
                                index += 1
                            }
                            index += 1
                        } else {
                            while index < characters.count, !characters[index].isWhitespace, characters[index] != ">" {
                                value.append(characters[index])
                                index += 1
                            }
                        }
                    }
                    selfClosing = false
                    attributes[attribute] = decodeCharacterReferences(value)
                }
                tokens.append(.startTag(name: name, attributes: attributes, selfClosing: selfClosing))
            } else {
                text.append("<")
                index += 1
            }
        }
        flushText()
        return tokens
    }

    private static let namedReferences: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}",
        "ndash": "\u{2013}", "mdash": "\u{2014}", "hellip": "\u{2026}", "copy": "\u{00A9}",
        "reg": "\u{00AE}", "trade": "\u{2122}", "laquo": "\u{00AB}", "raquo": "\u{00BB}",
        "lsquo": "\u{2018}", "rsquo": "\u{2019}", "ldquo": "\u{201C}", "rdquo": "\u{201D}",
        "bull": "\u{2022}", "middot": "\u{00B7}", "euro": "\u{20AC}", "zwj": "\u{200D}",
        "zwnj": "\u{200C}",
    ]

    /// Replaces `&name;`, `&#NNN;` and `&#xHHH;`. Unknown references stay as written.
    static func decodeCharacterReferences(_ string: String) -> String {
        guard string.contains("&") else { return string }
        var result = ""
        var remaining = string[...]
        while let ampersand = remaining.firstIndex(of: "&") {
            result += remaining[..<ampersand]
            let afterAmpersand = remaining.index(after: ampersand)
            let candidate = remaining[afterAmpersand...].prefix(32)
            if let semicolon = candidate.firstIndex(of: ";") {
                let name = String(candidate[..<semicolon])
                var decoded: String?
                if name.hasPrefix("#x") || name.hasPrefix("#X") {
                    decoded = UInt32(name.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String($0) }
                } else if name.hasPrefix("#") {
                    decoded = UInt32(name.dropFirst()).flatMap(Unicode.Scalar.init).map { String($0) }
                } else {
                    decoded = namedReferences[name]
                }
                if let decoded {
                    result += decoded
                    remaining = remaining[remaining.index(after: semicolon)...]
                    continue
                }
            }
            result += "&"
            remaining = remaining[afterAmpersand...]
        }
        result += remaining
        return result
    }
}
