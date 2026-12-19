import Foundation

/// Windows `catalog_rules.py` ile birebir katalog temizlik, dil/altyazı tespiti,
/// Bayesian puanlama ve orijinal sürüm tekilleştirme kuralları.
enum CatalogRules {
    private static let nonLatinRegex = try! NSRegularExpression(
        pattern: "[\\u0370-\\u03FF\\u0400-\\u052F\\u0590-\\u077F\\u0900-\\u0E7F\\u10A0-\\u10FF\\u3040-\\u30FF\\u3400-\\u9FFF\\uAC00-\\uD7AF]"
    )

    private static let foreignCatRegex = try! NSRegularExpression(
        pattern: "(?:^|[\\s\\|\\[\\(\\-_:])(AR|ARB|ARAB|ARABIC|RU|RUS|RUSSIA|PL|POL|POLAND|AL|ALB|ALBANIA|RO|ROM|ROMANIA|GR|GRE|GREECE|IN|IND|INDIA|HINDI|BOLLYWOOD|PK|PAK|URDU|IR|IRAN|FARSI|PERSIAN|KU|KURD|KURDI|FR|FRA|FRANCE|FRENCH|DE|GER|GERMAN|DEUTSCH|IT|ITA|ITALY|ITALIAN|ES|ESP|SPAIN|SPANISH|LAT|LATINO|NL|NLD|DUTCH|BE|BEL|SE|SWE|NO|NOR|DK|DEN|FI|FIN|PT|POR|BR|BRA|BRAZIL|HU|HUN|BG|BUL|CZ|CZE|SK|SVK|HR|CRO|RS|SRB|MK|BA|BIH|EX[\\-\\s]?YU|AF|AFRICA|CN|CHN|CHINA|JP|JPN|KR|KOR|TH|VN|ID|MY|IL|HEB|ISRAEL|UA|UKR|KZ|AZ|GE|AM|XXX|ADULT|18\\+|FOR\\s+ADULTS)(?:$|[\\s\\|\\]\\)\\-_:])",
        options: .caseInsensitive
    )

    private static let keepCatRegex = try! NSRegularExpression(
        pattern: "(?:^|[\\s\\|\\[\\(\\-_:])(TR|TUR|TURK|TURKCE|TÜRKÇE|TURKEY|ULUSAL|YERLI|YERLİ|EN|ENG|UK|US|USA|ENGLISH|IMDB|4K|UHD|NETFLIX|DISNEY|HBO|APPLE|PRIME|BLUTV|EXXEN|GAIN|MUBI|SINEMA|SİNEMA|FILM|FİLM|DIZI|DİZİ|BELGESEL|COCUK|ÇOCUK|ANIME|ANIMASYON|ANİMASYON)(?:$|[\\s\\|\\]\\)\\-_:])",
        options: .caseInsensitive
    )

    private static let foreignTitleTagRegex = try! NSRegularExpression(
        pattern: "(?:^\\s*(?:\\[|\\()?(?:DE|GER|FR|FRA|IT|ITA|ES|ESP|NL|NLD|PL|POL|PT|POR|BR|BRA|RO|ROM|AL|ALB|GR|GRE|RU|RUS|AR|ARB|SE|SWE|NO|NOR|DK|DEN|FI|FIN|HU|HUN|CZ|SK|BG|HR|RS|IR|IN|PK|KU|UA)(?:\\]|\\))?\\s*[\\|\\-:\\]]|\\b(?:GERMAN|ALMANCA|FRENCH|FRANSIZCA|VOSTFR|TRUEFRENCH|ITALIAN|SPANISH|LATINO|DUTCH|POLISH|PORTUGUESE|ARABIC|RUSSIAN|SWEDISH|NORWEGIAN|HINDI|DUBBED\\s+DE)\\b)",
        options: .caseInsensitive
    )

    private static let multiAllowRegex = try! NSRegularExpression(
        pattern: "\\b(MULTI|DUAL|TR|EN|ENG)\\b",
        options: .caseInsensitive
    )

    private static let preferredOrigRegex = try! NSRegularExpression(
        pattern: "\\b(DUAL|MULTI|ORJ|ORJINAL|ORİJİNAL|ORIGINAL|ALTYAZI|ALTYAZILI|SUB|SUBBED|EN|ENG|ENGLISH)\\b",
        options: .caseInsensitive
    )

    private static let onlyDubRegex = try! NSRegularExpression(
        pattern: "\\b(DUBLAJ|DUB|TR\\s*DUB)\\b",
        options: .caseInsensitive
    )

    private static let quality4KRegex = try! NSRegularExpression(pattern: "\\b(4K|UHD|2160P)\\b", options: .caseInsensitive)
    private static let qualityHDRegex = try! NSRegularExpression(pattern: "\\b(1080P|FHD)\\b", options: .caseInsensitive)

    private static let explicitTrOrSubRegex = try! NSRegularExpression(
        pattern: "(?:^|[\\s\\|\\[\\(\\-_:/])(TR|TUR|TURK|TURKCE|TÜRKÇE|TURKISH|YERLI|YERLİ|ALTYAZI|ALTYAZILI|TR\\s*ALT|TR\\s*SUB|DUAL|MULTI|DUBLAJ|EXXEN|BLUTV|GAIN|TOD|TABII|TABİİ)(?:$|[\\s\\|\\]\\)\\-_:/])",
        options: .caseInsensitive
    )

    private static let turkishCatWordRegex = try! NSRegularExpression(
        pattern: "\\b(SINEMA|SİNEMA|FILM|FİLM|FILMLER|FİLMLER|FILMLERI|FİLMLERİ|DIZI|DİZİ|DIZILER|DİZİLER|DIZILERI|DİZİLERİ|YABANCI|VIZYON|VİZYON|KLASIK|KLASİK|OSCAR|BELGESEL|COCUK|ÇOCUK|ANIMASYON|ANİMASYON|AILE|AİLE|TARIH|TARİH|SAVAS|SAVAŞ|BILIM\\s*KURGU|BİLİM\\s*KURGU|AKSIYON|AKSİYON|KOMEDI|KOMEDİ|FANTASTIK|FANTASTİK|KORKU|GERILIM|GERİLİM|DRAM|SUC|SUÇ|MACERA|ROMANTIK|ROMANTİK|GIZEM|GİZEM|POLISIYE|POLİSİYE|BIYOGRAFI|BİYOGRAFİ|YENI\\s*EKLENEN|YENİ\\s*EKLENEN)\\b",
        options: .caseInsensitive
    )

    private static let foreignOnlyPoolRegex = try! NSRegularExpression(
        pattern: "(?:^|[\\s\\|\\[\\(\\-_:/])(EN|ENG|UK|US|USA|ENGLISH|DE|GER|FR|FRA|IT|ITA|ES|ESP|NL|PL|PT|BR|RU|AR|VOSTFR)(?:$|[\\s\\|\\]\\)\\-_:/])",
        options: .caseInsensitive
    )

    private static let trCharRegex = try! NSRegularExpression(pattern: "[çğıöşüÇĞİÖŞÜ]")

    private static let langPatterns: [(NSRegularExpression, String)] = [
        (try! NSRegularExpression(pattern: "(?:^|[\\s\\|\\[\\(\\-_:])(TR|TUR|TURK|TURKCE|TÜRKÇE)(?:$|[\\s\\|\\]\\)\\-_:])", options: .caseInsensitive), "TR"),
        (try! NSRegularExpression(pattern: "(?:^|[\\s\\|\\[\\(\\-_:])(EN|ENG|UK|US|USA)(?:$|[\\s\\|\\]\\)\\-_:])", options: .caseInsensitive), "EN"),
        (try! NSRegularExpression(pattern: "(?:^|[\\s\\|\\[\\(\\-_:])(DE|GER|DEUTSCH)(?:$|[\\s\\|\\]\\)\\-_:])", options: .caseInsensitive), "DE"),
        (try! NSRegularExpression(pattern: "(?:^|[\\s\\|\\[\\(\\-_:])(FR|FRA)(?:$|[\\s\\|\\]\\)\\-_:])", options: .caseInsensitive), "FR"),
        (try! NSRegularExpression(pattern: "(?:^|[\\s\\|\\[\\(\\-_:])(ES|ESP|LAT)(?:$|[\\s\\|\\]\\)\\-_:])", options: .caseInsensitive), "ES"),
        (try! NSRegularExpression(pattern: "(?:^|[\\s\\|\\[\\(\\-_:])(IT|ITA)(?:$|[\\s\\|\\]\\)\\-_:])", options: .caseInsensitive), "IT"),
        (try! NSRegularExpression(pattern: "(?:^|[\\s\\|\\[\\(\\-_:])(AR|ARB)(?:$|[\\s\\|\\]\\)\\-_:])", options: .caseInsensitive), "AR"),
        (try! NSRegularExpression(pattern: "(?:^|[\\s\\|\\[\\(\\-_:])(RU|RUS)(?:$|[\\s\\|\\]\\)\\-_:])", options: .caseInsensitive), "RU"),
        (try! NSRegularExpression(pattern: "(?:^|[\\s\\|\\[\\(\\-_:])(NL|NLD)(?:$|[\\s\\|\\]\\)\\-_:])", options: .caseInsensitive), "NL"),
    ]

    private static func matches(_ regex: NSRegularExpression, in text: String) -> Bool {
        guard !text.isEmpty else { return false }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, range: range) != nil
    }

    static func normalizeSearchText(_ text: String) -> String {
        guard !text.isEmpty else { return "" }
        let map: [Character: Character] = [
            "ç": "c", "ğ": "g", "ı": "i", "ö": "o", "ş": "s", "ü": "u",
            "Ç": "c", "Ğ": "g", "İ": "i", "I": "i", "Ö": "o", "Ş": "s", "Ü": "u",
            "Â": "a", "Î": "i", "Û": "u", "â": "a", "î": "i", "û": "u",
        ]
        var out = ""
        out.reserveCapacity(text.count)
        for ch in text {
            if let mapped = map[ch] {
                out.append(mapped)
            } else {
                out.append(ch.lowercased())
            }
        }
        return out
    }

    static func detectLanguageTag(name: String, categoryName: String = "") -> String {
        let combined = "\(categoryName) \(name)"
        for (regex, code) in langPatterns {
            if matches(regex, in: combined) {
                return code
            }
        }
        return ""
    }

    static func hasNonLatinScript(_ text: String) -> Bool {
        matches(nonLatinRegex, in: text)
    }

    static func isExcludedForeignCategory(_ catName: String) -> Bool {
        guard !catName.isEmpty else { return false }
        if hasNonLatinScript(catName) { return true }
        if matches(keepCatRegex, in: catName) { return false }
        return matches(foreignCatRegex, in: catName)
    }

    static func isForeignDubItem(name: String, categoryName: String = "") -> Bool {
        if hasNonLatinScript(name) { return true }
        if isExcludedForeignCategory(categoryName) { return true }
        if matches(foreignTitleTagRegex, in: name) && !matches(multiAllowRegex, in: name) {
            return true
        }
        return false
    }

    static func hasTurkishSupport(name: String, categoryName: String, languageTag: String, originalLang: String = "") -> Bool {
        let orig = originalLang.trimmingCharacters(in: .whitespaces).uppercased()
        if orig == "TR" || orig == "TUR" { return true }
        let combined = "\(categoryName) \(name)"
        if matches(explicitTrOrSubRegex, in: combined) { return true }
        if languageTag.uppercased() == "TR" { return true }
        if matches(foreignOnlyPoolRegex, in: combined) { return false }
        if matches(turkishCatWordRegex, in: categoryName) { return true }
        if matches(trCharRegex, in: categoryName) { return true }
        return false
    }

    static func computeReliableMetrics(
        imdbRating: Double,
        imdbVotes: Int,
        lbRating: Double,
        lbVotes: Int,
        tmdbRating: Double,
        tmdbVotes: Int
    ) -> (reliableRating: Double, reliableVotes: Int, bayesianScore: Double) {
        var bestR = 0.0
        var bestV = 0
        if imdbRating > 0 && imdbRating <= 10 && imdbVotes >= 200 {
            bestR = imdbRating
            bestV = imdbVotes
        }
        if lbRating > 0 && lbRating <= 5 && lbVotes >= 100 {
            let lb10 = lbRating * 2.0
            if bestV == 0 || lbVotes > bestV {
                bestR = bestR <= 0 ? lb10 : (bestR * 0.5 + lb10 * 0.5)
                bestV = max(bestV, lbVotes)
            }
        }
        if bestR <= 0 && tmdbRating > 0 && tmdbRating <= 10 && tmdbVotes >= 50 {
            bestR = tmdbRating
            bestV = tmdbVotes
        }
        guard bestR > 0 && bestV > 0 else { return (0, 0, 0) }
        let m = 10_000.0
        let c = 6.5
        let v = Double(bestV)
        let bayesian = (v / (v + m)) * bestR + (m / (v + m)) * c
        return ((bestR * 100).rounded() / 100, bestV, (bayesian * 10_000).rounded() / 10_000)
    }

    static func editionPriorityScore(_ item: MediaItem) -> Double {
        let combined = "\(item.categoryName) \(item.name)"
        let origTitle = normalizeSearchText(item.originalTitle).trimmingCharacters(in: .whitespaces)
        let rawNorm = normalizeSearchText(item.name).trimmingCharacters(in: .whitespaces)
        let origLang = item.originalLang.uppercased()

        var score = 0.0
        if isForeignDubItem(name: item.name, categoryName: item.categoryName) { score -= 60.0 }
        if item.hasTrSupport { score += 45.0 }
        if matches(preferredOrigRegex, in: combined) { score += 35.0 }
        if origTitle.count >= 3 && rawNorm.contains(origTitle) { score += 24.0 }
        if origLang == "TR" && (item.languageTag.uppercased() == "TR" || item.categoryName.lowercased().contains("tr")) {
            score += 22.0
        }
        if matches(quality4KRegex, in: combined) {
            score += 10.0
        } else if matches(qualityHDRegex, in: combined) {
            score += 5.0
        }
        if matches(onlyDubRegex, in: combined) && !matches(preferredOrigRegex, in: combined) {
            score -= 12.0
        }
        if item.isFavorite { score += 8.0 }
        if !item.backdropURL.isEmpty { score += 3.0 }
        return score
    }

    static func deduplicateDiscoveryItems(_ items: [MediaItem]) -> [MediaItem] {
        var bestByGroup: [String: (pos: Int, score: Double, item: MediaItem)] = [:]
        for (pos, it) in items.enumerated() {
            let gkey: String
            if !it.imdbId.isEmpty {
                gkey = "imdb:\(it.imdbId)"
            } else if it.tmdbId > 0 {
                gkey = "tmdb:\(it.tmdbId)"
            } else {
                let norm = normalizeSearchText(it.displayTitle)
                    .components(separatedBy: CharacterSet.alphanumerics.inverted)
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
                gkey = norm.isEmpty ? "id:\(it.itemKey)" : "t:\(norm):\(it.effectiveYear)"
            }
            let sc = editionPriorityScore(it)
            if let prev = bestByGroup[gkey] {
                if sc > prev.score {
                    bestByGroup[gkey] = (prev.pos, sc, it)
                }
            } else {
                bestByGroup[gkey] = (pos, sc, it)
            }
        }
        return bestByGroup.values.sorted { $0.pos < $1.pos }.map { $0.item }
    }
}
