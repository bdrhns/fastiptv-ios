import SwiftUI

/// Windows `LivePanel.qml` karşılığı: Kategoriler, Sadece TR Göster, Gizleme, FTS5 Arama, Favoriler ve Multiview.
struct LiveTVView: View {
    @EnvironmentObject var appState: AppState
    @State private var categories: [Category] = []
    @State private var selectedCategoryId: String? = nil
    @State private var favoritesOnly = false
    @State private var searchText = ""
    @State private var channels: [MediaItem] = []
    @State private var showCategoryManager = false

    var body: some View {
        NavigationStack {
            ZStack {
                NoirTheme.bg.ignoresSafeArea()

                VStack(spacing: 0) {
                    // Kategori çipleri
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            chipButton(title: "Tümü", active: selectedCategoryId == nil && !favoritesOnly) {
                                favoritesOnly = false
                                selectedCategoryId = nil
                                reloadChannels()
                            }
                            chipButton(title: "★ Favoriler", active: favoritesOnly) {
                                favoritesOnly.toggle()
                                if favoritesOnly { selectedCategoryId = nil }
                                reloadChannels()
                            }
                            ForEach(categories) { cat in
                                chipButton(title: "\(cat.name) (\(cat.itemCount))", active: selectedCategoryId == cat.categoryId && !favoritesOnly) {
                                    favoritesOnly = false
                                    selectedCategoryId = cat.categoryId
                                    reloadChannels()
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                    .background(NoirTheme.bgElevated)

                    Divider().background(NoirTheme.hairline)

                    // Kanal listesi
                    if channels.isEmpty {
                        Spacer()
                        Text(appState.sources.isEmpty ? "Henüz IPTV kaynağı eklenmedi." : "Kanal bulunamadı.")
                            .foregroundStyle(NoirTheme.muted)
                        Spacer()
                    } else {
                        List {
                            ForEach(channels) { ch in
                                Button {
                                    appState.playItem(ch, liveChannelList: channels)
                                } label: {
                                    HStack(spacing: 12) {
                                        PosterImage(urlString: ch.logoURL, title: ch.name, contentMode: .fit)
                                            .frame(width: 44, height: 44)
                                            .background(NoirTheme.bgElevated, in: RoundedRectangle(cornerRadius: 8))

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(ch.name)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(NoirTheme.text)
                                                .lineLimit(1)
                                            Text(ch.categoryName)
                                                .font(.caption)
                                                .foregroundStyle(NoirTheme.muted)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        if ch.isFavorite {
                                            Image(systemName: "star.fill")
                                                .font(.caption)
                                                .foregroundStyle(NoirTheme.imdb)
                                        }
                                        Image(systemName: "play.circle.fill")
                                            .font(.title3)
                                            .foregroundStyle(NoirTheme.brandBright)
                                    }
                                    .padding(.vertical, 4)
                                }
                                .listRowBackground(NoirTheme.bg)
                                .contextMenu {
                                    Button {
                                        appState.toggleFavorite(ch)
                                    } label: {
                                        Label(ch.isFavorite ? "Favoriden Çıkar" : "Favorilere Ekle", systemImage: ch.isFavorite ? "star.slash" : "star")
                                    }
                                    Button {
                                        appState.addToMultiview(ch)
                                    } label: {
                                        Label("Multiview'a Ekle (\(appState.multiviewChannels.count)/4)", systemImage: "square.grid.2x2")
                                    }
                                }
                            }
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                        .scrollDismissesKeyboard(.interactively)
                    }
                }
            }
            .navigationTitle("Canlı TV")
            .searchable(text: $searchText, prompt: "Kanal ara...")
            .onChange(of: searchText) { _ in reloadChannels() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        if !appState.multiviewChannels.isEmpty {
                            Button {
                                appState.isMultiviewPresented = true
                            } label: {
                                Label("\(appState.multiviewChannels.count)", systemImage: "square.grid.2x2.fill")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(NoirTheme.brandCyan)
                            }
                        }
                        Button {
                            showCategoryManager = true
                        } label: {
                            Image(systemName: "line.3.horizontal.decrease.circle")
                                .foregroundStyle(NoirTheme.brandBright)
                        }
                    }
                }
            }
            .sheet(isPresented: $showCategoryManager) {
                CategoryManagerSheet(kind: .live) {
                    reloadAll()
                }
            }
            .onAppear { reloadAll() }
            .onChange(of: appState.catalogRevision) { _ in reloadAll() }
        }
    }

    private func chipButton(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(active ? .white : NoirTheme.textSoft)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(active ? AnyShapeStyle(NoirTheme.brandGradient) : AnyShapeStyle(NoirTheme.surface), in: Capsule())
                .overlay(Capsule().stroke(active ? Color.clear : NoirTheme.border, lineWidth: 1))
        }
    }

    private func reloadAll() {
        categories = appState.db.getCategories(kind: .live, includeHidden: false)
        reloadChannels()
    }

    private func reloadChannels() {
        channels = appState.db.queryLiveItems(
            categoryId: selectedCategoryId,
            search: searchText,
            favoritesOnly: favoritesOnly,
            limit: 600
        )
    }
}

// MARK: - Kategori Gizleme & "Sadece TR Göster" Sheet'i

struct CategoryManagerSheet: View {
    @EnvironmentObject var appState: AppState
    let kind: ContentKind
    let onDone: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var allCategories: [Category] = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        appState.db.applyOnlyTurkishCategoriesFilter(kind: kind)
                        load()
                        appState.catalogRevision += 1
                    } label: {
                        Label("🇹🇷 Sadece TR Göster", systemImage: "sparkles")
                            .foregroundStyle(NoirTheme.brandCyan)
                    }
                    Button {
                        appState.db.showAllCategories(kind: kind)
                        load()
                        appState.catalogRevision += 1
                    } label: {
                        Label("Tüm Kategorileri Göster", systemImage: "eye")
                            .foregroundStyle(NoirTheme.text)
                    }
                }

                Section("Kategoriler (\(allCategories.count))") {
                    ForEach(allCategories) { cat in
                        Toggle(isOn: Binding(
                            get: { !cat.isHidden },
                            set: { visible in
                                appState.db.setCategoryHidden(sourceId: cat.sourceId, kind: kind, categoryId: cat.categoryId, hidden: !visible)
                                load()
                                appState.catalogRevision += 1
                            }
                        )) {
                            VStack(alignment: .leading) {
                                Text(cat.name)
                                Text("\(cat.itemCount) öğe").font(.caption2).foregroundStyle(NoirTheme.muted)
                            }
                        }
                    }
                }
            }
            .navigationTitle("\(kind.displayTitle) Kategorileri")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bitti") {
                        onDone()
                        dismiss()
                    }
                }
            }
            .onAppear { load() }
        }
    }

    private func load() {
        allCategories = appState.db.getCategories(kind: kind, includeHidden: true)
    }
}
