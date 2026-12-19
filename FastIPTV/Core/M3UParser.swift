import CryptoKit
import Foundation

/// Windows `m3u.py` karşılığı: Büyük M3U listelerini düşük bellekle tek geçişte ayrıştırır.
enum M3UParser {
    private static let attrRegex = try! NSRegularExpression(pattern: "([a-zA-Z0-9_-]+)=\"([^\"]*)\"")
    private static let seriesEpRegex = try! NSRegularExpression(pattern: "(.*?)\\s+[Ss](\\d{1,2})\\s*[Ee](\\d{1,3})\\b")
    private static let vodExts = [".mp4", ".mkv", ".avi", ".mov", ".m4v", ".webm"]

    static func stableId(_ text: String) -> String {
        let digest = Insecure.SHA1.hash(data: Data(text.utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    private static func classify(url: String, group: String, name: String) -> ContentKind {
        let lowURL = url.lowercased()
        let lowGroup = group.lowercased()
        let nameRange = NSRange(name.startIndex..<name.endIndex, in: name)
        if lowURL.contains("/series/") || seriesEpRegex.firstMatch(in: name, range: nameRange) != nil {
            return .series
        }
        let cleanURL = lowURL.components(separatedBy: "?").first ?? lowURL
        if lowURL.contains("/movie/") || vodExts.contains(where: { cleanURL.hasSuffix($0) }) {
            if lowGroup.contains("dizi") || lowGroup.contains("series") || lowGroup.contains("show") {
                return .series
            }
            return .movie
        }
        if lowGroup.contains("vod") || lowGroup.contains("film") || lowGroup.contains("movie") || lowGroup.contains("sinema") {
            return .movie
        }
        if lowGroup.contains("dizi") || lowGroup.contains("series") {
            return .series
        }
        return .live
    }

    static func downloadAndParse(
        urlString: String,
        sourceId: Int64,
        onProgress: @escaping @Sendable (String) -> Void
    ) async throws -> ([ContentKind: [RawCategoryInput]], [ContentKind: [RawItemInput]], [String: [Episode]]) {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw XtreamError.invalidURL
        }
        onProgress("M3U listesi indiriliyor...")
        var req = URLRequest(url: url)
        req.timeoutInterval = 90
        req.setValue("FastIPTV/1.0 (iOS; MobileVLCKit)", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        onProgress("M3U listesi ayrıştırılıyor...")
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return parse(text: text, sourceId: sourceId)
    }

    static func parse(
        text: String,
        sourceId: Int64
    ) -> ([ContentKind: [RawCategoryInput]], [ContentKind: [RawItemInput]], [String: [Episode]]) {
        var catsSeen: [ContentKind: [String: String]] = [.live: [:], .movie: [:], .series: [:]]
        var itemsByKind: [ContentKind: [RawItemInput]] = [.live: [], .movie: [], .series: []]
        var seriesSeen: Set<String> = []
        var episodesBySeries: [String: [Episode]] = [:]

        var pendingAttrs: [String: String] = [:]
        var pendingName = ""

        text.enumerateLines { rawLine, _ in
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { return }

            if line.hasPrefix("#EXTINF") {
                pendingAttrs = [:]
                if let commaIdx = line.lastIndex(of: ",") {
                    let header = String(line[..<commaIdx])
                    pendingName = String(line[line.index(after: commaIdx)...]).trimmingCharacters(in: .whitespaces)
                    let range = NSRange(header.startIndex..<header.endIndex, in: header)
                    for m in attrRegex.matches(in: header, range: range) {
                        if let kr = Range(m.range(at: 1), in: header),
                           let vr = Range(m.range(at: 2), in: header) {
                            pendingAttrs[header[kr].lowercased()] = String(header[vr])
                        }
                    }
                } else {
                    pendingName = ""
                }
                return
            }
            if line.hasPrefix("#") { return }

            let url = line
            let name = !pendingName.isEmpty ? pendingName : (pendingAttrs["tvg-name"] ?? (url.components(separatedBy: "/").last ?? "Kanal"))
            let group = pendingAttrs["group-title"]?.isEmpty == false ? pendingAttrs["group-title"]! : "Genel"
            let logo = pendingAttrs["tvg-logo"] ?? ""
            let epgId = pendingAttrs["tvg-id"] ?? ""
            pendingAttrs = [:]
            pendingName = ""

            let kind = classify(url: url, group: group, name: name)
            let catId = stableId("\(kind.rawValue):\(group)")
            if catsSeen[kind]?[catId] == nil {
                catsSeen[kind]?[catId] = group
            }

            let ext = (url.components(separatedBy: "?").first?.components(separatedBy: ".").last) ?? "ts"

            if kind == .series {
                var seriesTitle = name
                var seasonNum = 1
                var epNum = 1
                let nr = NSRange(name.startIndex..<name.endIndex, in: name)
                if let m = seriesEpRegex.firstMatch(in: name, range: nr),
                   let r1 = Range(m.range(at: 1), in: name),
                   let r2 = Range(m.range(at: 2), in: name),
                   let r3 = Range(m.range(at: 3), in: name) {
                    let cleaned = String(name[r1]).trimmingCharacters(in: CharacterSet(charactersIn: " -|:"))
                    if !cleaned.isEmpty { seriesTitle = cleaned }
                    seasonNum = Int(name[r2]) ?? 1
                    epNum = Int(name[r3]) ?? 1
                }
                let sId = stableId("series:\(group):\(seriesTitle.lowercased())")
                if !seriesSeen.contains(sId) {
                    seriesSeen.insert(sId)
                    itemsByKind[.series, default: []].append(RawItemInput(
                        remoteId: sId,
                        categoryId: catId,
                        name: seriesTitle,
                        streamURL: "",
                        containerExt: "",
                        logoURL: logo,
                        rating: "",
                        year: "",
                        plot: "",
                        epgId: "",
                        addedTs: 0
                    ))
                }
                episodesBySeries[sId, default: []].append(Episode(
                    sourceId: sourceId,
                    seriesRemoteId: sId,
                    episodeRemoteId: stableId(url),
                    seasonNum: seasonNum,
                    episodeNum: epNum,
                    title: name,
                    containerExt: ext,
                    durationSec: 0,
                    plot: "",
                    stillURL: logo,
                    streamURL: url
                ))
                return
            }

            itemsByKind[kind, default: []].append(RawItemInput(
                remoteId: stableId(url),
                categoryId: catId,
                name: name,
                streamURL: url,
                containerExt: ext,
                logoURL: logo,
                rating: "",
                year: "",
                plot: "",
                epgId: epgId,
                addedTs: 0
            ))
        }

        var categoriesByKind: [ContentKind: [RawCategoryInput]] = [:]
        for (kind, cmap) in catsSeen {
            categoriesByKind[kind] = cmap.map { RawCategoryInput(categoryId: $0.key, name: $0.value) }
        }
        return (categoriesByKind, itemsByKind, episodesBySeries)
    }
}
