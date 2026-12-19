import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

struct RawCategoryInput {
    let categoryId: String
    let name: String
}

struct RawItemInput {
    let remoteId: String
    let categoryId: String
    let name: String
    let streamURL: String
    let containerExt: String
    let logoURL: String
    let rating: String
    let year: String
    let plot: String
    let epgId: String
    let addedTs: Int64
}

struct SyncResult {
    let liveCount: Int
    let movieCount: Int
    let seriesCount: Int
    let added: Int
    let updated: Int
    let removed: Int
}

/// WAL modlu, FTS5 tam metin aramalı yüksek hızlı yerel IPTV kataloğu (Windows `db.py` karşılığı).
final class CatalogDB {
    static let shared = CatalogDB()

    private let queue = DispatchQueue(label: "com.fastiptv.ios.db", qos: .userInitiated)
    private var db: OpaquePointer?

    init() {
        let fm = FileManager.default
        let baseDir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("FastIPTV", isDirectory: true)
        try? fm.createDirectory(at: baseDir, withIntermediateDirectories: true)
        let dbPath = baseDir.appendingPathComponent("catalog.db").path

        if sqlite3_open_v2(dbPath, &db, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK {
            exec("""
                PRAGMA busy_timeout = 15000;
                PRAGMA journal_mode = WAL;
                PRAGMA synchronous = NORMAL;
                PRAGMA temp_store = MEMORY;
                PRAGMA cache_size = -16000;
                PRAGMA foreign_keys = ON;
            """)
            initSchema()
        }
    }

    deinit {
        if let db = db {
            sqlite3_close(db)
        }
    }

    private func exec(_ sql: String) {
        guard let db = db else { return }
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    private func bindText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String) {
        sqlite3_bind_text(stmt, index, value, -1, SQLITE_TRANSIENT)
    }

    private func colText(_ stmt: OpaquePointer?, _ index: Int32) -> String {
        guard let ptr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: ptr)
    }

    private func initSchema() {
        exec("""
            CREATE TABLE IF NOT EXISTS sources (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                source_type TEXT NOT NULL CHECK(source_type IN ('xtream', 'm3u')),
                server_url TEXT NOT NULL,
                username TEXT DEFAULT '',
                password_key TEXT DEFAULT '',
                is_active INTEGER DEFAULT 1,
                last_sync_at REAL DEFAULT 0,
                meta_json TEXT DEFAULT '{}'
            );

            CREATE TABLE IF NOT EXISTS categories (
                source_id INTEGER NOT NULL,
                kind TEXT NOT NULL CHECK(kind IN ('live', 'movie', 'series')),
                category_id TEXT NOT NULL,
                name TEXT NOT NULL,
                sort_order INTEGER DEFAULT 0,
                is_hidden INTEGER DEFAULT 0,
                custom_group TEXT DEFAULT '',
                PRIMARY KEY (source_id, kind, category_id),
                FOREIGN KEY (source_id) REFERENCES sources(id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS items (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                source_id INTEGER NOT NULL,
                kind TEXT NOT NULL CHECK(kind IN ('live', 'movie', 'series')),
                remote_id TEXT NOT NULL,
                item_key TEXT DEFAULT '',
                category_id TEXT NOT NULL DEFAULT '',
                name TEXT NOT NULL,
                name_norm TEXT NOT NULL DEFAULT '',
                stream_url TEXT DEFAULT '',
                container_ext TEXT DEFAULT '',
                logo_url TEXT DEFAULT '',
                rating TEXT DEFAULT '',
                year TEXT DEFAULT '',
                language_tag TEXT DEFAULT '',
                has_tr_support INTEGER DEFAULT 0,
                is_foreign_dub INTEGER DEFAULT 0,
                plot TEXT DEFAULT '',
                epg_id TEXT DEFAULT '',
                added_ts INTEGER DEFAULT 0,
                sort_order INTEGER DEFAULT 0,
                UNIQUE (source_id, kind, remote_id),
                FOREIGN KEY (source_id) REFERENCES sources(id) ON DELETE CASCADE
            );

            CREATE INDEX IF NOT EXISTS idx_items_lookup ON items(source_id, kind, category_id, sort_order);
            CREATE INDEX IF NOT EXISTS idx_items_item_key ON items(item_key);
            CREATE INDEX IF NOT EXISTS idx_items_discovery ON items(kind, is_foreign_dub, has_tr_support, added_ts DESC);

            CREATE VIRTUAL TABLE IF NOT EXISTS items_fts USING fts5(
                name_norm,
                category_norm,
                language_tag,
                tokenize = 'unicode61'
            );

            CREATE TABLE IF NOT EXISTS episodes (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                source_id INTEGER NOT NULL,
                series_remote_id TEXT NOT NULL,
                episode_remote_id TEXT NOT NULL,
                season_num INTEGER NOT NULL,
                episode_num INTEGER NOT NULL,
                title TEXT NOT NULL,
                container_ext TEXT DEFAULT 'mkv',
                duration_sec INTEGER DEFAULT 0,
                plot TEXT DEFAULT '',
                still_url TEXT DEFAULT '',
                stream_url TEXT DEFAULT '',
                UNIQUE (source_id, series_remote_id, episode_remote_id),
                FOREIGN KEY (source_id) REFERENCES sources(id) ON DELETE CASCADE
            );

            CREATE INDEX IF NOT EXISTS idx_episodes_series ON episodes(source_id, series_remote_id, season_num, episode_num);

            CREATE TABLE IF NOT EXISTS favorites (
                item_key TEXT PRIMARY KEY,
                created_at REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS watchlist (
                item_key TEXT PRIMARY KEY,
                created_at REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS watch_history (
                content_key TEXT PRIMARY KEY,
                source_id INTEGER NOT NULL,
                kind TEXT NOT NULL CHECK(kind IN ('live', 'movie', 'episode')),
                item_remote_id TEXT NOT NULL,
                episode_remote_id TEXT DEFAULT '',
                season_num INTEGER DEFAULT 0,
                episode_num INTEGER DEFAULT 0,
                title TEXT NOT NULL,
                subtitle_text TEXT DEFAULT '',
                logo_url TEXT DEFAULT '',
                position_sec REAL DEFAULT 0,
                duration_sec REAL DEFAULT 0,
                audio_aid INTEGER DEFAULT 0,
                sub_sid INTEGER DEFAULT 0,
                updated_at REAL NOT NULL
            );

            CREATE INDEX IF NOT EXISTS idx_history_updated ON watch_history(updated_at DESC);

            CREATE TABLE IF NOT EXISTS settings (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS media_meta (
                item_key TEXT PRIMARY KEY,
                tmdb_id INTEGER DEFAULT 0,
                imdb_id TEXT DEFAULT '',
                title_clean TEXT DEFAULT '',
                original_title TEXT DEFAULT '',
                release_year INTEGER DEFAULT 0,
                runtime_min INTEGER DEFAULT 0,
                tmdb_rating REAL DEFAULT 0,
                tmdb_votes INTEGER DEFAULT 0,
                imdb_rating REAL DEFAULT 0,
                imdb_votes INTEGER DEFAULT 0,
                lb_rating REAL DEFAULT 0,
                lb_votes INTEGER DEFAULT 0,
                lb_url TEXT DEFAULT '',
                reliable_rating REAL DEFAULT 0,
                reliable_votes INTEGER DEFAULT 0,
                bayesian_score REAL DEFAULT 0,
                genres_json TEXT DEFAULT '[]',
                directors_json TEXT DEFAULT '[]',
                cast_json TEXT DEFAULT '[]',
                collection_name TEXT DEFAULT '',
                overview TEXT DEFAULT '',
                poster_url TEXT DEFAULT '',
                backdrop_url TEXT DEFAULT '',
                original_lang TEXT DEFAULT '',
                similar_tmdb_ids_json TEXT DEFAULT '[]',
                provider TEXT DEFAULT '',
                updated_at REAL DEFAULT 0
            );

            CREATE INDEX IF NOT EXISTS idx_media_meta_bayesian ON media_meta(bayesian_score DESC, reliable_votes DESC);
            CREATE INDEX IF NOT EXISTS idx_media_meta_imdb ON media_meta(imdb_id);

            CREATE TABLE IF NOT EXISTS imdb_ratings (
                imdb_id TEXT PRIMARY KEY,
                rating REAL NOT NULL,
                votes INTEGER NOT NULL
            );
        """)
    }

    // MARK: - Ayarlar

    func getSetting(_ key: String, default defaultValue: String = "") -> String {
        queue.sync {
            guard let db = db else { return defaultValue }
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            if sqlite3_prepare_v2(db, "SELECT value FROM settings WHERE key = ?", -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, key)
                if sqlite3_step(stmt) == SQLITE_ROW {
                    return colText(stmt, 0)
                }
            }
            return defaultValue
        }
    }

    func setSetting(_ key: String, value: String) {
        queue.sync {
            guard let db = db else { return }
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            let sql = "INSERT INTO settings(key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value"
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, key)
                bindText(stmt, 2, value)
                sqlite3_step(stmt)
            }
        }
    }

    // MARK: - Kaynaklar (Keychain şifre korumalı)

    func addSource(name: String, type: SourceType, serverURL: String, username: String = "", password: String = "") -> Int64 {
        queue.sync {
            guard let db = db else { return -1 }
            let pwKey = "src_pw_\(UUID().uuidString)"
            if !password.isEmpty {
                KeychainHelper.save(password, account: pwKey)
            }
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            let sql = "INSERT INTO sources(name, source_type, server_url, username, password_key) VALUES (?, ?, ?, ?, ?)"
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, name.trimmingCharacters(in: .whitespaces).isEmpty ? "IPTV Kaynağı" : name.trimmingCharacters(in: .whitespaces))
                bindText(stmt, 2, type.rawValue)
                bindText(stmt, 3, serverURL.trimmingCharacters(in: .whitespaces))
                bindText(stmt, 4, username.trimmingCharacters(in: .whitespaces))
                bindText(stmt, 5, pwKey)
                sqlite3_step(stmt)
            }
            return sqlite3_last_insert_rowid(db)
        }
    }

    func deleteSource(id: Int64) {
        queue.sync {
            guard let db = db else { return }
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT password_key FROM sources WHERE id = ?", -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_int64(stmt, 1, id)
                if sqlite3_step(stmt) == SQLITE_ROW {
                    let key = colText(stmt, 0)
                    if !key.isEmpty { KeychainHelper.delete(account: key) }
                }
            }
            sqlite3_finalize(stmt)

            var delStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM sources WHERE id = ?", -1, &delStmt, nil) == SQLITE_OK {
                sqlite3_bind_int64(delStmt, 1, id)
                sqlite3_step(delStmt)
            }
            sqlite3_finalize(delStmt)
            rebuildFTSInternal()
        }
    }

    func listSources() -> [IPTVSource] {
        queue.sync {
            guard let db = db else { return [] }
            var out: [IPTVSource] = []
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            let sql = "SELECT id, name, source_type, server_url, username, password_key, is_active, last_sync_at, meta_json FROM sources ORDER BY id ASC"
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let pwKey = colText(stmt, 5)
                    let pw = pwKey.isEmpty ? "" : (KeychainHelper.load(account: pwKey) ?? "")
                    out.append(IPTVSource(
                        id: sqlite3_column_int64(stmt, 0),
                        name: colText(stmt, 1),
                        sourceType: SourceType(rawValue: colText(stmt, 2)) ?? .xtream,
                        serverURL: colText(stmt, 3),
                        username: colText(stmt, 4),
                        password: pw,
                        isActive: sqlite3_column_int(stmt, 6) != 0,
                        lastSyncAt: sqlite3_column_double(stmt, 7),
                        metaJSON: colText(stmt, 8)
                    ))
                }
            }
            return out
        }
    }

    func getSource(id: Int64) -> IPTVSource? {
        listSources().first(where: { $0.id == id })
    }

    // MARK: - Toplu Hızlı Senkronizasyon

    func replaceSourceCatalog(
        sourceId: Int64,
        categoriesByKind: [ContentKind: [RawCategoryInput]],
        itemsByKind: [ContentKind: [RawItemInput]],
        metaJSON: String? = nil
    ) -> SyncResult {
        queue.sync {
            guard let db = db else {
                return SyncResult(liveCount: 0, movieCount: 0, seriesCount: 0, added: 0, updated: 0, removed: 0)
            }
            exec("BEGIN IMMEDIATE")

            // Mevcut gizli kategori ayarlarını koru
            var preservedHidden: [String: Int] = [:]
            var pStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT kind, category_id, is_hidden FROM categories WHERE source_id = ?", -1, &pStmt, nil) == SQLITE_OK {
                sqlite3_bind_int64(pStmt, 1, sourceId)
                while sqlite3_step(pStmt) == SQLITE_ROW {
                    let k = "\(colText(pStmt, 0)):\(colText(pStmt, 1))"
                    preservedHidden[k] = Int(sqlite3_column_int(pStmt, 2))
                }
            }
            sqlite3_finalize(pStmt)

            var delCatStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM categories WHERE source_id = ?", -1, &delCatStmt, nil) == SQLITE_OK {
                sqlite3_bind_int64(delCatStmt, 1, sourceId)
                sqlite3_step(delCatStmt)
            }
            sqlite3_finalize(delCatStmt)

            var catNameMap: [String: String] = [:]
            var insCatStmt: OpaquePointer?
            if sqlite3_prepare_v2(
                db,
                "INSERT OR REPLACE INTO categories(source_id, kind, category_id, name, sort_order, is_hidden, custom_group) VALUES (?, ?, ?, ?, ?, ?, '')",
                -1, &insCatStmt, nil
            ) == SQLITE_OK {
                for (kind, cats) in categoriesByKind {
                    for (idx, cat) in cats.enumerated() {
                        let key = "\(kind.rawValue):\(cat.categoryId)"
                        let hidden = preservedHidden[key] ?? 0
                        let cname = cat.name.trimmingCharacters(in: .whitespaces).isEmpty ? "Genel" : cat.name.trimmingCharacters(in: .whitespaces)
                        catNameMap[key] = cname
                        sqlite3_reset(insCatStmt)
                        sqlite3_bind_int64(insCatStmt, 1, sourceId)
                        bindText(insCatStmt, 2, kind.rawValue)
                        bindText(insCatStmt, 3, cat.categoryId)
                        bindText(insCatStmt, 4, cname)
                        sqlite3_bind_int(insCatStmt, 5, Int32(idx))
                        sqlite3_bind_int(insCatStmt, 6, Int32(hidden))
                        sqlite3_step(insCatStmt)
                    }
                }
            }
            sqlite3_finalize(insCatStmt)

            // Eski öğeleri temizle ve topluca ekle (media_meta, favorites, watchlist item_key ile korunur!)
            var delItemStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM items WHERE source_id = ?", -1, &delItemStmt, nil) == SQLITE_OK {
                sqlite3_bind_int64(delItemStmt, 1, sourceId)
                sqlite3_step(delItemStmt)
            }
            sqlite3_finalize(delItemStmt)

            var liveCount = 0
            var movieCount = 0
            var seriesCount = 0
            var insItemStmt: OpaquePointer?
            let insSQL = """
                INSERT OR IGNORE INTO items (
                    source_id, kind, remote_id, item_key, category_id, name, name_norm,
                    stream_url, container_ext, logo_url, rating, year,
                    language_tag, has_tr_support, is_foreign_dub, plot, epg_id, added_ts, sort_order
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """
            if sqlite3_prepare_v2(db, insSQL, -1, &insItemStmt, nil) == SQLITE_OK {
                for (kind, items) in itemsByKind {
                    for (idx, it) in items.enumerated() {
                        let name = it.name.trimmingCharacters(in: .whitespaces)
                        guard !it.remoteId.isEmpty, !name.isEmpty else { continue }
                        switch kind {
                        case .live: liveCount += 1
                        case .movie: movieCount += 1
                        case .series: seriesCount += 1
                        }
                        let cname = catNameMap["\(kind.rawValue):\(it.categoryId)"] ?? ""
                        let lang = CatalogRules.detectLanguageTag(name: name, categoryName: cname)
                        let ikey = makeItemKey(sourceId: sourceId, kind: kind, remoteId: it.remoteId)
                        let trOk = CatalogRules.hasTurkishSupport(name: name, categoryName: cname, languageTag: lang) ? 1 : 0
                        let fDub = (CatalogRules.isForeignDubItem(name: name, categoryName: cname) || CatalogRules.hasNonLatinScript(name)) ? 1 : 0

                        sqlite3_reset(insItemStmt)
                        sqlite3_bind_int64(insItemStmt, 1, sourceId)
                        bindText(insItemStmt, 2, kind.rawValue)
                        bindText(insItemStmt, 3, it.remoteId)
                        bindText(insItemStmt, 4, ikey)
                        bindText(insItemStmt, 5, it.categoryId)
                        bindText(insItemStmt, 6, name)
                        bindText(insItemStmt, 7, CatalogRules.normalizeSearchText(name))
                        bindText(insItemStmt, 8, it.streamURL)
                        bindText(insItemStmt, 9, it.containerExt)
                        bindText(insItemStmt, 10, it.logoURL)
                        bindText(insItemStmt, 11, it.rating)
                        bindText(insItemStmt, 12, it.year)
                        bindText(insItemStmt, 13, lang)
                        sqlite3_bind_int(insItemStmt, 14, Int32(trOk))
                        sqlite3_bind_int(insItemStmt, 15, Int32(fDub))
                        bindText(insItemStmt, 16, it.plot)
                        bindText(insItemStmt, 17, it.epgId)
                        sqlite3_bind_int64(insItemStmt, 18, it.addedTs)
                        sqlite3_bind_int(insItemStmt, 19, Int32(idx))
                        sqlite3_step(insItemStmt)
                    }
                }
            }
            sqlite3_finalize(insItemStmt)

            rebuildFTSInternal()

            var updSrc: OpaquePointer?
            if let metaJSON = metaJSON {
                if sqlite3_prepare_v2(db, "UPDATE sources SET last_sync_at = ?, meta_json = ? WHERE id = ?", -1, &updSrc, nil) == SQLITE_OK {
                    sqlite3_bind_double(updSrc, 1, Date().timeIntervalSince1970)
                    bindText(updSrc, 2, metaJSON)
                    sqlite3_bind_int64(updSrc, 3, sourceId)
                    sqlite3_step(updSrc)
                }
            } else {
                if sqlite3_prepare_v2(db, "UPDATE sources SET last_sync_at = ? WHERE id = ?", -1, &updSrc, nil) == SQLITE_OK {
                    sqlite3_bind_double(updSrc, 1, Date().timeIntervalSince1970)
                    sqlite3_bind_int64(updSrc, 2, sourceId)
                    sqlite3_step(updSrc)
                }
            }
            sqlite3_finalize(updSrc)
            exec("COMMIT")

            return SyncResult(
                liveCount: liveCount,
                movieCount: movieCount,
                seriesCount: seriesCount,
                added: liveCount + movieCount + seriesCount,
                updated: 0,
                removed: 0
            )
        }
    }

    private func rebuildFTSInternal() {
        exec("DELETE FROM items_fts")
        exec("""
            INSERT INTO items_fts(rowid, name_norm, category_norm, language_tag)
            SELECT i.id, i.name_norm, COALESCE(c.name, ''), i.language_tag
            FROM items i
            LEFT JOIN categories c
                ON c.source_id = i.source_id AND c.kind = i.kind AND c.category_id = i.category_id
        """)
    }

    // MARK: - Kategoriler

    func getCategories(kind: ContentKind, includeHidden: Bool = false) -> [Category] {
        queue.sync {
            guard let db = db else { return [] }
            var out: [Category] = []
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            let hiddenClause = includeHidden ? "" : "AND c.is_hidden = 0"
            let sql = """
                SELECT c.source_id, c.kind, c.category_id, c.name, c.sort_order, c.is_hidden, c.custom_group, COUNT(i.id)
                FROM categories c
                LEFT JOIN items i ON i.source_id = c.source_id AND i.kind = c.kind AND i.category_id = c.category_id
                WHERE c.kind = ? \(hiddenClause)
                GROUP BY c.source_id, c.kind, c.category_id
                ORDER BY c.sort_order ASC, c.name ASC
            """
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, kind.rawValue)
                while sqlite3_step(stmt) == SQLITE_ROW {
                    out.append(Category(
                        sourceId: sqlite3_column_int64(stmt, 0),
                        kind: ContentKind(rawValue: colText(stmt, 1)) ?? kind,
                        categoryId: colText(stmt, 2),
                        name: colText(stmt, 3),
                        sortOrder: Int(sqlite3_column_int(stmt, 4)),
                        isHidden: sqlite3_column_int(stmt, 5) != 0,
                        customGroup: colText(stmt, 6),
                        itemCount: Int(sqlite3_column_int(stmt, 7))
                    ))
                }
            }
            return out
        }
    }

    func setCategoryHidden(sourceId: Int64, kind: ContentKind, categoryId: String, hidden: Bool) {
        queue.sync {
            guard let db = db else { return }
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            if sqlite3_prepare_v2(
                db,
                "UPDATE categories SET is_hidden = ? WHERE source_id = ? AND kind = ? AND category_id = ?",
                -1, &stmt, nil
            ) == SQLITE_OK {
                sqlite3_bind_int(stmt, 1, hidden ? 1 : 0)
                sqlite3_bind_int64(stmt, 2, sourceId)
                bindText(stmt, 3, kind.rawValue)
                bindText(stmt, 4, categoryId)
                sqlite3_step(stmt)
            }
        }
    }

    func applyOnlyTurkishCategoriesFilter(kind: ContentKind) {
        let all = getCategories(kind: kind, includeHidden: true)
        queue.sync {
            guard let db = db else { return }
            exec("BEGIN IMMEDIATE")
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(
                db,
                "UPDATE categories SET is_hidden = ? WHERE source_id = ? AND kind = ? AND category_id = ?",
                -1, &stmt, nil
            ) == SQLITE_OK {
                for cat in all {
                    let isTR = CatalogRules.detectLanguageTag(name: cat.name) == "TR"
                        || CatalogRules.hasTurkishSupport(name: "", categoryName: cat.name, languageTag: "")
                    sqlite3_reset(stmt)
                    sqlite3_bind_int(stmt, 1, isTR ? 0 : 1)
                    sqlite3_bind_int64(stmt, 2, cat.sourceId)
                    bindText(stmt, 3, kind.rawValue)
                    bindText(stmt, 4, cat.categoryId)
                    sqlite3_step(stmt)
                }
            }
            sqlite3_finalize(stmt)
            exec("COMMIT")
        }
    }

    func showAllCategories(kind: ContentKind) {
        queue.sync {
            guard let db = db else { return }
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            if sqlite3_prepare_v2(db, "UPDATE categories SET is_hidden = 0 WHERE kind = ?", -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, kind.rawValue)
                sqlite3_step(stmt)
            }
        }
    }

    // MARK: - Öğe Okuma Yardımcıları

    private let baseSelectSQL = """
        SELECT
            i.id, i.source_id, i.kind, i.remote_id, i.item_key, i.category_id,
            COALESCE(c.name, ''), i.name, i.stream_url, i.container_ext, i.logo_url,
            i.rating, i.year, i.language_tag, i.has_tr_support, i.is_foreign_dub,
            i.plot, i.epg_id, i.added_ts,
            CASE WHEN f.item_key IS NOT NULL THEN 1 ELSE 0 END,
            CASE WHEN w.item_key IS NOT NULL THEN 1 ELSE 0 END,
            COALESCE(m.tmdb_id, 0), COALESCE(m.imdb_id, ''), COALESCE(m.title_clean, ''),
            COALESCE(m.original_title, ''), COALESCE(m.release_year, 0), COALESCE(m.runtime_min, 0),
            COALESCE(m.tmdb_rating, 0), COALESCE(m.tmdb_votes, 0),
            COALESCE(m.imdb_rating, 0), COALESCE(m.imdb_votes, 0),
            COALESCE(m.lb_rating, 0), COALESCE(m.lb_votes, 0),
            COALESCE(m.reliable_rating, 0), COALESCE(m.reliable_votes, 0), COALESCE(m.bayesian_score, 0),
            COALESCE(m.genres_json, '[]'), COALESCE(m.directors_json, '[]'), COALESCE(m.cast_json, '[]'),
            COALESCE(m.collection_name, ''), COALESCE(m.overview, ''), COALESCE(m.poster_url, ''),
            COALESCE(m.backdrop_url, ''), COALESCE(m.original_lang, '')
        FROM items i
        LEFT JOIN categories c ON c.source_id = i.source_id AND c.kind = i.kind AND c.category_id = i.category_id
        LEFT JOIN favorites f ON f.item_key = i.item_key
        LEFT JOIN watchlist w ON w.item_key = i.item_key
        LEFT JOIN media_meta m ON m.item_key = i.item_key
    """

    private func decodeStringArray(_ json: String) -> [String] {
        guard let data = json.data(using: .utf8),
              let arr = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return arr
    }

    private func rowToMediaItem(_ stmt: OpaquePointer?) -> MediaItem {
        MediaItem(
            dbId: sqlite3_column_int64(stmt, 0),
            sourceId: sqlite3_column_int64(stmt, 1),
            kind: ContentKind(rawValue: colText(stmt, 2)) ?? .live,
            remoteId: colText(stmt, 3),
            itemKey: colText(stmt, 4),
            categoryId: colText(stmt, 5),
            categoryName: colText(stmt, 6),
            name: colText(stmt, 7),
            streamURL: colText(stmt, 8),
            containerExt: colText(stmt, 9),
            logoURL: colText(stmt, 10),
            rating: colText(stmt, 11),
            year: colText(stmt, 12),
            languageTag: colText(stmt, 13),
            hasTrSupport: sqlite3_column_int(stmt, 14) != 0,
            isForeignDub: sqlite3_column_int(stmt, 15) != 0,
            plot: colText(stmt, 16),
            epgId: colText(stmt, 17),
            addedTs: sqlite3_column_int64(stmt, 18),
            isFavorite: sqlite3_column_int(stmt, 19) != 0,
            isWatchlist: sqlite3_column_int(stmt, 20) != 0,
            tmdbId: Int(sqlite3_column_int(stmt, 21)),
            imdbId: colText(stmt, 22),
            titleClean: colText(stmt, 23),
            originalTitle: colText(stmt, 24),
            releaseYear: Int(sqlite3_column_int(stmt, 25)),
            runtimeMin: Int(sqlite3_column_int(stmt, 26)),
            tmdbRating: sqlite3_column_double(stmt, 27),
            tmdbVotes: Int(sqlite3_column_int(stmt, 28)),
            imdbRating: sqlite3_column_double(stmt, 29),
            imdbVotes: Int(sqlite3_column_int(stmt, 30)),
            lbRating: sqlite3_column_double(stmt, 31),
            lbVotes: Int(sqlite3_column_int(stmt, 32)),
            reliableRating: sqlite3_column_double(stmt, 33),
            reliableVotes: Int(sqlite3_column_int(stmt, 34)),
            bayesianScore: sqlite3_column_double(stmt, 35),
            genres: decodeStringArray(colText(stmt, 36)),
            directors: decodeStringArray(colText(stmt, 37)),
            cast: decodeStringArray(colText(stmt, 38)),
            collectionName: colText(stmt, 39),
            overview: colText(stmt, 40),
            posterURL: colText(stmt, 41),
            backdropURL: colText(stmt, 42),
            originalLang: colText(stmt, 43)
        )
    }

    // MARK: - Canlı TV & FTS5 Arama Sorguları

    func queryLiveItems(
        categoryId: String? = nil,
        search: String = "",
        favoritesOnly: Bool = false,
        limit: Int = 500
    ) -> [MediaItem] {
        queue.sync {
            guard let db = db else { return [] }
            let q = CatalogRules.normalizeSearchText(search).trimmingCharacters(in: .whitespaces)
            var clauses: [String] = ["i.kind = 'live'", "COALESCE(c.is_hidden, 0) = 0"]
            var params: [String] = []
            var joinFTS = ""

            if !q.isEmpty {
                let tokens = q.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { "\($0)*" }
                if !tokens.isEmpty {
                    joinFTS = "JOIN items_fts ON items_fts.rowid = i.id"
                    clauses.append("items_fts MATCH ?")
                    params.append(tokens.joined(separator: " "))
                }
            }
            if let catId = categoryId, !catId.isEmpty {
                clauses.append("i.category_id = ?")
                params.append(catId)
            }
            if favoritesOnly {
                clauses.append("f.item_key IS NOT NULL")
            }

            let sql = """
                \(baseSelectSQL)
                \(joinFTS)
                WHERE \(clauses.joined(separator: " AND "))
                ORDER BY i.sort_order ASC, i.name ASC
                LIMIT \(limit)
            """
            var out: [MediaItem] = []
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                for (i, p) in params.enumerated() {
                    bindText(stmt, Int32(i + 1), p)
                }
                while sqlite3_step(stmt) == SQLITE_ROW {
                    out.append(rowToMediaItem(stmt))
                }
            }
            return out
        }
    }

    func queryDiscoveryItems(
        kind: ContentKind,
        search: String = "",
        categoryId: String? = nil,
        genre: String? = nil,
        director: String? = nil,
        collection: String? = nil,
        minRating: Double = 0,
        minVotes: Int = 0,
        sortBy: DiscoverySort = .rating,
        favoritesOnly: Bool = false,
        watchlistOnly: Bool = false,
        limit: Int = 180
    ) -> [MediaItem] {
        queue.sync {
            guard let db = db else { return [] }
            let q = CatalogRules.normalizeSearchText(search).trimmingCharacters(in: .whitespaces)
            var clauses: [String] = [
                "i.kind = ?",
                "COALESCE(c.is_hidden, 0) = 0",
                "i.is_foreign_dub = 0",
            ]
            var params: [String] = [kind.rawValue]
            var joinFTS = ""

            if !q.isEmpty {
                let tokens = q.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { "\($0)*" }
                if !tokens.isEmpty {
                    joinFTS = "JOIN items_fts ON items_fts.rowid = i.id"
                    clauses.append("items_fts MATCH ?")
                    params.append(tokens.joined(separator: " "))
                }
            }
            if let catId = categoryId, !catId.isEmpty {
                clauses.append("i.category_id = ?")
                params.append(catId)
            }
            if let genre = genre, !genre.isEmpty {
                clauses.append("COALESCE(m.genres_json, '') LIKE ?")
                params.append("%\"\(genre)\"%")
            }
            if let director = director, !director.isEmpty {
                clauses.append("COALESCE(m.directors_json, '') LIKE ?")
                params.append("%\"\(director)\"%")
            }
            if let collection = collection, !collection.isEmpty {
                clauses.append("COALESCE(m.collection_name, '') = ?")
                params.append(collection)
            }
            if minRating > 0 {
                clauses.append("COALESCE(m.reliable_rating, 0) >= \(minRating)")
            }
            if minVotes > 0 {
                clauses.append("COALESCE(m.reliable_votes, 0) >= \(minVotes)")
            }
            if favoritesOnly {
                clauses.append("f.item_key IS NOT NULL")
            }
            if watchlistOnly {
                clauses.append("w.item_key IS NOT NULL")
            }

            let orderSQL: String
            switch sortBy {
            case .rating:
                orderSQL = "COALESCE(m.bayesian_score, 0) DESC, i.has_tr_support DESC, i.added_ts DESC"
            case .added:
                orderSQL = "i.added_ts DESC, i.id DESC"
            case .year:
                orderSQL = "COALESCE(m.release_year, CAST(substr(i.year,1,4) AS INTEGER), 0) DESC, COALESCE(m.bayesian_score, 0) DESC"
            case .name:
                orderSQL = "i.name_norm ASC"
            }

            let sql = """
                \(baseSelectSQL)
                \(joinFTS)
                WHERE \(clauses.joined(separator: " AND "))
                ORDER BY \(orderSQL)
                LIMIT \(limit * 2)
            """
            var out: [MediaItem] = []
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                for (i, p) in params.enumerated() {
                    bindText(stmt, Int32(i + 1), p)
                }
                while sqlite3_step(stmt) == SQLITE_ROW {
                    out.append(rowToMediaItem(stmt))
                }
            }
            let deduped = CatalogRules.deduplicateDiscoveryItems(out)
            return Array(deduped.prefix(limit))
        }
    }

    func getItem(itemKey: String) -> MediaItem? {
        queue.sync {
            guard let db = db else { return nil }
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            let sql = "\(baseSelectSQL) WHERE i.item_key = ? LIMIT 1"
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, itemKey)
                if sqlite3_step(stmt) == SQLITE_ROW {
                    return rowToMediaItem(stmt)
                }
            }
            return nil
        }
    }

    func getItem(sourceId: Int64, kind: ContentKind, remoteId: String) -> MediaItem? {
        getItem(itemKey: makeItemKey(sourceId: sourceId, kind: kind, remoteId: remoteId))
    }

    // MARK: - Bölümler (Diziler)

    func saveEpisodes(sourceId: Int64, seriesRemoteId: String, episodes: [Episode]) {
        queue.sync {
            guard let db = db else { return }
            exec("BEGIN IMMEDIATE")
            var delStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM episodes WHERE source_id = ? AND series_remote_id = ?", -1, &delStmt, nil) == SQLITE_OK {
                sqlite3_bind_int64(delStmt, 1, sourceId)
                bindText(delStmt, 2, seriesRemoteId)
                sqlite3_step(delStmt)
            }
            sqlite3_finalize(delStmt)

            var insStmt: OpaquePointer?
            let sql = """
                INSERT OR REPLACE INTO episodes(
                    source_id, series_remote_id, episode_remote_id, season_num, episode_num,
                    title, container_ext, duration_sec, plot, still_url, stream_url
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """
            if sqlite3_prepare_v2(db, sql, -1, &insStmt, nil) == SQLITE_OK {
                for ep in episodes {
                    sqlite3_reset(insStmt)
                    sqlite3_bind_int64(insStmt, 1, sourceId)
                    bindText(insStmt, 2, seriesRemoteId)
                    bindText(insStmt, 3, ep.episodeRemoteId)
                    sqlite3_bind_int(insStmt, 4, Int32(ep.seasonNum))
                    sqlite3_bind_int(insStmt, 5, Int32(ep.episodeNum))
                    bindText(insStmt, 6, ep.title)
                    bindText(insStmt, 7, ep.containerExt)
                    sqlite3_bind_int(insStmt, 8, Int32(ep.durationSec))
                    bindText(insStmt, 9, ep.plot)
                    bindText(insStmt, 10, ep.stillURL)
                    bindText(insStmt, 11, ep.streamURL)
                    sqlite3_step(insStmt)
                }
            }
            sqlite3_finalize(insStmt)
            exec("COMMIT")
        }
    }

    func getEpisodes(sourceId: Int64, seriesRemoteId: String) -> [Episode] {
        queue.sync {
            guard let db = db else { return [] }
            var out: [Episode] = []
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            let sql = """
                SELECT episode_remote_id, season_num, episode_num, title, container_ext, duration_sec, plot, still_url, stream_url
                FROM episodes WHERE source_id = ? AND series_remote_id = ?
                ORDER BY season_num ASC, episode_num ASC
            """
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_int64(stmt, 1, sourceId)
                bindText(stmt, 2, seriesRemoteId)
                while sqlite3_step(stmt) == SQLITE_ROW {
                    out.append(Episode(
                        sourceId: sourceId,
                        seriesRemoteId: seriesRemoteId,
                        episodeRemoteId: colText(stmt, 0),
                        seasonNum: Int(sqlite3_column_int(stmt, 1)),
                        episodeNum: Int(sqlite3_column_int(stmt, 2)),
                        title: colText(stmt, 3),
                        containerExt: colText(stmt, 4),
                        durationSec: Int(sqlite3_column_int(stmt, 5)),
                        plot: colText(stmt, 6),
                        stillURL: colText(stmt, 7),
                        streamURL: colText(stmt, 8)
                    ))
                }
            }
            return out
        }
    }

    // MARK: - Favoriler & İzleme Listesi (Watchlist)

    @discardableResult
    func toggleFavorite(itemKey: String) -> Bool {
        queue.sync {
            guard let db = db else { return false }
            var chk: OpaquePointer?
            var exists = false
            if sqlite3_prepare_v2(db, "SELECT 1 FROM favorites WHERE item_key = ?", -1, &chk, nil) == SQLITE_OK {
                bindText(chk, 1, itemKey)
                exists = (sqlite3_step(chk) == SQLITE_ROW)
            }
            sqlite3_finalize(chk)

            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            if exists {
                if sqlite3_prepare_v2(db, "DELETE FROM favorites WHERE item_key = ?", -1, &stmt, nil) == SQLITE_OK {
                    bindText(stmt, 1, itemKey)
                    sqlite3_step(stmt)
                }
                return false
            } else {
                if sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO favorites(item_key, created_at) VALUES (?, ?)", -1, &stmt, nil) == SQLITE_OK {
                    bindText(stmt, 1, itemKey)
                    sqlite3_bind_double(stmt, 2, Date().timeIntervalSince1970)
                    sqlite3_step(stmt)
                }
                return true
            }
        }
    }

    @discardableResult
    func toggleWatchlist(itemKey: String) -> Bool {
        queue.sync {
            guard let db = db else { return false }
            var chk: OpaquePointer?
            var exists = false
            if sqlite3_prepare_v2(db, "SELECT 1 FROM watchlist WHERE item_key = ?", -1, &chk, nil) == SQLITE_OK {
                bindText(chk, 1, itemKey)
                exists = (sqlite3_step(chk) == SQLITE_ROW)
            }
            sqlite3_finalize(chk)

            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            if exists {
                if sqlite3_prepare_v2(db, "DELETE FROM watchlist WHERE item_key = ?", -1, &stmt, nil) == SQLITE_OK {
                    bindText(stmt, 1, itemKey)
                    sqlite3_step(stmt)
                }
                return false
            } else {
                if sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO watchlist(item_key, created_at) VALUES (?, ?)", -1, &stmt, nil) == SQLITE_OK {
                    bindText(stmt, 1, itemKey)
                    sqlite3_bind_double(stmt, 2, Date().timeIntervalSince1970)
                    sqlite3_step(stmt)
                }
                return true
            }
        }
    }

    // MARK: - İzleme Geçmişi (Kaldığın Yerden Devam Et & Parça Hatırlama)

    func saveWatchProgress(
        sourceId: Int64,
        kind: String,
        itemRemoteId: String,
        episodeRemoteId: String = "",
        seasonNum: Int = 0,
        episodeNum: Int = 0,
        title: String,
        subtitleText: String = "",
        logoURL: String = "",
        positionSec: Double,
        durationSec: Double,
        audioAid: Int? = nil,
        subSid: Int? = nil
    ) {
        let ckey = makeContentKey(sourceId: sourceId, kind: kind, itemRemoteId: itemRemoteId, episodeRemoteId: episodeRemoteId)
        queue.sync {
            guard let db = db else { return }
            var oldAudio = 0
            var oldSub = 0
            var qStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT audio_aid, sub_sid FROM watch_history WHERE content_key = ?", -1, &qStmt, nil) == SQLITE_OK {
                bindText(qStmt, 1, ckey)
                if sqlite3_step(qStmt) == SQLITE_ROW {
                    oldAudio = Int(sqlite3_column_int(qStmt, 0))
                    oldSub = Int(sqlite3_column_int(qStmt, 1))
                }
            }
            sqlite3_finalize(qStmt)

            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            let sql = """
                INSERT OR REPLACE INTO watch_history(
                    content_key, source_id, kind, item_remote_id, episode_remote_id,
                    season_num, episode_num, title, subtitle_text, logo_url,
                    position_sec, duration_sec, audio_aid, sub_sid, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, ckey)
                sqlite3_bind_int64(stmt, 2, sourceId)
                bindText(stmt, 3, kind)
                bindText(stmt, 4, itemRemoteId)
                bindText(stmt, 5, episodeRemoteId)
                sqlite3_bind_int(stmt, 6, Int32(seasonNum))
                sqlite3_bind_int(stmt, 7, Int32(episodeNum))
                bindText(stmt, 8, title)
                bindText(stmt, 9, subtitleText)
                bindText(stmt, 10, logoURL)
                sqlite3_bind_double(stmt, 11, positionSec)
                sqlite3_bind_double(stmt, 12, durationSec)
                sqlite3_bind_int(stmt, 13, Int32(audioAid ?? oldAudio))
                sqlite3_bind_int(stmt, 14, Int32(subSid ?? oldSub))
                sqlite3_bind_double(stmt, 15, Date().timeIntervalSince1970)
                sqlite3_step(stmt)
            }
        }
    }

    func getWatchEntry(contentKey: String) -> WatchHistoryEntry? {
        queue.sync {
            guard let db = db else { return nil }
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            let sql = """
                SELECT content_key, source_id, kind, item_remote_id, episode_remote_id,
                       season_num, episode_num, title, subtitle_text, logo_url,
                       position_sec, duration_sec, audio_aid, sub_sid, updated_at
                FROM watch_history WHERE content_key = ? LIMIT 1
            """
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, contentKey)
                if sqlite3_step(stmt) == SQLITE_ROW {
                    return rowToWatchEntry(stmt)
                }
            }
            return nil
        }
    }

    func getContinueWatching(limit: Int = 24) -> [WatchHistoryEntry] {
        queue.sync {
            guard let db = db else { return [] }
            var out: [WatchHistoryEntry] = []
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            let sql = """
                SELECT content_key, source_id, kind, item_remote_id, episode_remote_id,
                       season_num, episode_num, title, subtitle_text, logo_url,
                       position_sec, duration_sec, audio_aid, sub_sid, updated_at
                FROM watch_history
                WHERE (kind = 'live') OR (position_sec >= 5 AND (duration_sec <= 0 OR position_sec < duration_sec * 0.96))
                ORDER BY updated_at DESC
                LIMIT ?
            """
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_int(stmt, 1, Int32(limit))
                while sqlite3_step(stmt) == SQLITE_ROW {
                    out.append(rowToWatchEntry(stmt))
                }
            }
            return out
        }
    }

    func removeWatchHistory(contentKey: String) {
        queue.sync {
            guard let db = db else { return }
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            if sqlite3_prepare_v2(db, "DELETE FROM watch_history WHERE content_key = ?", -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, contentKey)
                sqlite3_step(stmt)
            }
        }
    }

    private func rowToWatchEntry(_ stmt: OpaquePointer?) -> WatchHistoryEntry {
        WatchHistoryEntry(
            contentKey: colText(stmt, 0),
            sourceId: sqlite3_column_int64(stmt, 1),
            kind: colText(stmt, 2),
            itemRemoteId: colText(stmt, 3),
            episodeRemoteId: colText(stmt, 4),
            seasonNum: Int(sqlite3_column_int(stmt, 5)),
            episodeNum: Int(sqlite3_column_int(stmt, 6)),
            title: colText(stmt, 7),
            subtitleText: colText(stmt, 8),
            logoURL: colText(stmt, 9),
            positionSec: sqlite3_column_double(stmt, 10),
            durationSec: sqlite3_column_double(stmt, 11),
            audioAid: Int(sqlite3_column_int(stmt, 12)),
            subSid: Int(sqlite3_column_int(stmt, 13)),
            updatedAt: sqlite3_column_double(stmt, 14)
        )
    }

    // MARK: - Media Meta & IMDb Ratings

    func upsertMediaMeta(_ meta: MediaMeta) {
        let metrics = CatalogRules.computeReliableMetrics(
            imdbRating: meta.imdbRating,
            imdbVotes: meta.imdbVotes,
            lbRating: meta.lbRating,
            lbVotes: meta.lbVotes,
            tmdbRating: meta.tmdbRating,
            tmdbVotes: meta.tmdbVotes
        )
        let genresJSON = (try? String(data: JSONEncoder().encode(meta.genres), encoding: .utf8)) ?? "[]"
        let directorsJSON = (try? String(data: JSONEncoder().encode(meta.directors), encoding: .utf8)) ?? "[]"
        let castJSON = (try? String(data: JSONEncoder().encode(meta.cast), encoding: .utf8)) ?? "[]"
        let simJSON = (try? String(data: JSONEncoder().encode(meta.similarTmdbIds), encoding: .utf8)) ?? "[]"

        queue.sync {
            guard let db = db else { return }
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            let sql = """
                INSERT OR REPLACE INTO media_meta(
                    item_key, tmdb_id, imdb_id, title_clean, original_title, release_year, runtime_min,
                    tmdb_rating, tmdb_votes, imdb_rating, imdb_votes, lb_rating, lb_votes, lb_url,
                    reliable_rating, reliable_votes, bayesian_score,
                    genres_json, directors_json, cast_json, collection_name, overview,
                    poster_url, backdrop_url, original_lang, similar_tmdb_ids_json, provider, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, meta.itemKey)
                sqlite3_bind_int(stmt, 2, Int32(meta.tmdbId))
                bindText(stmt, 3, meta.imdbId)
                bindText(stmt, 4, meta.titleClean)
                bindText(stmt, 5, meta.originalTitle)
                sqlite3_bind_int(stmt, 6, Int32(meta.releaseYear))
                sqlite3_bind_int(stmt, 7, Int32(meta.runtimeMin))
                sqlite3_bind_double(stmt, 8, meta.tmdbRating)
                sqlite3_bind_int(stmt, 9, Int32(meta.tmdbVotes))
                sqlite3_bind_double(stmt, 10, meta.imdbRating)
                sqlite3_bind_int(stmt, 11, Int32(meta.imdbVotes))
                sqlite3_bind_double(stmt, 12, meta.lbRating)
                sqlite3_bind_int(stmt, 13, Int32(meta.lbVotes))
                bindText(stmt, 14, meta.lbURL)
                sqlite3_bind_double(stmt, 15, metrics.reliableRating)
                sqlite3_bind_int(stmt, 16, Int32(metrics.reliableVotes))
                sqlite3_bind_double(stmt, 17, metrics.bayesianScore)
                bindText(stmt, 18, genresJSON)
                bindText(stmt, 19, directorsJSON)
                bindText(stmt, 20, castJSON)
                bindText(stmt, 21, meta.collectionName)
                bindText(stmt, 22, meta.overview)
                bindText(stmt, 23, meta.posterURL)
                bindText(stmt, 24, meta.backdropURL)
                bindText(stmt, 25, meta.originalLang)
                bindText(stmt, 26, simJSON)
                bindText(stmt, 27, meta.provider)
                sqlite3_bind_double(stmt, 28, Date().timeIntervalSince1970)
                sqlite3_step(stmt)
            }
        }
    }

    func lookupImdbRating(imdbId: String) -> (rating: Double, votes: Int)? {
        guard !imdbId.isEmpty else { return nil }
        return queue.sync {
            guard let db = db else { return nil }
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            if sqlite3_prepare_v2(db, "SELECT rating, votes FROM imdb_ratings WHERE imdb_id = ? LIMIT 1", -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, imdbId)
                if sqlite3_step(stmt) == SQLITE_ROW {
                    return (sqlite3_column_double(stmt, 0), Int(sqlite3_column_int(stmt, 1)))
                }
            }
            return nil
        }
    }

    func bulkLoadImdbRatings(_ rows: [(String, Double, Int)]) -> Int {
        queue.sync {
            guard let db = db else { return 0 }
            exec("BEGIN IMMEDIATE")
            exec("DELETE FROM imdb_ratings")
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO imdb_ratings(imdb_id, rating, votes) VALUES (?, ?, ?)", -1, &stmt, nil) == SQLITE_OK {
                for (id, rating, votes) in rows {
                    sqlite3_reset(stmt)
                    bindText(stmt, 1, id)
                    sqlite3_bind_double(stmt, 2, rating)
                    sqlite3_bind_int(stmt, 3, Int32(votes))
                    sqlite3_step(stmt)
                }
            }
            sqlite3_finalize(stmt)
            // Mevcut media_meta kayıtlarını yeni IMDb puanlarıyla güncelle
            exec("""
                UPDATE media_meta
                SET imdb_rating = (SELECT r.rating FROM imdb_ratings r WHERE r.imdb_id = media_meta.imdb_id),
                    imdb_votes = (SELECT r.votes FROM imdb_ratings r WHERE r.imdb_id = media_meta.imdb_id)
                WHERE imdb_id != '' AND EXISTS (SELECT 1 FROM imdb_ratings r WHERE r.imdb_id = media_meta.imdb_id)
            """)
            exec("COMMIT")
            return rows.count
        }
    }

    // MARK: - Facets, Top 100, Kürasyon Listeleri & Benzer Öneriler

    func getDiscoveryFacets(kind: ContentKind) -> (genres: [FacetCount], directors: [FacetCount], collections: [FacetCount]) {
        let items = queryDiscoveryItems(kind: kind, sortBy: .rating, limit: 1500)
        var genreCounts: [String: Int] = [:]
        var genrePosters: [String: [String]] = [:]
        var dirCounts: [String: Int] = [:]
        var dirPosters: [String: [String]] = [:]
        var colCounts: [String: Int] = [:]
        var colPosters: [String: [String]] = [:]

        for it in items {
            let p = it.effectivePoster
            for g in it.genres where !g.isEmpty {
                genreCounts[g, default: 0] += 1
                if !p.isEmpty, (genrePosters[g]?.count ?? 0) < 4 {
                    genrePosters[g, default: []].append(p)
                }
            }
            for d in it.directors where !d.isEmpty {
                dirCounts[d, default: 0] += 1
                if !p.isEmpty, (dirPosters[d]?.count ?? 0) < 4 {
                    dirPosters[d, default: []].append(p)
                }
            }
            if !it.collectionName.isEmpty {
                colCounts[it.collectionName, default: 0] += 1
                if !p.isEmpty, (colPosters[it.collectionName]?.count ?? 0) < 4 {
                    colPosters[it.collectionName, default: []].append(p)
                }
            }
        }

        let genres = genreCounts.map { FacetCount(name: $0.key, count: $0.value, posters: genrePosters[$0.key] ?? []) }
            .sorted { $0.count > $1.count }
        let directors = dirCounts.filter { $0.value >= 2 }
            .map { FacetCount(name: $0.key, count: $0.value, posters: dirPosters[$0.key] ?? []) }
            .sorted { $0.count > $1.count }
        let collections = colCounts.filter { $0.value >= 2 }
            .map { FacetCount(name: $0.key, count: $0.value, posters: colPosters[$0.key] ?? []) }
            .sorted { $0.count > $1.count }

        return (genres, directors, collections)
    }

    func getTop100(kind: ContentKind, genre: String = "") -> [MediaItem] {
        queryDiscoveryItems(
            kind: kind,
            genre: genre.isEmpty ? nil : genre,
            minRating: 6.5,
            minVotes: 500,
            sortBy: .rating,
            limit: 100
        )
    }

    func getCuratedListItems(kind: ContentKind, listId: String, limit: Int = 120) -> [MediaItem] {
        let pool = queryDiscoveryItems(kind: kind, sortBy: .rating, limit: 1200)
        switch listId {
        case "masterpieces":
            return Array(pool.filter { ($0.imdbRating >= 8.0 && $0.imdbVotes >= 10_000) || ($0.lbRating >= 4.0 && $0.lbVotes >= 1000) }.prefix(limit))
        case "classics_90_00":
            return Array(pool.filter { $0.effectiveYear >= 1990 && $0.effectiveYear <= 2009 && $0.reliableRating >= 7.0 }.prefix(limit))
        case "recent_acclaimed":
            return Array(pool.filter { $0.effectiveYear >= 2022 && $0.reliableRating >= 6.8 }.prefix(limit))
        case "short_gems":
            return Array(pool.filter { $0.runtimeMin > 40 && $0.runtimeMin <= 105 && $0.reliableRating >= 7.0 }.prefix(limit))
        case "hidden_gems":
            return Array(pool.filter { $0.lbRating >= 3.8 || ($0.reliableRating >= 7.3 && $0.reliableVotes >= 1000 && $0.reliableVotes < 80_000) }.prefix(limit))
        default:
            return Array(pool.prefix(limit))
        }
    }

    func getCuratedListsSummary(kind: ContentKind) -> [CuratedListCard] {
        func collectPosters(_ items: [MediaItem]) -> [String] {
            var res: [String] = []
            for it in items {
                let p = it.effectivePoster
                if !p.isEmpty, !res.contains(p) {
                    res.append(p)
                    if res.count >= 4 { break }
                }
            }
            return res
        }

        let top100 = getTop100(kind: kind)
        let facets = getDiscoveryFacets(kind: kind)
        var cards: [CuratedListCard] = [
            CuratedListCard(
                id: "top100",
                title: "Her Kategoriden Top 100",
                subtitle: "Letterboxd ve IMDb puanlarına göre güvenilir en iyi 100 seçki",
                kicker: "TOP 100",
                count: top100.count,
                posters: collectPosters(top100),
                targetType: "top100"
            ),
            CuratedListCard(
                id: "directors",
                title: "Popüler Yönetmenler & Seriler",
                subtitle: "Yönetmen filmografileri ve bütün film serileri tek yerde",
                kicker: "FİLMOGRAFİ",
                count: facets.directors.count + facets.collections.count,
                posters: collectPosters(top100.filter { !$0.directors.isEmpty || !$0.collectionName.isEmpty }),
                targetType: "directors"
            ),
        ]

        let specs: [(String, String, String, String)] = [
            ("masterpieces", "Sinema Başyapıtları", "IMDb 8.0+ veya Letterboxd 4.0+ yüksek oylu klasikler", "BAŞYAPITLAR"),
            ("classics_90_00", "90'lar & 2000'ler Efsaneleri", "1990–2009 döneminin en yüksek puanlı unutulmaz yapımları", "DÖNEM SEÇKİSİ"),
            ("recent_acclaimed", "Son Yılların En İyileri", "2022 ve sonrası yüksek beğeni toplayan güncel yapımlar", "GÜNCEL SEÇKİ"),
            ("short_gems", "Kısa & Etkileyici", "105 dakikanın altında, temposu yüksek güçlü yapımlar", "KISA SÜRE"),
            ("hidden_gems", "Letterboxd Favorileri", "Sinefillerin yüksek oy verdiği seçki", "SİNEFİL SEÇKİSİ"),
        ]
        for (id, title, subtitle, kicker) in specs {
            let items = getCuratedListItems(kind: kind, listId: id, limit: 120)
            cards.append(CuratedListCard(
                id: id,
                title: title,
                subtitle: subtitle,
                kicker: kicker,
                count: items.count,
                posters: collectPosters(items),
                targetType: "grid"
            ))
        }
        return cards
    }

    func getSimilarCatalogItems(for target: MediaItem, limit: Int = 12) -> [MediaItem] {
        let candidates = queryDiscoveryItems(kind: target.kind, sortBy: .rating, limit: 800)
        let targetGenres = Set(target.genres)
        let targetDirs = Set(target.directors)
        let targetCast = Set(target.cast.prefix(5))

        var scored: [(Double, String, MediaItem)] = []
        for cand in candidates where cand.itemKey != target.itemKey {
            var score = 0.0
            var reason = ""
            if !target.collectionName.isEmpty && cand.collectionName == target.collectionName {
                score += 60
                reason = "Aynı Seri"
            }
            let sharedDirs = targetDirs.intersection(cand.directors)
            if !sharedDirs.isEmpty {
                score += 35
                if reason.isEmpty, let d = sharedDirs.first { reason = "Yönetmen: \(d)" }
            }
            let sharedGenres = targetGenres.intersection(cand.genres)
            if !sharedGenres.isEmpty {
                score += Double(sharedGenres.count) * 12.0
                if reason.isEmpty { reason = sharedGenres.prefix(2).joined(separator: " · ") }
            }
            let sharedCast = targetCast.intersection(cand.cast)
            if !sharedCast.isEmpty {
                score += Double(sharedCast.count) * 8.0
                if reason.isEmpty, let a = sharedCast.first { reason = "Oyuncu: \(a)" }
            }
            if score > 0 {
                score += cand.bayesianScore
                var copy = cand
                copy.similarityReason = reason
                scored.append((score, reason, copy))
            }
        }
        return scored.sorted { $0.0 > $1.0 }.prefix(limit).map { $0.2 }
    }

    func getUnenrichedVODItems(limit: Int = 60) -> [MediaItem] {
        queue.sync {
            guard let db = db else { return [] }
            var out: [MediaItem] = []
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            let sql = """
                \(baseSelectSQL)
                WHERE i.kind IN ('movie', 'series')
                  AND COALESCE(c.is_hidden, 0) = 0
                  AND i.is_foreign_dub = 0
                  AND m.item_key IS NULL
                ORDER BY i.has_tr_support DESC, i.added_ts DESC
                LIMIT ?
            """
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_int(stmt, 1, Int32(limit))
                while sqlite3_step(stmt) == SQLITE_ROW {
                    out.append(rowToMediaItem(stmt))
                }
            }
            return out
        }
    }
}
