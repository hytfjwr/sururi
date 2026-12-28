/// Half-width katakana, where the voicing marks are characters of their own.
enum HalfKatakana {
    /// For ぁ to ゖ in Unicode order.
    private static let kana: [String] = """
        ｧ ｱ ｨ ｲ ｩ ｳ ｪ ｴ ｫ ｵ ｶ ｶﾞ ｷ ｷﾞ ｸ ｸﾞ ｹ ｹﾞ ｺ ｺﾞ ｻ ｻﾞ ｼ ｼﾞ ｽ ｽﾞ ｾ ｾﾞ ｿ ｿﾞ ﾀ ﾀﾞ ﾁ ﾁﾞ ｯ ﾂ ﾂﾞ ﾃ ﾃﾞ ﾄ ﾄﾞ \
        ﾅ ﾆ ﾇ ﾈ ﾉ ﾊ ﾊﾞ ﾊﾟ ﾋ ﾋﾞ ﾋﾟ ﾌ ﾌﾞ ﾌﾟ ﾍ ﾍﾞ ﾍﾟ ﾎ ﾎﾞ ﾎﾟ ﾏ ﾐ ﾑ ﾒ ﾓ ｬ ﾔ ｭ ﾕ ｮ ﾖ ﾗ ﾘ ﾙ ﾚ ﾛ ﾜ ﾜ ヰ ヱ ｦ ﾝ ｳﾞ ｶ ｹ
        """.split(separator: " ").map(String.init)

    private static let symbols: [Unicode.Scalar: String] = [
        "ー": "ｰ", "、": "､", "。": "｡", "「": "｢", "」": "｣", "・": "･",
    ]

    static func text(_ codes: some Sequence<UInt8>) -> String {
        var out = ""
        for code in codes {
            for s in Kana.hiragana([code]).unicodeScalars {
                let i = Int(s.value) - 0x3041
                if kana.indices.contains(i) {
                    out += kana[i]
                } else if let symbol = symbols[s] {
                    out += symbol
                } else {
                    out.unicodeScalars.append(s)
                }
            }
        }
        return out
    }
}
