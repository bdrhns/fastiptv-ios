import Foundation
import SwiftUI

/// Uygulamanın tüm veri akışını, senkronizasyonu, oynatıcıyı ve TMDB/IMDb zenginleştirmesini yöneten merkezi durum.
@MainActor
final class AppState: ObservableObject {
    let db = CatalogDB.shared
    let playerController = VLCPlayerController()

    @Published var sources: [IPTVSource] = []
    @Published var isSyncing = false
    @Published var syncStatus = ""
    @Published var errorMessage: String?

    @Published var liveProfile: PlaybackProfile = .ultraLow
    @Published var trackMode: TrackSelectionMode = .origAudioTrSub
    @Published var tmdbApiKey: String = ""
    @Published var isEnriching = false
    @Published var enrichStatus = ""

    @Published var activePlayback: PlaybackRequest?
    @Published var isPlayerPresented = false

    @Published var multiviewChannels: [MediaItem] = []
    @Published var isMultiviewPresented = false

    /// Veri değiştiğinde görünümlerin yenilenmesi için sürüm sayacı
    @Published var catalogRevision: Int = 0

    init() {
        loadSettings()
        reloadSources()
    }

    func loadSettings() {
        let profRaw = db.getSetting("live_profile", default: PlaybackProfile.ultraLow.rawValue)
        liveProfile = PlaybackProfile(rawValue: profRaw) ?? .ultraLow
        let modeRaw = db.getSetting("track_mode", default: TrackSelectionMode.origAudioTrSub.rawValue)
        trackMode = TrackSelectionMode(rawValue: modeRaw) ?? .origAudioTrSub
        tmdbApiKey = KeychainHelper.load(account: "tmdb_api_key") ?? ""
    }

    func savePreferences(liveProfile: PlaybackProfile, trackMode: TrackSelectionMode, tmdbKey: String) {
        self.liveProfile = liveProfile
        self.trackMode = trackMode
        self.tmdbApiKey = tmdbKey.trimmingCharacters(in: .whitespacesAndNewlines)
        db.setSetting("live_profile", value: liveProfile.rawValue)
        db.setSetting("track_mode", value: trackMode.rawValue)
        if self.tmdbApiKey.isEmpty {
            KeychainHelper.delete(account: "tmdb_api_key")
        } else {
            KeychainHelper.save(self.tmdbApiKey, account: "tmdb_api_key")
        }
    }

    func reloadSources() {
        sources = db.listSources()
        catalogRevision += 1
    }

    // MARK: - Kaynak Ekleme & Senkronizasyon

    func addAndSyncXtream(name: String, serverURL: String, username: String, password: String) async throws {
        isSyncing = true
        syncStatus = "Xtream bağlantısı test ediliyor..."
        defer {
            isSyncing = false
            syncStatus = ""
        }
        let client = XtreamClient(serverURL: serverURL, username: username, password: password)
        _ = try await client.authenticate()
        let srcId = db.addSource(name: name, type: .xtream, serverURL: client.serverURL, username: username, password: password)
        reloadSources()
        try await syncSource(id: srcId)
    }

    func addAndSyncM3U(name: String, m3uURL: String) async throws {
        isSyncing = true
        syncStatus = "M3U listesi indiriliyor..."
        defer {
            isSyncing = false
            syncStatus = ""
        }
        let srcId = db.addSource(name: name, type: .m3u, serverURL: m3uURL)
        reloadSources()
        try await syncSource(id: srcId)
    }

    func syncSource(id: Int64) async throws {
        guard let src = db.getSource(id: id) else { return }
        isSyncing = true
        defer {
            isSyncing = false
            syncStatus = ""
        }

        if src.sourceType == .xtream {
            let client = XtreamClient(serverURL: src.serverURL, username: src.username, password: src.password)
            let (cats, items, metaJSON) = try await client.fetchFullCatalog { msg in
                Task { @MainActor in self.syncStatus = msg }
            }
            _ = db.replaceSourceCatalog(sourceId: src.id, categoriesByKind: cats, itemsByKind: items, metaJSON: metaJSON)
        } else {
            let (cats, items, episodesMap) = try await M3UParser.downloadAndParse(urlString: src.serverURL, sourceId: src.id) { msg in
                Task { @MainActor in self.syncStatus = msg }
            }
            _ = db.replaceSourceCatalog(sourceId: src.id, categoriesByKind: cats, itemsByKind: items)
            for (seriesId, eps) in episodesMap {
                db.saveEpisodes(sourceId: src.id, seriesRemoteId: seriesId, episodes: eps)
            }
        }
        reloadSources()
    }

    func syncAllSources() async {
        for src in sources {
            do {
                try await syncSource(id: src.id)
            } catch {
                errorMessage = "\(src.name): \(error.localizedDescription)"
            }
        }
    }

    func deleteSource(_ src: IPTVSource) {
        db.deleteSource(id: src.id)
        reloadSources()
    }

    // MARK: - TMDB & IMDb Zenginleştirme

    func downloadImdbDataset() async {
        isEnriching = true
        enrichStatus = "IMDb veri seti başlatılıyor..."
        defer {
            isEnriching = false
            enrichStatus = ""
        }
        do {
            let count = try await MetadataService.downloadAndImportImdbRatings(db: db) { msg in
                Task { @MainActor in self.enrichStatus = msg }
            }
            enrichStatus = "\(count) IMDb puanı yüklendi"
            catalogRevision += 1
        } catch {
            errorMessage = "IMDb indirilemedi: \(error.localizedDescription)"
        }
    }

    func enrichPendingCatalog(batchSize: Int = 40) async {
        guard !tmdbApiKey.isEmpty else { return }
        isEnriching = true
        defer {
            isEnriching = false
            enrichStatus = ""
            catalogRevision += 1
        }
        let pending = db.getUnenrichedVODItems(limit: batchSize)
        for (idx, item) in pending.enumerated() {
            enrichStatus = "TMDB zenginleştirme: \(idx + 1)/\(pending.count)"
            _ = await MetadataService.enrichItemWithTMDB(item: item, apiKeyOrToken: tmdbApiKey, db: db)
        }
    }

    // MARK: - Akış URL Çözümleyici & Oynatma

    func resolveStreamURL(for item: MediaItem, liveFormat: String = "ts") -> (url: String, isCustom: Bool) {
        if !item.streamURL.isEmpty {
            return (item.streamURL, true)
        }
        guard let src = db.getSource(id: item.sourceId) else { return ("", false) }
        switch item.kind {
        case .live:
            return (XtreamClient.buildLiveURL(serverURL: src.serverURL, username: src.username, password: src.password, streamId: item.remoteId, format: liveFormat), false)
        case .movie:
            return (XtreamClient.buildVODURL(serverURL: src.serverURL, username: src.username, password: src.password, streamId: item.remoteId, ext: item.containerExt), false)
        case .series:
            return ("", false)
        }
    }

    func resolveEpisodeURL(for ep: Episode) -> (url: String, isCustom: Bool) {
        if !ep.streamURL.isEmpty { return (ep.streamURL, true) }
        guard let src = db.getSource(id: ep.sourceId) else { return ("", false) }
        return (XtreamClient.buildEpisodeURL(serverURL: src.serverURL, username: src.username, password: src.password, episodeId: ep.episodeRemoteId, ext: ep.containerExt), false)
    }

    func playItem(_ item: MediaItem, liveChannelList: [MediaItem] = []) {
        let resolved = resolveStreamURL(for: item)
        guard !resolved.url.isEmpty else {
            errorMessage = "Akış adresi oluşturulamadı."
            return
        }
        let ckey = makeContentKey(sourceId: item.sourceId, kind: item.kind.rawValue, itemRemoteId: item.remoteId)
        let saved = db.getWatchEntry(contentKey: ckey)
        let req = PlaybackRequest(
            sourceId: item.sourceId,
            kind: item.kind.rawValue,
            itemRemoteId: item.remoteId,
            episodeRemoteId: "",
            seasonNum: 0,
            episodeNum: 0,
            title: item.displayTitle,
            subtitleText: item.categoryName,
            logoURL: item.effectivePoster,
            url: resolved.url,
            isCustomURL: resolved.isCustom,
            startSec: item.kind == .live ? 0 : (saved?.positionSec ?? 0),
            savedAudioAid: saved?.audioAid ?? 0,
            savedSubSid: saved?.subSid ?? 0,
            liveChannelList: liveChannelList
        )
        launchPlayer(req)
    }

    func playEpisode(_ ep: Episode, series: MediaItem) {
        let resolved = resolveEpisodeURL(for: ep)
        guard !resolved.url.isEmpty else {
            errorMessage = "Bölüm adresi oluşturulamadı."
            return
        }
        let ckey = makeContentKey(sourceId: ep.sourceId, kind: "episode", itemRemoteId: series.remoteId, episodeRemoteId: ep.episodeRemoteId)
        let saved = db.getWatchEntry(contentKey: ckey)
        let req = PlaybackRequest(
            sourceId: ep.sourceId,
            kind: "episode",
            itemRemoteId: series.remoteId,
            episodeRemoteId: ep.episodeRemoteId,
            seasonNum: ep.seasonNum,
            episodeNum: ep.episodeNum,
            title: series.displayTitle,
            subtitleText: String(format: "S%02dE%02d • %@", ep.seasonNum, ep.episodeNum, ep.title),
            logoURL: ep.stillURL.isEmpty ? series.effectivePoster : ep.stillURL,
            url: resolved.url,
            isCustomURL: resolved.isCustom,
            startSec: saved?.positionSec ?? 0,
            savedAudioAid: saved?.audioAid ?? 0,
            savedSubSid: saved?.subSid ?? 0,
            liveChannelList: []
        )
        launchPlayer(req)
    }

    private func launchPlayer(_ request: PlaybackRequest) {
        activePlayback = request
        isPlayerPresented = true
        playerController.play(request: request, liveProfile: liveProfile, trackMode: trackMode)
    }

    func zapLiveChannel(delta: Int) {
        guard let req = activePlayback, req.kind == "live", !req.liveChannelList.isEmpty else { return }
        guard let curIdx = req.liveChannelList.firstIndex(where: { $0.remoteId == req.itemRemoteId && $0.sourceId == req.sourceId }) else {
            return
        }
        let count = req.liveChannelList.count
        let nextIdx = (curIdx + delta + count) % count
        playItem(req.liveChannelList[nextIdx], liveChannelList: req.liveChannelList)
    }

    func toggleFavorite(_ item: MediaItem) {
        db.toggleFavorite(itemKey: item.itemKey)
        catalogRevision += 1
    }

    func toggleWatchlist(_ item: MediaItem) {
        db.toggleWatchlist(itemKey: item.itemKey)
        catalogRevision += 1
    }

    func addToMultiview(_ channel: MediaItem) {
        if !multiviewChannels.contains(where: { $0.itemKey == channel.itemKey }) {
            if multiviewChannels.count >= 4 {
                multiviewChannels.removeFirst()
            }
            multiviewChannels.append(channel)
        }
    }
}
