import SwiftUI

/// Windows `DirectorsPage.qml` karşılığı: Yönetmen filmografileri ve film serileri.
struct DirectorsView: View {
    @EnvironmentObject var appState: AppState
    let kind: ContentKind

    @State private var directors: [FacetCount] = []
    @State private var collections: [FacetCount] = []
    @State private var selectedGroupTitle: String? = nil
    @State private var groupItems: [MediaItem] = []
    @State private var selectedItem: MediaItem?

    var body: some View {
        ZStack {
            NoirTheme.bg.ignoresSafeArea()

            if let title = selectedGroupTitle {
                VStack(spacing: 0) {
                    HStack {
                        Button {
                            selectedGroupTitle = nil
                        } label: {
                            Label("Geri", systemImage: "chevron.left")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(NoirTheme.brandCyan)
                        }
                        Spacer()
                        Text(title).font(.headline).foregroundStyle(NoirTheme.text)
                        Spacer()
                    }
                    .padding(14)
                    .background(NoirTheme.bgElevated)

                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 12)], spacing: 16) {
                            ForEach(groupItems) { item in
                                Button { selectedItem = item } label: {
                                    CinemaCardView(item: item, width: 112)
                                }
                            }
                        }
                        .padding(16)
                    }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if !directors.isEmpty {
                            SectionHeaderView(kicker: "FİLMOGRAFİ", title: "Popüler Yönetmenler")
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                                ForEach(directors.prefix(40)) { dir in
                                    Button {
                                        selectedGroupTitle = dir.name
                                        groupItems = appState.db.queryDiscoveryItems(kind: kind, director: dir.name, sortBy: .rating, limit: 100)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            CollagePosterView(posters: dir.posters, fallbackTitle: dir.name)
                                            Text(dir.name).font(.subheadline.weight(.bold)).foregroundStyle(NoirTheme.text).lineLimit(1)
                                            Text("\(dir.count) yapım").font(.caption2).foregroundStyle(NoirTheme.muted)
                                        }
                                        .padding(10)
                                        .background(NoirTheme.surface, in: RoundedRectangle(cornerRadius: NoirTheme.radiusLg))
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                        }

                        if !collections.isEmpty {
                            SectionHeaderView(kicker: "KOLEKSİYONLAR", title: "Film Serileri")
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                                ForEach(collections.prefix(40)) { col in
                                    Button {
                                        selectedGroupTitle = col.name
                                        groupItems = appState.db.queryDiscoveryItems(kind: kind, collection: col.name, sortBy: .year, limit: 100)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            CollagePosterView(posters: col.posters, fallbackTitle: col.name)
                                            Text(col.name).font(.subheadline.weight(.bold)).foregroundStyle(NoirTheme.text).lineLimit(1)
                                            Text("\(col.count) film").font(.caption2).foregroundStyle(NoirTheme.muted)
                                        }
                                        .padding(10)
                                        .background(NoirTheme.surface, in: RoundedRectangle(cornerRadius: NoirTheme.radiusLg))
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                        }

                        if directors.isEmpty && collections.isEmpty {
                            Text("Yönetmen ve seri verileri için Ayarlar'dan TMDB API Anahtarı girip Katalog Zenginleştirme çalıştırın.")
                                .font(.subheadline)
                                .foregroundStyle(NoirTheme.muted)
                                .multilineTextAlignment(.center)
                                .padding(32)
                        }
                    }
                    .padding(.vertical, 16)
                }
            }
        }
        .navigationTitle("Yönetmenler & Seriler")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $selectedItem) { item in
            DetailView(item: item)
        }
        .onAppear {
            let facets = appState.db.getDiscoveryFacets(kind: kind)
            directors = facets.directors
            collections = facets.collections
        }
    }
}
