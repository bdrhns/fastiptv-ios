import SwiftUI

/// Windows `HomeHub.qml` karşılığı: Kaldığın Yerden Devam Et, Favoriler, İzleme Listesi ve Hızlı Senkronizasyon.
struct HomeHubView: View {
    @EnvironmentObject var appState: AppState
    @State private var continueWatching: [WatchHistoryEntry] = []
    @State private var favLive: [MediaItem] = []
    @State private var favMovies: [MediaItem] = []
    @State private var watchlistMovies: [MediaItem] = []
    @State private var selectedItem: MediaItem?
    @State private var showSetupSheet = false

    var body: some View {
        NavigationStack {
            ZStack {
                NoirTheme.bg.ignoresSafeArea()

                if appState.sources.isEmpty {
                    emptyWelcomeView
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            statusBanner

                            if !continueWatching.isEmpty {
                                continueWatchingSection
                            }

                            if !favLive.isEmpty {
                                SectionHeaderView(kicker: "HIZLI ERİŞİM", title: "Favori Canlı Kanallar")
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        ForEach(favLive) { ch in
                                            Button {
                                                appState.playItem(ch, liveChannelList: favLive)
                                            } label: {
                                                HStack(spacing: 10) {
                                                    PosterImage(urlString: ch.logoURL, title: ch.name, contentMode: .fit)
                                                        .frame(width: 42, height: 42)
                                                        .background(NoirTheme.bgElevated, in: RoundedRectangle(cornerRadius: 8))
                                                    VStack(alignment: .leading, spacing: 2) {
                                                        Text(ch.name)
                                                            .font(.subheadline.weight(.semibold))
                                                            .foregroundStyle(NoirTheme.text)
                                                            .lineLimit(1)
                                                        Text(ch.categoryName)
                                                            .font(.caption2)
                                                            .foregroundStyle(NoirTheme.muted)
                                                            .lineLimit(1)
                                                    }
                                                }
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 10)
                                                .frame(width: 210, alignment: .leading)
                                                .background(NoirTheme.surface, in: RoundedRectangle(cornerRadius: NoirTheme.radiusMd))
                                                .overlay(RoundedRectangle(cornerRadius: NoirTheme.radiusMd).stroke(NoirTheme.border, lineWidth: 1))
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                }
                            }

                            if !watchlistMovies.isEmpty {
                                SectionHeaderView(kicker: "SONRA İZLE", title: "İzleme Listem")
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        ForEach(watchlistMovies) { item in
                                            Button { selectedItem = item } label: {
                                                CinemaCardView(item: item)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                }
                            }

                            if !favMovies.isEmpty {
                                SectionHeaderView(kicker: "SEÇKİLERİN", title: "Favori Filmler")
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        ForEach(favMovies) { item in
                                            Button { selectedItem = item } label: {
                                                CinemaCardView(item: item)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                }
                            }
                        }
                        .padding(.vertical, 16)
                    }
                    .refreshable {
                        await appState.syncAllSources()
                        reloadData()
                    }
                }
            }
            .navigationTitle("⚡ FastIPTV")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        if !appState.multiviewChannels.isEmpty {
                            Button {
                                appState.isMultiviewPresented = true
                            } label: {
                                Image(systemName: "square.grid.2x2.fill")
                                    .foregroundStyle(NoirTheme.brandCyan)
                            }
                        }
                        Button {
                            Task { await appState.syncAllSources() }
                        } label: {
                            if appState.isSyncing {
                                ProgressView().tint(NoirTheme.brandCyan)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .foregroundStyle(NoirTheme.brandBright)
                            }
                        }
                    }
                }
            }
            .navigationDestination(item: $selectedItem) { item in
                DetailView(item: item)
            }
            .sheet(isPresented: $showSetupSheet) {
                SetupSourceView()
            }
            .onAppear { reloadData() }
            .onChange(of: appState.catalogRevision) { _ in reloadData() }
        }
    }

    private var emptyWelcomeView: some View {
        VStack(spacing: 18) {
            Image(systemName: "tv.fill")
                .font(.system(size: 56))
                .foregroundStyle(NoirTheme.brandGradient)
            Text("FastIPTV'ye Hoş Geldin")
                .font(.title2.weight(.bold))
                .foregroundStyle(NoirTheme.text)
            Text("Xtream Codes hesabını veya M3U listeni ekleyerek Canlı TV, Film ve Dizilerini anında izlemeye başla.")
                .font(.subheadline)
                .foregroundStyle(NoirTheme.muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button {
                showSetupSheet = true
            } label: {
                Text("IPTV Kaynağı Ekle")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 14)
                    .background(NoirTheme.brandGradient, in: Capsule())
            }
            .padding(.top, 8)
        }
    }

    @ViewBuilder
    private var statusBanner: some View {
        if appState.isSyncing || appState.isEnriching {
            HStack(spacing: 10) {
                ProgressView().tint(NoirTheme.brandCyan)
                Text(appState.isSyncing ? appState.syncStatus : appState.enrichStatus)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(NoirTheme.textSoft)
                Spacer()
            }
            .padding(12)
            .background(NoirTheme.surface, in: RoundedRectangle(cornerRadius: NoirTheme.radiusMd))
            .overlay(RoundedRectangle(cornerRadius: NoirTheme.radiusMd).stroke(NoirTheme.glassBorder, lineWidth: 1))
            .padding(.horizontal, 16)
        }
    }

    private var continueWatchingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderView(kicker: "KALDIĞIN YERDEN", title: "Devam Et")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(continueWatching) { entry in
                        Button {
                            resumeEntry(entry)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ZStack(alignment: .bottomLeading) {
                                    PosterImage(urlString: entry.logoURL, title: entry.title)
                                        .frame(width: 190, height: 108)
                                        .clipped()
                                    LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                                        .frame(height: 48)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(entry.title)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        if entry.kind != "live" {
                                            Text(entry.subtitleText.isEmpty ? formatDuration(entry.positionSec) : entry.subtitleText)
                                                .font(.caption2)
                                                .foregroundStyle(NoirTheme.brandCyan)
                                                .lineLimit(1)
                                            ProgressView(value: entry.progress)
                                                .tint(NoirTheme.brandCyan)
                                        } else {
                                            Text("CANLI")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(NoirTheme.danger)
                                        }
                                    }
                                    .padding(8)
                                }
                                .frame(width: 190, height: 108)
                                .clipShape(RoundedRectangle(cornerRadius: NoirTheme.radiusMd))
                                .overlay(RoundedRectangle(cornerRadius: NoirTheme.radiusMd).stroke(NoirTheme.border, lineWidth: 1))
                            }
                        }
                        .contextMenu {
                            Button(role: .destructive) {
                                appState.db.removeWatchHistory(contentKey: entry.contentKey)
                                reloadData()
                            } label: {
                                Label("Geçmişten Kaldır", systemImage: "trash")
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func resumeEntry(_ entry: WatchHistoryEntry) {
        if entry.kind == "live", let item = appState.db.getItem(sourceId: entry.sourceId, kind: .live, remoteId: entry.itemRemoteId) {
            appState.playItem(item)
        } else if entry.kind == "movie", let item = appState.db.getItem(sourceId: entry.sourceId, kind: .movie, remoteId: entry.itemRemoteId) {
            appState.playItem(item)
        } else if entry.kind == "episode", let series = appState.db.getItem(sourceId: entry.sourceId, kind: .series, remoteId: entry.itemRemoteId) {
            let eps = appState.db.getEpisodes(sourceId: entry.sourceId, seriesRemoteId: entry.itemRemoteId)
            if let ep = eps.first(where: { $0.episodeRemoteId == entry.episodeRemoteId }) {
                appState.playEpisode(ep, series: series)
            } else {
                selectedItem = series
            }
        }
    }

    private func reloadData() {
        continueWatching = appState.db.getContinueWatching(limit: 20)
        favLive = appState.db.queryLiveItems(favoritesOnly: true, limit: 30)
        favMovies = appState.db.queryDiscoveryItems(kind: .movie, favoritesOnly: true, limit: 20)
        watchlistMovies = appState.db.queryDiscoveryItems(kind: .movie, watchlistOnly: true, limit: 20)
    }
}
