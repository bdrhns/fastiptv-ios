import Foundation

enum XtreamError: LocalizedError {
    case invalidURL
    case invalidResponse
    case authFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Geçersiz sunucu adresi."
        case .invalidResponse: return "Sunucudan geçerli Xtream yanıtı alınamadı."
        case .authFailed(let msg): return msg
        }
    }
}

/// Windows `xtream.py` karşılığı: Paralel `async let` Xtream Codes API istemcisi.
final class XtreamClient {
    let serverURL: String
    let username: String
    let password: String

    private let session: URLSession

    init(serverURL: String, username: String, password: String) {
        self.serverURL = Self.normalizeServerURL(serverURL)
        self.username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        self.password = password
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 35
        cfg.timeoutIntervalForResource = 90
        cfg.httpAdditionalHeaders = [
            "User-Agent": "FastIPTV/1.0 (iOS; MobileVLCKit)",
            "Accept": "application/json, */*",
        ]
        self.session = URLSession(configuration: cfg)
    }

    static func normalizeServerURL(_ raw: String) -> String {
        var url = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return "" }
        if !url.lowercased().hasPrefix("http://") && !url.lowercased().hasPrefix("https://") {
            url = "http://" + url
        }
        for suffix in ["/player_api.php", "/get.php", "/panel_api.php"] {
            if url.lowercased().hasSuffix(suffix) {
                url = String(url.dropLast(suffix.count))
            }
        }
        while url.hasSuffix("/") { url.removeLast() }
        return url
    }

    static func buildLiveURL(serverURL: String, username: String, password: String, streamId: String, format: String = "ts") -> String {
        let base = normalizeServerURL(serverURL)
        let ext = format == "m3u8" ? "m3u8" : "ts"
        return "\(base)/live/\(username)/\(password)/\(streamId).\(ext)"
    }

    static func buildVODURL(serverURL: String, username: String, password: String, streamId: String, ext: String = "mp4") -> String {
        let base = normalizeServerURL(serverURL)
        let cleanExt = ext.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return "\(base)/movie/\(username)/\(password)/\(streamId).\(cleanExt.isEmpty ? "mp4" : cleanExt)"
    }

    static func buildEpisodeURL(serverURL: String, username: String, password: String, episodeId: String, ext: String = "mkv") -> String {
        let base = normalizeServerURL(serverURL)
        let cleanExt = ext.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return "\(base)/series/\(username)/\(password)/\(episodeId).\(cleanExt.isEmpty ? "mkv" : cleanExt)"
    }

    private func buildAPIURL(action: String? = nil, extra: [String: String] = [:]) -> URL? {
        guard var comps = URLComponents(string: "\(serverURL)/player_api.php") else { return nil }
        var items: [URLQueryItem] = [
            URLQueryItem(name: "username", value: username),
            URLQueryItem(name: "password", value: password),
        ]
        if let action = action {
            items.append(URLQueryItem(name: "action", value: action))
        }
        for (k, v) in extra {
            items.append(URLQueryItem(name: k, value: v))
        }
        comps.queryItems = items
        return comps.url
    }

    private func fetchJSON(action: String? = nil, extra: [String: String] = [:]) async throws -> Any {
        guard let url = buildAPIURL(action: action, extra: extra) else { throw XtreamError.invalidURL }
        let (data, resp) = try await session.data(from: url)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw XtreamError.invalidResponse
        }
        return try JSONSerialization.jsonObject(with: data, options: [])
    }

    func authenticate() async throws -> [String: Any] {
        let obj = try await fetchJSON()
        guard let dict = obj as? [String: Any] else { throw XtreamError.invalidResponse }
        let userInfo = dict["user_info"] as? [String: Any] ?? [:]
        if "\(userInfo["auth"] ?? 0)" == "0" {
            let msg = (userInfo["message"] as? String) ?? "Kullanıcı adı veya şifre hatalı."
            throw XtreamError.authFailed(msg)
        }
        return dict
    }

    func fetchFullCatalog(
        onProgress: @escaping @Sendable (String) -> Void
    ) async throws -> ([ContentKind: [RawCategoryInput]], [ContentKind: [RawItemInput]], String) {
        onProgress("Xtream sunucusu doğrulanıyor...")
        let authInfo = try await authenticate()

        onProgress("Canlı TV, Film ve Dizi listeleri paralel indiriliyor...")
        async let liveCatsRaw = (try? fetchJSON(action: "get_live_categories") as? [[String: Any]]) ?? []
        async let liveItemsRaw = (try? fetchJSON(action: "get_live_streams") as? [[String: Any]]) ?? []
        async let vodCatsRaw = (try? fetchJSON(action: "get_vod_categories") as? [[String: Any]]) ?? []
        async let vodItemsRaw = (try? fetchJSON(action: "get_vod_streams") as? [[String: Any]]) ?? []
        async let seriesCatsRaw = (try? fetchJSON(action: "get_series_categories") as? [[String: Any]]) ?? []
        async let seriesItemsRaw = (try? fetchJSON(action: "get_series") as? [[String: Any]]) ?? []

        let (lc, li, vc, vi, sc, si) = await (liveCatsRaw, liveItemsRaw, vodCatsRaw, vodItemsRaw, seriesCatsRaw, seriesItemsRaw)

        onProgress("Katalog yerel SQLite veritabanına indeksleniyor...")
        let cats: [ContentKind: [RawCategoryInput]] = [
            .live: parseCategories(lc),
            .movie: parseCategories(vc),
            .series: parseCategories(sc),
        ]
        let items: [ContentKind: [RawItemInput]] = [
            .live: parseLiveStreams(li),
            .movie: parseVODStreams(vi),
            .series: parseSeries(si),
        ]

        let userInfo = authInfo["user_info"] as? [String: Any] ?? [:]
        let metaDict: [String: String] = [
            "status": "\(userInfo["status"] ?? "")",
            "exp_date": "\(userInfo["exp_date"] ?? "")",
            "active_cons": "\(userInfo["active_cons"] ?? "")",
            "max_connections": "\(userInfo["max_connections"] ?? "")",
        ]
        let metaData = (try? JSONEncoder().encode(metaDict)) ?? Data()
        let metaJSON = String(data: metaData, encoding: .utf8) ?? "{}"

        return (cats, items, metaJSON)
    }

    func fetchSeriesEpisodes(sourceId: Int64, seriesId: String) async -> ([Episode], String) {
        guard let dict = try? await fetchJSON(action: "get_series_info", extra: ["series_id": seriesId]) as? [String: Any] else {
            return ([], "")
        }
        let info = dict["info"] as? [String: Any] ?? [:]
        let plot = "\(info["plot"] ?? "")"
        var episodes: [Episode] = []

        var seasonGroups: [(String, [[String: Any]])] = []
        if let epDict = dict["episodes"] as? [String: Any] {
            for (k, v) in epDict {
                if let list = v as? [[String: Any]] {
                    seasonGroups.append((k, list))
                }
            }
        } else if let epArr = dict["episodes"] as? [[[String: Any]]] {
            for (idx, list) in epArr.enumerated() {
                seasonGroups.append(("\(idx + 1)", list))
            }
        }

        for (sKey, list) in seasonGroups {
            let fallbackSeason = Int(sKey) ?? 1
            for (idx, ep) in list.enumerated() {
                let epId = strVal(ep["id"])
                guard !epId.isEmpty else { continue }
                let sNum = intVal(ep["season"], fallback: fallbackSeason)
                let eNum = intVal(ep["episode_num"], fallback: idx + 1)
                let epInfo = ep["info"] as? [String: Any] ?? [:]
                let dur = intVal(epInfo["duration_secs"], fallback: 0)
                let title = strVal(ep["title"]).isEmpty ? String(format: "S%02dE%02d", sNum, eNum) : strVal(ep["title"])
                episodes.append(Episode(
                    sourceId: sourceId,
                    seriesRemoteId: seriesId,
                    episodeRemoteId: epId,
                    seasonNum: sNum,
                    episodeNum: eNum,
                    title: title,
                    containerExt: strVal(ep["container_extension"]).isEmpty ? "mkv" : strVal(ep["container_extension"]),
                    durationSec: dur,
                    plot: strVal(epInfo["plot"]),
                    stillURL: strVal(epInfo["movie_image"]),
                    streamURL: ""
                ))
            }
        }
        episodes.sort { ($0.seasonNum, $0.episodeNum) < ($1.seasonNum, $1.episodeNum) }
        return (episodes, plot)
    }

    func fetchShortEPG(streamId: String, limit: Int = 4) async -> [EPGProgram] {
        guard !streamId.isEmpty,
              let dict = try? await fetchJSON(action: "get_short_epg", extra: ["stream_id": streamId, "limit": "\(limit)"]) as? [String: Any],
              let listings = dict["epg_listings"] as? [[String: Any]] else {
            return []
        }
        let nowTs = Date().timeIntervalSince1970
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"

        var out: [EPGProgram] = []
        for row in listings {
            let title = decodeBase64OrPlain(strVal(row["title"]))
            guard !title.isEmpty else { continue }
            let desc = decodeBase64OrPlain(strVal(row["description"]))
            let startTs = intVal(row["start_timestamp"], fallback: 0)
            let stopTs = intVal(row["stop_timestamp"], fallback: 0)
            if stopTs > 0 && Double(stopTs) < nowTs { continue }

            let startStr = startTs > 0 ? fmt.string(from: Date(timeIntervalSince1970: Double(startTs))) : ""
            let stopStr = stopTs > 0 ? fmt.string(from: Date(timeIntervalSince1970: Double(stopTs))) : ""
            var isNow = false
            var progress = 0.0
            if startTs > 0 && stopTs > startTs && Double(startTs) <= nowTs && nowTs <= Double(stopTs) {
                isNow = true
                progress = max(0, min(1, (nowTs - Double(startTs)) / Double(stopTs - startTs)))
            }
            out.append(EPGProgram(
                title: title,
                description: desc,
                startTs: startTs,
                stopTs: stopTs,
                startHHMM: startStr,
                stopHHMM: stopStr,
                isNow: isNow,
                progress: progress
            ))
        }
        return out
    }

    // MARK: - Parse Helpers

    private func parseCategories(_ raw: [[String: Any]]) -> [RawCategoryInput] {
        raw.compactMap { row in
            let cid = strVal(row["category_id"])
            guard !cid.isEmpty else { return nil }
            let name = strVal(row["category_name"])
            return RawCategoryInput(categoryId: cid, name: name.isEmpty ? "Genel" : name)
        }
    }

    private func parseLiveStreams(_ raw: [[String: Any]]) -> [RawItemInput] {
        raw.compactMap { row in
            let sid = strVal(row["stream_id"])
            guard !sid.isEmpty else { return nil }
            return RawItemInput(
                remoteId: sid,
                categoryId: strVal(row["category_id"]),
                name: strVal(row["name"]),
                streamURL: "",
                containerExt: "ts",
                logoURL: strVal(row["stream_icon"]),
                rating: "",
                year: "",
                plot: "",
                epgId: strVal(row["epg_channel_id"]),
                addedTs: Int64(intVal(row["added"], fallback: 0))
            )
        }
    }

    private func parseVODStreams(_ raw: [[String: Any]]) -> [RawItemInput] {
        raw.compactMap { row in
            let sid = strVal(row["stream_id"])
            guard !sid.isEmpty else { return nil }
            let ext = strVal(row["container_extension"])
            return RawItemInput(
                remoteId: sid,
                categoryId: strVal(row["category_id"]),
                name: strVal(row["name"]),
                streamURL: "",
                containerExt: ext.isEmpty ? "mp4" : ext,
                logoURL: strVal(row["stream_icon"]),
                rating: strVal(row["rating"]),
                year: strVal(row["year"]),
                plot: "",
                epgId: "",
                addedTs: Int64(intVal(row["added"], fallback: 0))
            )
        }
    }

    private func parseSeries(_ raw: [[String: Any]]) -> [RawItemInput] {
        raw.compactMap { row in
            let sid = strVal(row["series_id"])
            guard !sid.isEmpty else { return nil }
            return RawItemInput(
                remoteId: sid,
                categoryId: strVal(row["category_id"]),
                name: strVal(row["name"]),
                streamURL: "",
                containerExt: "",
                logoURL: strVal(row["cover"]),
                rating: strVal(row["rating"]),
                year: String(strVal(row["releaseDate"]).prefix(4)),
                plot: strVal(row["plot"]),
                epgId: "",
                addedTs: Int64(intVal(row["last_modified"], fallback: 0))
            )
        }
    }

    private func strVal(_ val: Any?) -> String {
        guard let v = val, !(v is NSNull) else { return "" }
        return "\(v)".trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func intVal(_ val: Any?, fallback: Int) -> Int {
        if let n = val as? Int { return n }
        if let d = val as? Double { return Int(d) }
        if let s = val as? String, let d = Double(s) { return Int(d) }
        return fallback
    }

    private func decodeBase64OrPlain(_ raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        if let data = Data(base64Encoded: raw),
           let decoded = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !decoded.isEmpty {
            return decoded
        }
        return raw
    }
}
