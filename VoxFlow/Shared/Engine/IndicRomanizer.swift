import Foundation

/// On-device transliteration engine that converts Gujarati (`gu-IN`) and Devanagari (`hi-IN`)
/// speech recognition output into natural Romanized **Gujlish** and **Hinglish**, while leaving
/// any mixed English words, numbers, URLs, and punctuation intact.
public struct IndicRomanizer: Sendable {

    // MARK: - Public API

    /// Converts Devanagari and Gujarati script spans into Romanized Hinglish / Gujlish.
    /// Non-Indic text (English words, numbers, symbols) passes through unchanged.
    public static func romanize(_ text: String, languageCode: String = "hi-Latn-IN") -> String {
        guard !text.isEmpty, containsIndicScript(text) else {
            return text
        }

        let preferGujlish = languageCode.lowercased().hasPrefix("gu")
        var output = ""
        output.reserveCapacity(text.count * 2)

        var index = text.startIndex
        while index < text.endIndex {
            let scalar = text[index].unicodeScalars.first!
            if isIndicLetterOrMark(scalar) {
                var end = text.index(after: index)
                while end < text.endIndex,
                      let nextScalar = text[end].unicodeScalars.first,
                      isIndicLetterOrMark(nextScalar) {
                    end = text.index(after: end)
                }
                let word = String(text[index..<end])
                output.append(transliterateWord(word, preferGujlish: preferGujlish))
                index = end
            } else if isIndicDigit(scalar) {
                output.append(mapIndicDigit(scalar))
                index = text.index(after: index)
            } else if scalar.value == 0x0964 || scalar.value == 0x0965 { // । or ॥
                output.append(".")
                index = text.index(after: index)
            } else {
                output.append(text[index])
                index = text.index(after: index)
            }
        }

        return output
    }

    public static func containsIndicScript(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x0900...0x097F).contains(scalar.value) || (0x0A80...0x0AFF).contains(scalar.value)
        }
    }

    // MARK: - Script Classification

    private static func isIndicLetterOrMark(_ scalar: UnicodeScalar) -> Bool {
        let v = scalar.value
        if (0x0900...0x0963).contains(v) || (0x0970...0x097F).contains(v) {
            return true
        }
        if (0x0A80...0x0AE5).contains(v) || (0x0AF0...0x0AFF).contains(v) {
            return true
        }
        return false
    }

    private static func isIndicDigit(_ scalar: UnicodeScalar) -> Bool {
        let v = scalar.value
        return (0x0966...0x096F).contains(v) || (0x0AE6...0x0AEF).contains(v)
    }

    private static func mapIndicDigit(_ scalar: UnicodeScalar) -> Character {
        let v = scalar.value
        let digit: UInt32
        if (0x0966...0x096F).contains(v) {
            digit = v - 0x0966
        } else {
            digit = v - 0x0AE6
        }
        return Character(UnicodeScalar(48 + digit)!)
    }

    // MARK: - Word Transliteration

    private static func transliterateWord(_ word: String, preferGujlish: Bool) -> String {
        let containsGujarati = word.unicodeScalars.contains { (0x0A80...0x0AFF).contains($0.value) }
        if containsGujarati {
            if let direct = gujaratiLexicon[word] {
                return direct
            }
            return transliteratePhonetic(word, isGujarati: true)
        }

        if let direct = hindiLexicon[word] {
            return direct
        }
        if preferGujlish, let gujFallback = gujaratiLexicon[word] {
            return gujFallback
        }
        return transliteratePhonetic(word, isGujarati: false)
    }

    /// Phonetic transliteration handling consonants, matras, virama/halant, nukta,
    /// common conjuncts, anusvara nasalization, and conversational word-final schwa deletion.
    private static func transliteratePhonetic(_ word: String, isGujarati: Bool) -> String {
        let scalars = Array(word.unicodeScalars)
        let offset: UInt32 = isGujarati ? 0x0180 : 0x0000 // Gujarati block is +0x0180 above Devanagari

        func baseValue(_ scalar: UnicodeScalar) -> UInt32 {
            let v = scalar.value
            if isGujarati && (0x0A80...0x0AFF).contains(v) {
                return v - offset
            }
            return v
        }

        func isConsonant(_ base: UInt32) -> Bool {
            (0x0915...0x0939).contains(base) || (0x0958...0x095F).contains(base)
        }

        func isVowelSign(_ base: UInt32) -> Bool {
            (0x093E...0x094C).contains(base) || base == 0x094E || base == 0x094F || base == 0x0962 || base == 0x0963
        }

        var result = ""
        var i = 0
        var consonantCount = 0
        for s in scalars where isConsonant(baseValue(s)) {
            consonantCount += 1
        }

        while i < scalars.count {
            let currBase = baseValue(scalars[i])

            // Special conjuncts: क्ष (0915+094D+0937), त्र (0924+094D+0930), ज्ञ (091C+094D+091E), श्र (0936+094D+0930)
            if i + 2 < scalars.count && baseValue(scalars[i + 1]) == 0x094D {
                let third = baseValue(scalars[i + 2])
                var conjunctRoman: String?
                if currBase == 0x0915 && third == 0x0937 { conjunctRoman = "ksh" }
                else if currBase == 0x0924 && third == 0x0930 { conjunctRoman = "tr" }
                else if currBase == 0x091C && third == 0x091E { conjunctRoman = "gy" }
                else if currBase == 0x0936 && third == 0x0930 { conjunctRoman = "shr" }

                if let roman = conjunctRoman {
                    result.append(roman)
                    i += 3
                    // Check trailing matra or virama after conjunct
                    if i < scalars.count {
                        let nextBase = baseValue(scalars[i])
                        if nextBase == 0x094D {
                            i += 1
                        } else if isVowelSign(nextBase) {
                            result.append(vowelSignMap[nextBase] ?? "")
                            i += 1
                        } else {
                            let isWordEnd = (i == scalars.count) || isTrailingModifierOnly(scalars, from: i, baseValue: baseValue)
                            if !isWordEnd || roman == "tr" {
                                result.append("a")
                            }
                        }
                    } else if consonantCount > 1 {
                        // Conjunct at end of word generally retains 'a' in speech (e.g. patra, mitra) or omits lightly
                        result.append("a")
                    }
                    continue
                }
            }

            // Independent vowels
            if let indepVowel = independentVowelMap[currBase] {
                result.append(indepVowel)
                i += 1
                continue
            }

            // Consonants (with optional nukta 0x093C)
            if isConsonant(currBase) {
                var romanConsonant = consonantMap[currBase] ?? ""
                i += 1

                // Nukta handling (Devanagari 0x093C / Gujarati 0x0ABC)
                if i < scalars.count && baseValue(scalars[i]) == 0x093C {
                    romanConsonant = nuktaConsonantOverride[currBase] ?? romanConsonant
                    i += 1
                }

                result.append(romanConsonant)

                if i < scalars.count {
                    let nextBase = baseValue(scalars[i])
                    if nextBase == 0x094D {
                        // Virama / Halant suppresses inherent vowel
                        i += 1
                        continue
                    } else if isVowelSign(nextBase) {
                        result.append(vowelSignMap[nextBase] ?? "")
                        i += 1
                        continue
                    }
                }

                // Inherent schwa ('a'): drop at end of multi-consonant words in casual Hinglish/Gujlish
                let atEndOrModifier = (i >= scalars.count) || isTrailingModifierOnly(scalars, from: i, baseValue: baseValue)
                if atEndOrModifier {
                    if consonantCount <= 1 {
                        result.append("a")
                    } else if currBase == 0x092F,
                              let prevScalar = i >= 2 ? Optional(baseValue(scalars[i - 2])) : nil,
                              prevScalar == 0x094D {
                        // Final '-ya' conjunct (e.g. "karya", "satya") keeps light 'a'
                        result.append("a")
                    }
                } else {
                    result.append("a")
                }
                continue
            }

            // Modifiers: Anusvara (0902), Chandrabindu (0901), Visarga (0903)
            if currBase == 0x0902 || currBase == 0x0901 {
                // Before labial consonant, prefer 'm'; otherwise 'n'
                if i + 1 < scalars.count && labialConsonants.contains(baseValue(scalars[i + 1])) {
                    result.append("m")
                } else {
                    result.append("n")
                }
                i += 1
                continue
            }

            if currBase == 0x0903 {
                result.append("h")
                i += 1
                continue
            }

            i += 1
        }

        return result.isEmpty ? word : result
    }

    private static func isTrailingModifierOnly(
        _ scalars: [UnicodeScalar],
        from index: Int,
        baseValue: (UnicodeScalar) -> UInt32
    ) -> Bool {
        for idx in index..<scalars.count {
            let b = baseValue(scalars[idx])
            if b != 0x0901 && b != 0x0902 && b != 0x0903 {
                return false
            }
        }
        return true
    }

    // MARK: - Phonetic Maps (Normalized to Devanagari Codepoints)

    private static let labialConsonants: Set<UInt32> = [0x092A, 0x092B, 0x092C, 0x092D, 0x092E]

    private static let independentVowelMap: [UInt32: String] = [
        0x0904: "a",
        0x0905: "a",
        0x0906: "aa",
        0x0907: "i",
        0x0908: "ee",
        0x0909: "u",
        0x090A: "oo",
        0x090B: "ri",
        0x090D: "e",
        0x090E: "e",
        0x090F: "e",
        0x0910: "ai",
        0x0911: "o",
        0x0912: "o",
        0x0913: "o",
        0x0914: "au"
    ]

    private static let vowelSignMap: [UInt32: String] = [
        0x093E: "a",
        0x093F: "i",
        0x0940: "ee",
        0x0941: "u",
        0x0942: "oo",
        0x0943: "ri",
        0x0945: "e",
        0x0946: "e",
        0x0947: "e",
        0x0948: "ai",
        0x0949: "o",
        0x094A: "o",
        0x094B: "o",
        0x094C: "au"
    ]

    private static let consonantMap: [UInt32: String] = [
        0x0915: "k",
        0x0916: "kh",
        0x0917: "g",
        0x0918: "gh",
        0x0919: "ng",
        0x091A: "ch",
        0x091B: "chh",
        0x091C: "j",
        0x091D: "jh",
        0x091E: "ny",
        0x091F: "t",
        0x0920: "th",
        0x0921: "d",
        0x0922: "dh",
        0x0923: "n",
        0x0924: "t",
        0x0925: "th",
        0x0926: "d",
        0x0927: "dh",
        0x0928: "n",
        0x0929: "n",
        0x092A: "p",
        0x092B: "ph",
        0x092C: "b",
        0x092D: "bh",
        0x092E: "m",
        0x092F: "y",
        0x0930: "r",
        0x0931: "r",
        0x0932: "l",
        0x0933: "l",
        0x0934: "l",
        0x0935: "v",
        0x0936: "sh",
        0x0937: "sh",
        0x0938: "s",
        0x0939: "h",
        0x0958: "q",
        0x0959: "kh",
        0x095A: "gh",
        0x095B: "z",
        0x095C: "d",
        0x095D: "dh",
        0x095E: "f",
        0x095F: "y"
    ]

    private static let nuktaConsonantOverride: [UInt32: String] = [
        0x0915: "q",
        0x0916: "kh",
        0x0917: "gh",
        0x091C: "z",
        0x0921: "d",
        0x0922: "dh",
        0x092B: "f"
    ]

    // MARK: - Curated Conversational Hinglish & Gujlish Lexicons

    private static let hindiLexicon: [String: String] = [
        "मैं": "main", "मेरा": "mera", "मेरी": "meri", "मेरे": "mere",
        "मुझे": "mujhe", "मुझको": "mujhko", "हम": "hum", "हमारा": "humara",
        "हमारी": "humari", "हमारे": "humare", "हमें": "humein",
        "तुम": "tum", "तुम्हारा": "tumhara", "तुम्हारी": "tumhari", "तुम्हें": "tumhe",
        "तू": "tu", "तेरा": "tera", "तेरी": "teri", "तुझे": "tujhe",
        "आप": "aap", "आपका": "aapka", "आपकी": "aapki", "आपके": "aapke", "आपको": "aapko",
        "वह": "woh", "वो": "woh", "यह": "yeh", "ये": "yeh", "वे": "woh",
        "उसका": "uska", "उसकी": "uski", "उसके": "uske", "उसको": "usko", "उसे": "use",
        "इसका": "iska", "इसकी": "iski", "इसके": "iske", "इसको": "isko", "इसे": "ise",
        "उनका": "unka", "उनकी": "unki", "उनके": "unke", "उनको": "unko", "उन्हें": "unhe",
        "हूँ": "hoon", "हूं": "hoon", "है": "hai", "हैं": "hain", "हो": "ho",
        "था": "tha", "थी": "thi", "थे": "the", "थीं": "theen",
        "होगा": "hoga", "होगी": "hogi", "होंगे": "honge",
        "में": "mein", "पर": "par", "पे": "pe", "से": "se", "को": "ko",
        "का": "ka", "की": "ki", "के": "ke", "ने": "ne", "तक": "tak",
        "और": "aur", "या": "ya", "लेकिन": "lekin", "मगर": "magar", "परंतु": "parantu",
        "अगर": "agar", "तो": "toh", "भी": "bhi", "ही": "hi", "कि": "ki",
        "क्योंकि": "kyunki", "इसलिए": "isliye", "जब": "jab", "तब": "tab",
        "नहीं": "nahi", "नही": "nahi", "ना": "na", "हाँ": "haan", "हां": "haan",
        "क्या": "kya", "क्यों": "kyun", "कैसे": "kaise", "कैसा": "kaisa", "कैसी": "kaisi",
        "कहाँ": "kahan", "कहां": "kahan", "कब": "kab", "कौन": "kaun", "किस": "kis",
        "कितना": "kitna", "कितनी": "kitni", "कितने": "kitne",
        "यहाँ": "yahan", "यहां": "yahan", "वहाँ": "wahan", "वहां": "wahan",
        "अभी": "abhi", "आज": "aaj", "कल": "kal", "परसों": "parson",
        "सुबह": "subah", "शाम": "shaam", "रात": "raat", "दिन": "din", "बजे": "baje",
        "थोड़ा": "thoda", "थोड़ी": "thodi", "थोड़े": "thode", "बहुत": "bahut", "ज्यादा": "zyada",
        "कम": "kam", "सब": "sab", "सभी": "sabhi", "कुछ": "kuch", "कोई": "koi",
        "अच्छा": "accha", "अच्छी": "acche", "अच्छे": "acche", "बढ़िया": "badhiya",
        "ठीक": "theek", "सही": "sahi", "गलत": "galat", "जरूरी": "zaroori",
        "भाई": "bhai", "यार": "yaar", "दोस्त": "dost", "सर": "sir",
        "घर": "ghar", "काम": "kaam", "बात": "baat", "नाम": "naam", "समय": "samay",
        "वक्त": "waqt", "पैसा": "paisa", "पैसे": "paise", "लोग": "log",
        "कर": "kar", "करो": "karo", "करना": "karna", "करनी": "karni", "करने": "karne",
        "करता": "karta", "करती": "karti", "करते": "karte", "किया": "kiya", "कीजिए": "kijiye",
        "जा": "ja", "जाओ": "jao", "जाना": "jana", "जाता": "jata", "जाती": "jati", "गया": "gaya", "गई": "gayi", "गए": "gaye",
        "आ": "aa", "आओ": "aao", "आना": "aana", "आता": "aata", "आया": "aaya", "आई": "aayi", "आए": "aaye",
        "रहा": "raha", "रही": "rahi", "रहे": "rahe",
        "बोल": "bol", "बोलो": "bolo", "बोलना": "bolna", "बताओ": "batao", "बता": "bata",
        "देख": "dekh", "देखो": "dekho", "सुन": "sun", "सुनो": "suno",
        "भेज": "bhej", "भेजो": "bhejo", "भेजना": "bhejna", "दे": "de", "दो": "do", "देना": "dena",
        "ले": "le", "लो": "lo", "लेना": "lena", "मिल": "mil", "मिलते": "milte",
        "चाहिए": "chahiye", "सकता": "sakta", "सकती": "sakti", "सकते": "sakte",
        "मतलब": "matlab", "समझे": "samjhe", "समझ": "samajh", "पता": "pata",
        "वाला": "wala", "वाली": "wali", "वाले": "wale", "पास": "paas", "साथ": "saath",
        "बाद": "baad", "पहले": "pehle", "लिए": "liye", "नया": "naya", "नई": "nayi",
        "मीटिंग": "meeting", "ऑफिस": "office", "फोन": "phone", "मैसेज": "message",
        "ईमेल": "email", "फाइल": "file", "व्हाट्सएप": "WhatsApp", "रिपोर्ट": "report",
        "वीडियो": "video", "कॉल": "call", "टाइम": "time", "प्रोजेक्ट": "project"
    ]

    private static let gujaratiLexicon: [String: String] = [
        "હું": "hu", "મારું": "maru", "મારો": "maro", "મારી": "mari", "મારા": "mara",
        "મારે": "mare", "મને": "mane", "અમે": "ame", "આપણે": "aapne", "અમારું": "amaru",
        "અમને": "amne", "તું": "tu", "તારું": "taru", "તારો": "taro", "તારી": "tari",
        "તારે": "tare", "તને": "tane", "તમે": "tame", "તમારું": "tamaru", "તમારો": "tamaro",
        "તમારી": "tamari", "તમારે": "tamare", "તમને": "tamne",
        "આ": "aa", "એ": "e", "તે": "te", "તેઓ": "teo", "એમનું": "emnu", "એમને": "emne",
        "છે": "che", "છું": "chu", "છો": "cho", "છીએ": "chiye",
        "હતું": "hatu", "હતો": "hato", "હતી": "hati", "હતા": "hata",
        "નથી": "nathi", "ના": "na", "નહિ": "nahi", "નહીં": "nahi", "હા": "ha",
        "કેમ": "kem", "શું": "shu", "ક્યારે": "kyare", "ક્યાં": "kya", "ક્યા": "kya",
        "કોણ": "kon", "કોને": "kone", "કેવી": "kevi", "કેવું": "kevu", "કેવો": "kevo",
        "કેટલા": "ketla", "કેટલું": "ketlu", "કેટલી": "ketli",
        "અહીં": "ahi", "અહિયાં": "ahiya", "ત્યાં": "tya", "ત્યારે": "tyare",
        "આજે": "aaje", "કાલે": "kale", "પરમદિવસે": "paramdivse", "અત્યારે": "atyare",
        "હવે": "have", "પછી": "pachi", "પહેલા": "pahela", "સવારે": "savare", "સાંજે": "sanje", "રાત્રે": "ratre",
        "અને": "ane", "પણ": "pan", "તો": "to", "જ": "j", "કે": "ke", "જો": "jo", "એટલે": "etle",
        "માં": "ma", "થી": "thi", "ને": "ne", "નું": "nu", "નો": "no", "ની": "ni", "ના": "na",
        "પર": "par", "સાથે": "sathe", "માટે": "mate", "પાસે": "pase", "સુધી": "sudhi",
        "ઘરે": "ghare", "ઘર": "ghar", "કામ": "kaam", "વાત": "vaat", "નામ": "naam",
        "સમય": "samay", "પૈસા": "paisa", "લોકો": "loko", "દિવસ": "divas", "વાગ્યે": "vagye",
        "મજા": "maja", "સારું": "saru", "સારો": "saro", "સારી": "sari", "બરાબર": "barabar",
        "ખૂબ": "khub", "બહુ": "bahu", "થોડું": "thodu", "બધું": "badhu", "કંઈ": "kai", "કોઈ": "koi",
        "ભાઈ": "bhai", "દોસ્ત": "dost", "યાર": "yaar", "સાહેબ": "saheb", "નમસ્તે": "namaste",
        "ચલો": "chalo", "ચાલો": "chalo", "કરો": "karo", "કરવું": "karvu", "કરું": "karu", "કર્યું": "karyu",
        "આવો": "aavo", "આવજો": "aavjo", "આવું": "aavu", "આવીશ": "aavish", "આવ્યું": "aavyu",
        "જાઓ": "jao", "જવું": "javu", "જાઉં": "jau", "જઈશ": "jaish", "ગયું": "gayu", "ગયો": "gayo", "ગઈ": "gayi",
        "મોકલો": "moklo", "મોકલજો": "mokaljo", "મોકલું": "moklu", "આપો": "aapo", "આપજો": "aapjo",
        "બોલો": "bolo", "કહો": "kaho", "કહેજો": "kahejo", "જોઈએ": "joiye", "થયું": "thayu", "થશે": "thase",
        "મળીએ": "maliye", "મળશે": "malse", "ખબર": "khabar", "સમજાયું": "samjayu", "નવું": "navu", "નવી": "navi",
        "મીટિંગ": "meeting", "ઓફિસ": "office", "ફોન": "phone", "મેસેજ": "message",
        "ઈમેલ": "email", "ઇમેઇલ": "email", "ફાઇલ": "file", "વોટ્સએપ": "WhatsApp",
        "રિપોર્ટ": "report", "વીડિયો": "video", "કોલ": "call", "ટાઇમ": "time", "પ્રોજેક્ટ": "project"
    ]
}
