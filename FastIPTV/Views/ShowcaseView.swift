import SwiftUI

private enum ShowcaseTab: String, CaseIterable {
    case vitrin = "Vitrin"
    case kategoriler = "Kategoriler"
    case listeler = "Listeler"
    case watchlist = "İzleme Listem"
}

/// Windows `Showcase.qml` karşılığı (Filmler ve Diziler için ortak).
struct ShowcaseView: View {
    @EnvironmentObject var appState: AppState
    let kind: ContentKind

    @State private var activeTab: ShowcaseTab = .vitrin
    @State private var searchText = ""
    @State private var sortBy: DiscoverySort = .rating
    @State private var minRating: Double = 0

    @State private var heroItems: [MediaItem] = []
    @State private var shelves: [ShowcaseShelf] = []
    @State private var gridItems: [MediaItem] = []
    @State private var watchlistItems: [MediaItem] = []
    @State private var iptvCategories: [Category] = []
    @State private var genreFacets: [FacetCount] = []
    @State private var curatedLists: [CuratedListCard] = []

    @State private var activeFilterTitle: String? = nil
    @State private var selectedItem: MediaItem?
    @State private var showTop100 = false
    @State private var showDirectors = false
    @State private var showCategoryManager = false

    private let gridColumns = [
        GridItem(.adaptive(minimum: 112, maximum: 150), spacing: 12),
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                NoirTheme.bg.ignoresSafeArea()

                VStack(spacing: 0) {
                    // Üst Editoryal Cam Sekme Barı
                    editorialTabBar

                    if !searchText.isEmpty || activeFilterTitle != nil {
                        filteredGridView
                    } else {
                        switch activeTab {
                        case .vitrin:
                            vitrinView
                        case .kategoriler:
                            categoriesPageView
                        case .listeler:
                            listsPageView
                        case .watchlist:
                            watchlistPageView
                        }
                    }
                }
            }
            .navigationTitle(kind.displayTitle)
            .searchable(text: $searchText, prompt: "\(kind.displayTitle) içinde ara...")
            .onChange(of: searchText) { newVal in
                if !newVal.isEmpty {
                    activeFilterTitle = nil
                    reloadGrid(search: newVal)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showCategoryManager = true
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .foregroundStyle(NoirTheme.brandBright)
                    }
                }
            }
            .navigationDestination(item: $selectedItem) { item in
                DetailView(item: item)
            }
            .navigationDestination(isPresented: $showTop100) {
                Top100View(kind: kind)
            }
            .navigationDestination(isPresented: $showDirectors) {
                DirectorsView(kind: kind)
            }
            .sheet(isPresented: $showCategoryManager) {
                CategoryManagerSheet(kind: kind) { reloadAll() }
            }
            .onAppear { reloadAll() }
            .onChange(of: appState.catalogRevision) { _ in reloadAll() }
        }
    }

    private var editorialTabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ShowcaseTab.allCases, id: \.self) { tab in
                    let isActive = (activeTab == tab && activeFilterTitle == nil && searchText.isEmpty)
                    Button {
                        activeFilterTitle = nil
                        searchText = ""
                        activeTab = tab
                    } label: {
                        VStack(spacing: 4) {
                            Text(tab == .watchlist && !watchlistItems.isEmpty ? "\(tab.rawValue) (\(watchlistItems.count))" : tab.rawValue)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(isActive ? NoirTheme.text : NoirTheme.muted)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                            Rectangle()
                                .fill(isActive ? AnyShapeStyle(NoirTheme.brandGradient) : AnyShapeStyle(Color.clear))
                                .frame(height: 2)
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
        }
        .background(NoirTheme.glassBg)
        .overlay(alignment: .bottom) {
            Rectangle().fill(NoirTheme.glassBorder).frame(height: 1)
        }
    }

    // MARK: - Vitrin (Hero + Raflar)

    private var vitrinView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if !heroItems.isEmpty {
                    TabView {
                        ForEach(heroItems) { hero in
                            heroCard(hero)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .automatic))
                    .frame(height: 260)
                }

                if shelves.isEmpty {
                    VStack(spacing: 12) {
                        Text(appState.sources.isEmpty ? "Henüz IPTV kaynağı eklenmedi." : "Bu bölümde içerik bulunamadı.")
                            .foregroundStyle(NoirTheme.muted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 48)
                } else {
                    ForEach(shelves) { shelf in
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeaderView(
                                kicker: shelf.kicker,
                                title: shelf.title,
                                actionTitle: shelf.actionGenre != nil ? "Tümünü Gör" : nil,
                                onAction: shelf.actionGenre.map { g in
                                    {
                                        activeFilterTitle = g
                                        gridItems = appState.db.queryDiscoveryItems(kind: kind, genre: g, sortBy: sortBy, limit: 200)
                                    }
                                }
                            )
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(Array(shelf.items.enumerated()), id: \.element.id) { idx, item in
                                        Button { selectedItem = item } label: {
                                            CinemaCardView(
                                                item: item,
                                                rank: shelf.ranked ? idx + 1 : nil,
                                                showReason: shelf.showReason
                                            )
                                        }
                                    }
                                }
                                .padding(.horizontal, 16)
                            }
                        }
                    }
                }
            }
            .padding(.bottom, 28)
        }
    }

    private func heroCard(_ item: MediaItem) -> some View {
        Button {
            selectedItem = item
        } label: {
            ZStack(alignment: .bottomLeading) {
                PosterImage(urlString: item.backdropURL.isEmpty ? item.effectivePoster : item.backdropURL, title: item.displayTitle)
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .frame(height: 260)
                    .clipped()

                LinearGradient(
                    colors: [.clear, NoirTheme.bg.opacity(0.65), NoirTheme.bg],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        if !item.imdbBadgeText.isEmpty {
                            Text(item.imdbBadgeText)
                                .font(.caption2.weight(.black))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(NoirTheme.imdb, in: Capsule())
                        }
                        if item.effectiveYear > 0 {
                            Text("\(item.effectiveYear)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(NoirTheme.textSoft)
                        }
                    }
                    Text(item.displayTitle)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(NoirTheme.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if !item.effectiveOverview.isEmpty {
                        Text(item.effectiveOverview)
                            .font(.caption)
                            .foregroundStyle(NoirTheme.textSoft)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                .padding(16)
                .padding(.bottom, 16)
            }
        }
    }

    // MARK: - Kategoriler Sayfası

    private var categoriesPageView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !genreFacets.isEmpty {
                    SectionHeaderView(kicker: "TMDB TÜRLERİ", title: "Türlere Göre Keşfet")
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(genreFacets) { facet in
                            Button {
                                activeFilterTitle = facet.name
                                gridItems = appState.db.queryDiscoveryItems(kind: kind, genre: facet.name, sortBy: sortBy, limit: 200)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    CollagePosterView(posters: facet.posters, fallbackTitle: facet.name)
                                    Text(facet.name).font(.subheadline.weight(.bold)).foregroundStyle(NoirTheme.text)
                                    Text("\(facet.count) yapım").font(.caption2).foregroundStyle(NoirTheme.muted)
                                }
                                .padding(10)
                                .background(NoirTheme.surface, in: RoundedRectangle(cornerRadius: NoirTheme.radiusLg))
                                .overlay(RoundedRectangle(cornerRadius: NoirTheme.radiusLg).stroke(NoirTheme.border, lineWidth: 1))
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }

                SectionHeaderView(kicker: "IPTV KLASÖRLERİ", title: "Tüm Kategoriler")
                LazyVStack(spacing: 8) {
                    ForEach(iptvCategories) { cat in
                        Button {
                            activeFilterTitle = cat.name
                            gridItems = appState.db.queryDiscoveryItems(kind: kind, categoryId: cat.categoryId, sortBy: sortBy, limit: 250)
                        } label: {
                            HStack {
                                Text(cat.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(NoirTheme.text)
                                Spacer()
                                Text("\(cat.itemCount)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(NoirTheme.muted)
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(NoirTheme.dim)
                            }
                            .padding(14)
                            .background(NoirTheme.surface, in: RoundedRectangle(cornerRadius: NoirTheme.radiusMd))
                            .overlay(RoundedRectangle(cornerRadius: NoirTheme.radiusMd).stroke(NoirTheme.border, lineWidth: 1))
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.vertical, 16)
        }
    }

    // MARK: - Listeler Sayfası (Top 100, Yönetmenler & Seriler, 5 Kürasyon Listesi)

    private var listsPageView: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                ForEach(curatedLists) { card in
                    Button {
                        if card.targetType == "top100" {
                            showTop100 = true
                        } else if card.targetType == "directors" {
                            showDirectors = true
                        } else {
                            activeFilterTitle = card.title
                            gridItems = appState.db.getCuratedListItems(kind: kind, listId: card.id, limit: 150)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            CollagePosterView(posters: card.posters, fallbackTitle: card.title)
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(card.kicker)
                                        .font(.system(size: 10, weight: .bold))
                                        .tracking(1.1)
                                        .foregroundStyle(NoirTheme.brandCyan)
                                    Text(card.title)
                                        .font(.headline)
                                        .foregroundStyle(NoirTheme.text)
                                    Text(card.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(NoirTheme.muted)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer()
                                Text("\(card.count)")
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                                    .foregroundStyle(NoirTheme.brandBright)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(NoirTheme.brandDeep, in: Capsule())
                            }
                        }
                        .padding(12)
                        .background(NoirTheme.surface, in: RoundedRectangle(cornerRadius: NoirTheme.radiusLg))
                        .overlay(RoundedRectangle(cornerRadius: NoirTheme.radiusLg).stroke(NoirTheme.border, lineWidth: 1))
                    }
                }
            }
            .padding(16)
        }
    }

    // MARK: - İzleme Listem

    private var watchlistPageView: some View {
        ScrollView {
            if watchlistItems.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "bookmark")
                        .font(.largeTitle)
                        .foregroundStyle(NoirTheme.muted)
                    Text("İzleme listen boş")
                        .font(.headline)
                        .foregroundStyle(NoirTheme.text)
                    Text("Detay sayfasından film veya dizileri İzleme Listem'e ekleyebilirsin.")
                        .font(.caption)
                        .foregroundStyle(NoirTheme.muted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                .padding(.top, 64)
            } else {
                LazyVGrid(columns: gridColumns, spacing: 16) {
                    ForEach(watchlistItems) { item in
                        Button { selectedItem = item } label: {
                            CinemaCardView(item: item, width: 112)
                        }
                    }
                }
                .padding(16)
            }
        }
    }

    // MARK: - Filtreli Izgara & Arama Sonucu

    private var filteredGridView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if let title = activeFilterTitle {
                    Button {
                        activeFilterTitle = nil
                    } label: {
                        Label(title, systemImage: "xmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(NoirTheme.brandDark, in: Capsule())
                    }
                }
                Spacer()
                Button {
                    minRating = minRating == 0 ? 7.0 : (minRating == 7.0 ? 8.0 : 0)
                    reloadGrid(search: searchText)
                } label: {
                    Text(minRating > 0 ? String(format: "IMDb %.1f+", minRating) : "IMDb 7.0+")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(minRating > 0 ? .black : NoirTheme.textSoft)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(minRating > 0 ? NoirTheme.imdb : NoirTheme.surface, in: Capsule())
                }
                Button {
                    sortBy = sortBy.next()
                    reloadGrid(search: searchText)
                } label: {
                    Text(sortBy.label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(NoirTheme.brandCyan)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(NoirTheme.surface, in: Capsule())
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(NoirTheme.bgElevated)

            ScrollView {
                LazyVGrid(columns: gridColumns, spacing: 16) {
                    ForEach(gridItems) { item in
                        Button { selectedItem = item } label: {
                            CinemaCardView(item: item, width: 112)
                        }
                    }
                }
                .padding(16)
            }
        }
    }

    // MARK: - Veri Yükleme

    private func reloadGrid(search: String) {
        gridItems = appState.db.queryDiscoveryItems(
            kind: kind,
            search: search,
            minRating: minRating,
            sortBy: sortBy,
            limit: 200
        )
    }

    private func reloadAll() {
        iptvCategories = appState.db.getCategories(kind: kind, includeHidden: false)
        let facets = appState.db.getDiscoveryFacets(kind: kind)
        genreFacets = facets.genres
        curatedLists = appState.db.getCuratedListsSummary(kind: kind)
        watchlistItems = appState.db.queryDiscoveryItems(kind: kind, watchlistOnly: true, limit: 150)

        let topRated = appState.db.queryDiscoveryItems(kind: kind, minRating: 6.8, minVotes: 1000, sortBy: .rating, limit: 20)
        let recent = appState.db.queryDiscoveryItems(kind: kind, sortBy: .added, limit: 20)
        heroItems = Array((topRated.isEmpty ? recent : topRated).prefix(6))

        var built: [ShowcaseShelf] = []
        if !watchlistItems.isEmpty {
            built.append(ShowcaseShelf(id: "watchlist", title: "İzleme Listem", kicker: "SONRA İZLEYECEKLERİN", items: Array(watchlistItems.prefix(20)), ranked: false, showReason: false, actionGenre: nil))
        }
        if !topRated.isEmpty {
            built.append(ShowcaseShelf(id: "top20", title: "En İyi 20", kicker: "KÜRATÖR SEÇKİSİ", items: topRated, ranked: true, showReason: false, actionGenre: nil))
        }
        if !recent.isEmpty {
            built.append(ShowcaseShelf(id: "recent", title: "Yeni Eklenenler", kicker: "KATALOĞA YENİ GELENLER", items: recent, ranked: false, showReason: false, actionGenre: nil))
        }
        for g in facets.genres.prefix(6) {
            let gItems = appState.db.queryDiscoveryItems(kind: kind, genre: g.name, sortBy: .rating, limit: 18)
            if !gItems.isEmpty {
                built.append(ShowcaseShelf(id: "g_\(g.name)", title: g.name, kicker: "TÜR KOLEKSİYONU", items: gItems, ranked: false, showReason: false, actionGenre: g.name))
            }
        }
        shelves = built
    }
}
