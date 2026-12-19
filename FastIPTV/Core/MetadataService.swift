import Foundation
import zlib

/// Windows `metadata.py` karşılığı: Başlık temizleme, TMDB v3/v4 zenginleştirme ve resmi IMDb puan veri seti.
enum MetadataService {
    static let tmdbBase = "https://api.themoviedb.org/3"
    static let tmdbPosterBase = "https://image.tmdb.org/t/p/w342"
    static let tmdbBackdropBase = "https://image.tmdb.org/t/p/w780"
    static let imdbRatingsURL = URL(string: "https://datasets.imdbws.com/title.ratings.tsv.gz")!

    private static let prefixRegex = try! NSRegularExpression(
        pattern: "^\\s*(?:\\[[^\\]]{1,18}\\]|\\([A-Z]{2,5}\\)|(?:TR|EN|UK|US|DE|FR|AR|NL|RU|4K|UHD|FHD|HD|VIP|NETFLIX|DISNEY\\+?|PRIME|HBO|EXXEN|BLUTV|GAIN|MUBI|APPLE\\s*TV)(?:\\s*[\\|\\-:]\\s*))+",
        options: .caseInsensitive
    )
    private static let yearParensRegex = try! NSRegularExpression(pattern: "[\\(\\[]\\s*((?:19|20)\\d{2})\\s*[\\)\\]]")
    private static let yearEndRegex = try! NSRegularExpression(pattern: "(?:^|[\\s\\.\\-_])((?:19|20)\\d{2})(?:$|[\\s\\.\\-_])")
    private static let bracketRegex = try! NSRegularExpression(pattern: "\\[[^\\]]*\\]")
    private static let noiseRegex = try! NSRegularExpression(
        pattern: "\\b(4k|uhd|fhd|hd|sd|2160p|1080p|720p|480p|hevc|x265|x264|h264|h265|hdr10?|dv|bluray|blu-ray|bdrip|web-dl|webrip|hdtv|dvdrip|remux|extended|unrated|dual|multi|dublaj|dub|tr\\s*dublaj|turkce\\s*dublaj|türkçe\\s*dublaj|altyazi|altyazı|altyazili|altyazılı|tr\\s*alt|sub|subbed|turkce|türkçe|tr)\\b",
        options: .caseInsensitive
    )

    static func cleanMediaTitle(_ rawName: String, fallbackYear: String = "") -> (title: String, year: Int) {
        var text = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        var year = 0
        if !fallbackYear.isEmpty {
            let r = NSRange(fallbackYear.startIndex..<fallbackYear.endIndex, in: fallbackYear)
            if let m = yearEndRegex.firstMatch(in: fallbackYear, range: r),
               let gr = Range(m.range(at: 1), in: fallbackYear) {
                year = Int(fallbackYear[gr]) ?? 0
            }
        }

        text = replace(prefixRegex, in: text, with: "").trimmingCharacters(in: .whitespaces)

        let yrRange = NSRange(text.startIndex..<text.endIndex, in: text)
        if let m = yearParensRegex.firstMatch(in: text, range: yrRange),
           let gr = Range(m.range(at: 1), in: text) {
            if year == 0 { year = Int(text[gr]) ?? 0 }
            text = replace(yearParensRegex, in: text, with: " ")
        }

        text = replace(bracketRegex, in: text, with: " ")
        if text.filter({ $0 == "." }).count >= 2 && !text.contains(" ") {
            text = text.replacingOccurrences(of: ".", with: " ")
        }
        text = text.replacingOccurrences(of: "_", with: " ")
        text = replace(noiseRegex, in: text, with: " ")

        if year == 0 {
            let r = NSRange(text.startIndex..<text.endIndex, in: text)
            let matches = yearEndRegex.matches(in: text, range: r)
            if let last = matches.last, let gr = Range(last.range(at: 1), in: text), let fullRange = Range(last.range, in: text) {
                let candidate = String(text[..<fullRange.lowerBound]).trimmingCharacters(in: CharacterSet(charactersIn: " -|:"))
                if candidate.count >= 2 {
                    year = Int(text[gr]) ?? 0
                    text = candidate
                }
            }
        }

        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " |-:"))
        while text.contains("  ") { text = text.replacingOccurrences(of: "  ", with: " ") }
        return (text.isEmpty ? rawName.trimmingCharacters(in: .whitespaces) : text, year)
    }

    private static func replace(_ regex: NSRegularExpression, in text: String, with template: String) -> String {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }

    static func imdbURL(imdbId: String, title: String) -> URL? {
        if imdbId.hasPrefix("tt") {
            return URL(string: "https://www.imdb.com/title/\(imdbId)/")
        }
        let q = title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        return URL(string: "https://www.imdb.com/find/?q=\(q)")
    }

    static func letterboxdURL(imdbId: String, title: String) -> URL? {
        if imdbId.hasPrefix("tt") {
            return URL(string: "https://letterboxd.com/imdb/\(imdbId)/")
        }
        let q = title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        return URL(string: "https://letterboxd.com/search/\(q)/")
    }

    // MARK: - TMDB v3 / v4 Zenginleştirme

    static func enrichItemWithTMDB(item: MediaItem, apiKeyOrToken: String, db: CatalogDB) async -> MediaMeta? {
        let cred = apiKeyOrToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cred.isEmpty, item.kind == .movie || item.kind == .series else { return nil }
        let isBearer = cred.contains(".") && cred.count > 50
        let cleaned = cleanMediaTitle(item.name, fallbackYear: item.year)
        guard !cleaned.title.isEmpty else { return nil }

        let tmdbType = item.kind == .movie ? "movie" : "tv"
        var searchComps = URLComponents(string: "\(tmdbBase)/search/\(tmdbType)")!
        var qItems = [
            URLQueryItem(name: "query", value: cleaned.title),
            URLQueryItem(name: "language", value: "tr-TR"),
            URLQueryItem(name: "include_adult", value: "false"),
        ]
        if cleaned.year > 0 {
            qItems.append(URLQueryItem(name: item.kind == .movie ? "year" : "first_air_date_year", value: "\(cleaned.year)"))
        }
        if !isBearer { qItems.append(URLQueryItem(name: "api_key", value: cred)) }
        searchComps.queryItems = qItems

        guard let searchURL = searchComps.url,
              let searchDict = await fetchTMDBDict(url: searchURL, bearer: isBearer ? cred : nil),
              let results = searchDict["results"] as? [[String: Any]],
              let first = results.first,
              let tmdbId = first["id"] as? Int else {
            return nil
        }

        var detailComps = URLComponents(string: "\(tmdbBase)/\(tmdbType)/\(tmdbId)")!
        var dItems = [
            URLQueryItem(name: "language", value: "tr-TR"),
            URLQueryItem(name: "append_to_response", value: "credits,external_ids,recommendations"),
        ]
        if !isBearer { dItems.append(URLQueryItem(name: "api_key", value: cred)) }
        detailComps.queryItems = dItems

        guard let detailURL = detailComps.url,
              let d = await fetchTMDBDict(url: detailURL, bearer: isBearer ? cred : nil) else {
            return nil
        }

        let extIds = d["external_ids"] as? [String: Any] ?? [:]
        let imdbId = (d["imdb_id"] as? String) ?? (extIds["imdb_id"] as? String) ?? ""
        let genres = ((d["genres"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String }
        let credits = d["credits"] as? [String: Any] ?? [:]
        let crew = credits["crew"] as? [[String: Any]] ?? []
        var directors = crew.filter { ($0["job"] as? String) == "Director" }.compactMap { $0["name"] as? String }
        if directors.isEmpty, let creators = d["created_by"] as? [[String: Any]] {
            directors = creators.compactMap { $0["name"] as? String }
        }
        let cast = ((credits["cast"] as? [[String: Any]]) ?? []).prefix(8).compactMap { $0["name"] as? String }
        let colDict = d["belongs_to_collection"] as? [String: Any]
        let collectionName = (colDict?["name"] as? String) ?? ""
        let dateStr = (d["release_date"] as? String) ?? (d["first_air_date"] as? String) ?? ""
        let relYear = Int(dateStr.prefix(4)) ?? cleaned.year
        let runtime = (d["runtime"] as? Int) ?? ((d["episode_run_time"] as? [Int])?.first ?? 0)
        let posterPath = (d["poster_path"] as? String) ?? ""
        let backdropPath = (d["backdrop_path"] as? String) ?? ""

        var imdbR = 0.0
        var imdbV = 0
        if !imdbId.isEmpty, let localImdb = db.lookupImdbRating(imdbId: imdbId) {
            imdbR = localImdb.rating
            imdbV = localImdb.votes
        }

        let meta = MediaMeta(
            itemKey: item.itemKey,
            tmdbId: tmdbId,
            imdbId: imdbId,
            titleClean: (d["title"] as? String) ?? (d["name"] as? String) ?? cleaned.title,
            originalTitle: (d["original_title"] as? String) ?? (d["original_name"] as? String) ?? "",
            releaseYear: relYear,
            runtimeMin: runtime,
            tmdbRating: (d["vote_average"] as? Double) ?? 0,
            tmdbVotes: (d["vote_count"] as? Int) ?? 0,
            imdbRating: imdbR,
            imdbVotes: imdbV,
            genres: genres,
            directors: Array(directors.prefix(3)),
            cast: Array(cast),
            collectionName: collectionName,
            overview: (d["overview"] as? String) ?? "",
            posterURL: posterPath.isEmpty ? "" : "\(tmdbPosterBase)\(posterPath)",
            backdropURL: backdropPath.isEmpty ? "" : "\(tmdbBackdropBase)\(backdropPath)",
            originalLang: ((d["original_language"] as? String) ?? "").uppercased(),
            provider: "tmdb"
        )
        db.upsertMediaMeta(meta)
        return meta
    }

    private static func fetchTMDBDict(url: URL, bearer: String?) async -> [String: Any]? {
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let bearer = bearer {
            req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        }
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              http.statusCode == 200 else {
            return nil
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    // MARK: - Resmi IMDb Puan Veri Seti (~7MB gzip)

    static func downloadAndImportImdbRatings(
        db: CatalogDB,
        onProgress: @escaping @Sendable (String) -> Void
    ) async throws -> Int {
        onProgress("Resmi IMDb puan veri seti indiriliyor (~7 MB)...")
        var req = URLRequest(url: imdbRatingsURL)
        req.timeoutInterval = 90
        req.setValue("FastIPTV/1.0", forHTTPHeaderField: "User-Agent")
        let (gzData, _) = try await URLSession.shared.data(for: req)

        onProgress("IMDb veri seti açılıyor ve ayrıştırılıyor...")
        guard let rawData = gunzip(gzData) else { return 0 }
        let text = String(decoding: rawData, as: UTF8.self)

        var rows: [(String, Double, Int)] = []
        rows.reserveCapacity(500_000)
        var isFirst = true
        text.enumerateLines { line, _ in
            if isFirst {
                isFirst = false
                if line.hasPrefix("tconst") { return }
            }
            let parts = line.split(separator: "\t")
            guard parts.count >= 3,
                  parts[0].hasPrefix("tt"),
                  let rating = Double(parts[1]),
                  let votes = Int(parts[2]),
                  votes >= 200 else { return }
            rows.append((String(parts[0]), rating, votes))
        }

        onProgress("IMDb puanları SQLite veritabanına indeksleniyor (\(rows.count) kayıt)...")
        let count = db.bulkLoadImdbRatings(rows)
        db.setSetting("imdb_ratings_updated_at", value: "\(Int(Date().timeIntervalSince1970))")
        return count
    }

    /// Standart `zlib` ile GZIP açıcı (harici kütüphane gerektirmez).
    private static func gunzip(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        var stream = z_stream()
        var status = inflateInit2_(&stream, 16 + MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard status == Z_OK else { return nil }
        defer { inflateEnd(&stream) }

        var out = Data()
        let chunkSize = 65_536
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.bindMemory(to: Bytef.self).baseAddress else { return }
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(data.count)

            repeat {
                buffer.withUnsafeMutableBytes { outBuf in
                    stream.next_out = outBuf.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(chunkSize)
                    status = inflate(&stream, Z_NO_FLUSH)
                }
                let produced = chunkSize - Int(stream.avail_out)
                if produced > 0 {
                    out.append(buffer, count: produced)
                }
            } while status == Z_OK
        }
        return status == Z_STREAM_END ? out : nil
    }
}
