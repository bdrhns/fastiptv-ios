import SwiftUI

/// Windows `DetailPage.qml` karşılığı: Ambient arka plan, IMDb/Letterboxd rozetleri,
/// İzleme Listesi/Favori, Dizi Sezon & Bölümleri, Benzer Yapımlar ve isteğe bağlı TMDB zenginleştirme.
struct DetailView: View {
    @EnvironmentObject var appState: AppState
    @State var item: MediaItem

    @State private var episodes: [Episode] = []
    @State private var selectedSeason: Int = 1
    @State private var isLoadingEpisodes = false
    @State private var similarItems: [MediaItem] = []
    @State private var resumeSec: Double = 0
    @State private var selectedSimilar: MediaItem?

    private var seasons: [Int] {
        Array(Set(episodes.map { $0.seasonNum })).sorted()
    }

    private var currentSeasonEpisodes: [Episode] {
        episodes.filter { $0.seasonNum == selectedSeason }
    }

    var body: some View {
        ZStack {
            NoirTheme.bg.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Ambient Backdrop + Poster Başlığı
                    ZStack(alignment: .bottomLeading) {
                        PosterImage(
                            urlString: item.backdropURL.isEmpty ? item.effectivePoster : item.backdropURL,
                            title: item.displayTitle
                        )
                        .frame(minWidth: 0, maxWidth: .infinity)
                        .frame(height: 290)
                        .clipped()
                        .overlay(
                            LinearGradient(
                                colors: [NoirTheme.bg.opacity(0.2), NoirTheme.bg.opacity(0.75), NoirTheme.bg],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        HStack(alignment: .bottom, spacing: 14) {
                            PosterImage(urlString: item.effectivePoster, title: item.displayTitle)
                                .frame(width: 108, height: 160)
                                .clipShape(RoundedRectangle(cornerRadius: NoirTheme.radiusMd))
                                .overlay(RoundedRectangle(cornerRadius: NoirTheme.radiusMd).stroke(NoirTheme.glassBorder, lineWidth: 1))
                                .shadow(radius: 12)

                            VStack(alignment: .leading, spacing: 6) {
                                Text(item.displayTitle)
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(NoirTheme.text)
                                if !item.shortMetaLine.isEmpty {
                                    Text(item.shortMetaLine)
                                        .font(.caption)
                                        .foregroundStyle(NoirTheme.textSoft)
                                }
                                HStack(spacing: 8) {
                                    if !item.imdbBadgeText.isEmpty {
                                        Text(item.imdbBadgeText)
                                            .font(.caption.weight(.black))
                                            .foregroundStyle(.black)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(NoirTheme.imdb, in: Capsule())
                                    }
                                    if !item.lbBadgeText.isEmpty {
                                        Text(item.lbBadgeText)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(NoirTheme.letterboxdText)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(NoirTheme.accentSoft, in: Capsule())
                                    }
                                }
                            }
                        }
                        .padding(16)
                    }

                    // Aksiyon Butonları
                    HStack(spacing: 10) {
                        if item.kind == .movie {
                            Button {
                                appState.playItem(item)
                            } label: {
                                Label(resumeSec >= 5 ? "Devam Et (\(formatDuration(resumeSec)))" : "Oynat", systemImage: "play.fill")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(NoirTheme.brandGradient, in: RoundedRectangle(cornerRadius: NoirTheme.radiusMd))
                            }
                        } else if let firstEp = currentSeasonEpisodes.first {
                            Button {
                                appState.playEpisode(firstEp, series: item)
                            } label: {
                                Label("S\(firstEp.seasonNum)B\(firstEp.episodeNum) Oynat", systemImage: "play.fill")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(NoirTheme.brandGradient, in: RoundedRectangle(cornerRadius: NoirTheme.radiusMd))
                            }
                        }

                        Button {
                            appState.toggleWatchlist(item)
                            refreshItem()
                        } label: {
                            Image(systemName: item.isWatchlist ? "bookmark.fill" : "bookmark")
                                .font(.title3)
                                .foregroundStyle(item.isWatchlist ? NoirTheme.brandCyan : NoirTheme.text)
                                .frame(width: 48, height: 48)
                                .background(NoirTheme.surface, in: RoundedRectangle(cornerRadius: NoirTheme.radiusMd))
                                .overlay(RoundedRectangle(cornerRadius: NoirTheme.radiusMd).stroke(NoirTheme.border, lineWidth: 1))
                        }

                        Button {
                            appState.toggleFavorite(item)
                            refreshItem()
                        } label: {
                            Image(systemName: item.isFavorite ? "star.fill" : "star")
                                .font(.title3)
                                .foregroundStyle(item.isFavorite ? NoirTheme.imdb : NoirTheme.text)
                                .frame(width: 48, height: 48)
                                .background(NoirTheme.surface, in: RoundedRectangle(cornerRadius: NoirTheme.radiusMd))
                                .overlay(RoundedRectangle(cornerRadius: NoirTheme.radiusMd).stroke(NoirTheme.border, lineWidth: 1))
                        }
                    }
                    .padding(.horizontal, 16)

                    // Özet & Kadro
                    if !item.effectiveOverview.isEmpty {
                        Text(item.effectiveOverview)
                            .font(.subheadline)
                            .foregroundStyle(NoirTheme.textSoft)
                            .padding(.horizontal, 16)
                    }

                    if !item.directors.isEmpty || !item.cast.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            if !item.directors.isEmpty {
                                Text("Yönetmen: \(item.directors.joined(separator: ", "))")
                                    .font(.caption)
                                    .foregroundStyle(NoirTheme.muted)
                            }
                            if !item.cast.isEmpty {
                                Text("Oyuncular: \(item.cast.prefix(6).joined(separator: ", "))")
                                    .font(.caption)
                                    .foregroundStyle(NoirTheme.muted)
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    // Harici IMDb & Letterboxd Bağlantıları
                    HStack(spacing: 12) {
                        if let imdbURL = MetadataService.imdbURL(imdbId: item.imdbId, title: item.displayTitle) {
                            Link(destination: imdbURL) {
                                Text("IMDb'de Aç ↗")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(NoirTheme.imdb)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(NoirTheme.surface, in: Capsule())
                                    .overlay(Capsule().stroke(NoirTheme.imdb.opacity(0.4), lineWidth: 1))
                            }
                        }
                        if let lbURL = MetadataService.letterboxdURL(imdbId: item.imdbId, title: item.displayTitle) {
                            Link(destination: lbURL) {
                                Text("Letterboxd'da Aç ↗")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(NoirTheme.letterboxdText)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(NoirTheme.surface, in: Capsule())
                                    .overlay(Capsule().stroke(NoirTheme.letterboxd.opacity(0.4), lineWidth: 1))
                            }
                        }
                    }
                    .padding(.horizontal, 16)

                    // Dizi Sezon & Bölümler
                    if item.kind == .series {
                        seriesEpisodesSection
                    }

                    // Katalogdaki Benzer Yapımlar
                    if !similarItems.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeaderView(kicker: "LİSTENDEKİ BENZERLER", title: "Bunları da Beğenebilirsin")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(similarItems) { sim in
                                        Button { selectedSimilar = sim } label: {
                                            CinemaCardView(item: sim, showReason: true)
                                        }
                                    }
                                }
                                .padding(.horizontal, 16)
                            }
                        }
                    }
                }
                .padding(.bottom, 32)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $selectedSimilar) { sim in
            DetailView(item: sim)
        }
        .task {
            await loadDetailData()
        }
    }

    private var seriesEpisodesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeaderView(kicker: "BÖLÜMLER", title: "Sezonlar")

            if isLoadingEpisodes {
                ProgressView("Bölümler yükleniyor...")
                    .tint(NoirTheme.brandCyan)
                    .padding(.horizontal, 16)
            } else if seasons.isEmpty {
                Text("Bölüm bulunamadı.")
                    .font(.caption)
                    .foregroundStyle(NoirTheme.muted)
                    .padding(.horizontal, 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(seasons, id: \.self) { s in
                            Button {
                                selectedSeason = s
                            } label: {
                                Text("\(s). Sezon")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(selectedSeason == s ? .white : NoirTheme.textSoft)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(selectedSeason == s ? AnyShapeStyle(NoirTheme.brandGradient) : AnyShapeStyle(NoirTheme.surface), in: Capsule())
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }

                LazyVStack(spacing: 10) {
                    ForEach(currentSeasonEpisodes) { ep in
                        Button {
                            appState.playEpisode(ep, series: item)
                        } label: {
                            HStack(spacing: 12) {
                                PosterImage(urlString: ep.stillURL.isEmpty ? item.effectivePoster : ep.stillURL, title: ep.title)
                                    .frame(width: 96, height: 58)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))

                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Bölüm \(ep.episodeNum) • \(ep.title)")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(NoirTheme.text)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    if ep.durationSec > 0 {
                                        Text("\(ep.durationSec / 60) dk")
                                            .font(.caption2)
                                            .foregroundStyle(NoirTheme.muted)
                                    }
                                }
                                Spacer()
                                Image(systemName: "play.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(NoirTheme.brandBright)
                            }
                            .padding(10)
                            .background(NoirTheme.surface, in: RoundedRectangle(cornerRadius: NoirTheme.radiusMd))
                            .overlay(RoundedRectangle(cornerRadius: NoirTheme.radiusMd).stroke(NoirTheme.border, lineWidth: 1))
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func refreshItem() {
        if let updated = appState.db.getItem(itemKey: item.itemKey) {
            item = updated
        }
    }

    private func loadDetailData() async {
        refreshItem()
        let ckey = makeContentKey(sourceId: item.sourceId, kind: item.kind.rawValue, itemRemoteId: item.remoteId)
        resumeSec = appState.db.getWatchEntry(contentKey: ckey)?.positionSec ?? 0
        similarItems = appState.db.getSimilarCatalogItems(for: item, limit: 12)

        if item.kind == .series {
            let cached = appState.db.getEpisodes(sourceId: item.sourceId, seriesRemoteId: item.remoteId)
            if !cached.isEmpty {
                episodes = cached
                selectedSeason = seasons.first ?? 1
            } else if let src = appState.db.getSource(id: item.sourceId), src.sourceType == .xtream {
                isLoadingEpisodes = true
                let client = XtreamClient(serverURL: src.serverURL, username: src.username, password: src.password)
                let (fetched, _) = await client.fetchSeriesEpisodes(sourceId: src.id, seriesId: item.remoteId)
                appState.db.saveEpisodes(sourceId: src.id, seriesRemoteId: item.remoteId, episodes: fetched)
                episodes = fetched
                selectedSeason = seasons.first ?? 1
                isLoadingEpisodes = false
            }
        }

        // İsteğe bağlı tekil TMDB zenginleştirme
        if item.tmdbId == 0 && !appState.tmdbApiKey.isEmpty {
            if await MetadataService.enrichItemWithTMDB(item: item, apiKeyOrToken: appState.tmdbApiKey, db: appState.db) != nil {
                refreshItem()
                similarItems = appState.db.getSimilarCatalogItems(for: item, limit: 12)
            }
        }
    }
}
