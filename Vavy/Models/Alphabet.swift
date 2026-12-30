import Foundation

/// The 29 letters of chữ Quốc ngữ plus the common letter combinations, with an example word for each.
nonisolated enum VietnameseAlphabet {
    struct Letter: Identifiable, Hashable, Sendable {
        /// Lowercase spelling, e.g. "ă" or "ngh".
        var letter: String
        /// What the letter is called when spelling aloud.
        var name: String
        var isVowel: Bool
        /// How it sounds, for an English speaker.
        var sound: String
        var example: String
        var meaning: String

        var id: String { letter }
        var display: String { letter.count == 1 ? "\(letter.uppercased()) \(letter)" : letter }
    }

    static let letters: [Letter] = [
        .init(letter: "a", name: "a", isVowel: true, sound: "Open “a” as in father.", example: "cá", meaning: "fish"),
        .init(letter: "ă", name: "á", isVowel: true, sound: "A short, clipped “a”, like u in cut. Never ends a word.", example: "ăn", meaning: "to eat"),
        .init(letter: "â", name: "ớ", isVowel: true, sound: "Short “uh”, like a in about. Never ends a word.", example: "cần", meaning: "to need"),
        .init(letter: "b", name: "bê", isVowel: false, sound: "b, softer than in English.", example: "bà", meaning: "grandmother"),
        .init(letter: "c", name: "xê", isVowel: false, sound: "k without a puff of air, like k in skin. Written k before i, e, ê, y.", example: "cá", meaning: "fish"),
        .init(letter: "d", name: "dê", isVowel: false, sound: "z in the North, y in the South.", example: "da", meaning: "skin"),
        .init(letter: "đ", name: "đê", isVowel: false, sound: "d as in day.", example: "đi", meaning: "to go"),
        .init(letter: "e", name: "e", isVowel: true, sound: "Open “e” as in bed.", example: "em", meaning: "younger sibling, you"),
        .init(letter: "ê", name: "ê", isVowel: true, sound: "Closed “ay” as in say, without the glide.", example: "đêm", meaning: "night"),
        .init(letter: "g", name: "giê", isVowel: false, sound: "Hard g as in go. Written gh before i, e, ê.", example: "gà", meaning: "chicken"),
        .init(letter: "h", name: "hát", isVowel: false, sound: "h as in hat.", example: "hai", meaning: "two"),
        .init(letter: "i", name: "i ngắn", isVowel: true, sound: "“ee” as in see. Called short i.", example: "tim", meaning: "heart"),
        .init(letter: "k", name: "ca", isVowel: false, sound: "Same sound as c, used before i, e, ê, y.", example: "kem", meaning: "ice cream"),
        .init(letter: "l", name: "e-lờ", isVowel: false, sound: "l as in let.", example: "lá", meaning: "leaf"),
        .init(letter: "m", name: "em-mờ", isVowel: false, sound: "m as in me.", example: "mẹ", meaning: "mother"),
        .init(letter: "n", name: "en-nờ", isVowel: false, sound: "n as in no.", example: "nước", meaning: "water"),
        .init(letter: "o", name: "o", isVowel: true, sound: "Open “aw” as in law.", example: "có", meaning: "to have"),
        .init(letter: "ô", name: "ô", isVowel: true, sound: "Rounded “oh”, without the glide.", example: "cô", meaning: "aunt, teacher"),
        .init(letter: "ơ", name: "ơ", isVowel: true, sound: "“uh” as in fur, with no r.", example: "mơ", meaning: "to dream"),
        .init(letter: "p", name: "pê", isVowel: false, sound: "p. Mostly at the end of a syllable or in loanwords.", example: "pin", meaning: "battery"),
        .init(letter: "q", name: "quy", isVowel: false, sound: "Always qu: “kw” in the North, “w” in the South.", example: "quà", meaning: "gift"),
        .init(letter: "r", name: "e-rờ", isVowel: false, sound: "z in the North, a rolled or English r in the South.", example: "rau", meaning: "vegetables"),
        .init(letter: "s", name: "ét-xì", isVowel: false, sound: "s in the North; closer to sh in the South.", example: "sữa", meaning: "milk"),
        .init(letter: "t", name: "tê", isVowel: false, sound: "t without a puff of air, like t in stop.", example: "tôi", meaning: "I, me"),
        .init(letter: "u", name: "u", isVowel: true, sound: "“oo” as in food.", example: "bún", meaning: "rice noodles"),
        .init(letter: "ư", name: "ư", isVowel: true, sound: "“oo” with unrounded lips, as if smiling.", example: "thư", meaning: "letter, mail"),
        .init(letter: "v", name: "vê", isVowel: false, sound: "v in the North; often y in the South.", example: "về", meaning: "to go home"),
        .init(letter: "x", name: "ích-xì", isVowel: false, sound: "s as in see.", example: "xe", meaning: "vehicle"),
        .init(letter: "y", name: "i dài", isVowel: true, sound: "Same as i. Called long i.", example: "yêu", meaning: "to love"),
    ]

    static let combinations: [Letter] = [
        .init(letter: "ch", name: "chờ", isVowel: false, sound: "ch as in church, without a puff of air.", example: "chó", meaning: "dog"),
        .init(letter: "gh", name: "gờ kép", isVowel: false, sound: "Hard g, the spelling used before i, e, ê.", example: "ghế", meaning: "chair"),
        .init(letter: "gi", name: "gi", isVowel: false, sound: "z in the North, y in the South.", example: "gió", meaning: "wind"),
        .init(letter: "kh", name: "khờ", isVowel: false, sound: "Rough h from the throat, like ch in Bach.", example: "không", meaning: "no, not"),
        .init(letter: "ng", name: "ngờ", isVowel: false, sound: "ng as in sing, also at the start of a word.", example: "ngủ", meaning: "to sleep"),
        .init(letter: "ngh", name: "ngờ kép", isVowel: false, sound: "Same as ng, the spelling used before i, e, ê.", example: "nghe", meaning: "to listen"),
        .init(letter: "nh", name: "nhờ", isVowel: false, sound: "ny as in canyon.", example: "nhà", meaning: "house"),
        .init(letter: "ph", name: "phờ", isVowel: false, sound: "f as in fun.", example: "phở", meaning: "noodle soup"),
        .init(letter: "qu", name: "quờ", isVowel: false, sound: "“kw” in the North, “w” in the South.", example: "quá", meaning: "too, very"),
        .init(letter: "th", name: "thờ", isVowel: false, sound: "t with a puff of air, as in top. Never th as in the.", example: "thích", meaning: "to like"),
        .init(letter: "tr", name: "trờ", isVowel: false, sound: "Like ch in the North; a curled-tongue tr in the South.", example: "trà", meaning: "tea"),
    ]
}
