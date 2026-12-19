import SwiftUI

/// Windows `Top100Page.qml` karşılığı: Tür filtreli güvenilir Top 100 sıralaması.
struct Top100View: View {
    @EnvironmentObject var appState: AppState
    let kind: ContentKind

    @State private var genres: [FacetCount] = []
    @State private var selectedGenre: String = ""
    @State private var items: [MediaItem] = []
    @State private var selectedItem: MediaItem?

    var body: some View {
        ZStack {
            NoirTheme.bg.ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        genreChip("Tümü", active: selectedGenre.isEmpty) {
                            selectedGenre = ""
                            reload()
                        }
                        ForEach(genres.prefix(15)) { g in
                            genreChip(g.name, active: selectedGenre == g.name) {
                                selectedGenre = g.name
                                reload()
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
                .background(NoirTheme.bgElevated)

                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                            Button { selectedItem = item } label: {
                                HStack(spacing: 12) {
                                    Text("#\(idx + 1)")
                                        .font(.headline.monospacedDigit())
                                        .foregroundStyle(idx < 3 ? NoirTheme.imdb : NoirTheme.brandCyan)
                                        .frame(width: 38)

                                    PosterImage(urlString: item.effectivePoster, title: item.displayTitle)
                                        .frame(width: 52, height: 76)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.displayTitle)
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(NoirTheme.text)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        if !item.shortMetaLine.isEmpty {
                                            Text(item.shortMetaLine)
                                                .font(.caption2)
                                                .foregroundStyle(NoirTheme.muted)
                                                .lineLimit(1)
                                        }
                                        HStack(spacing: 6) {
                                            if !item.imdbBadgeText.isEmpty {
                                                Text(item.imdbBadgeText)
                                                    .font(.caption2.weight(.bold))
                                                    .foregroundStyle(.black)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(NoirTheme.imdb, in: Capsule())
                                            }
                                            if item.reliableVotes > 0 {
                                                Text("\(formatVotes(item.reliableVotes)) oy")
                                                    .font(.caption2)
                                                    .foregroundStyle(NoirTheme.dim)
                                            }
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(10)
                                .background(NoirTheme.surface, in: RoundedRectangle(cornerRadius: NoirTheme.radiusMd))
                                .overlay(RoundedRectangle(cornerRadius: NoirTheme.radiusMd).stroke(NoirTheme.border, lineWidth: 1))
                            }
                        }
                    }
                    .padding(14)
                }
            }
        }
        .navigationTitle("Top 100 • \(kind.displayTitle)")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $selectedItem) { item in
            DetailView(item: item)
        }
        .onAppear {
            genres = appState.db.getDiscoveryFacets(kind: kind).genres
            reload()
        }
    }

    private func genreChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(active ? .white : NoirTheme.textSoft)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(active ? AnyShapeStyle(NoirTheme.brandGradient) : AnyShapeStyle(NoirTheme.surface), in: Capsule())
        }
    }

    private func reload() {
        items = appState.db.getTop100(kind: kind, genre: selectedGenre)
    }
}
