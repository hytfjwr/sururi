extension SearchQuery {
    /// Sentences whose text holds the start of this one, exactly.
    init(containing text: String) {
        var needle: [UInt8] = []
        for scalar in text.unicodeScalars {
            let next = Array(String(scalar).utf8)
            if needle.count + next.count > 255 { break }
            needle += next
        }
        bytes = [0, 1, UInt8(needle.count)] + needle
    }
}
