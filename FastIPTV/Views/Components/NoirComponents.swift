import SwiftUI

// MARK: - Afiş Görseli (Monogram Fallback ile)

struct PosterImage: View {
    let urlString: String
    let title: String
    var contentMode: ContentMode = .fill

    var body: some View {
        if let url = URL(string: urlString), !urlString.isEmpty {
            AsyncImage(url: url, transaction: Transaction(animation: .easeIn(duration: 0.18))) { phase in
                switch phase {
                case .success(let img):
                    img
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                case .failure, .empty:
                    placeholder
                @unknown default:
                    placeholder
                }
            }
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [NoirTheme.surface, NoirTheme.brandDeep],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Text(NoirTheme.monogram(title))
                .font(.title3.weight(.bold))
                .foregroundStyle(NoirTheme.brandBright.opacity(0.75))
        }
    }
}

// MARK: - CinemaCard (Windows CinemaCard.qml karşılığı)

struct CinemaCardView: View {
    let item: MediaItem
    var width: CGFloat = 128
    var rank: Int? = nil
    var showReason: Bool = false

    private var posterHeight: CGFloat { width * 1.48 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                PosterImage(urlString: item.effectivePoster, title: item.displayTitle)
                    .frame(width: width, height: posterHeight)
                    .clipped()

                // Alt gradient & ilerleme çubuğu
                VStack {
                    Spacer()
                    LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 44)
                }

                // Sol üst: Sıralama veya Puan rozeti
                HStack(spacing: 4) {
                    if let rank = rank {
                        Text("#\(rank)")
                            .font(.caption2.weight(.black))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(NoirTheme.brandGradient, in: RoundedRectangle(cornerRadius: 5))
                    }
                    if !item.imdbBadgeText.isEmpty {
                        Text(item.imdbBadgeText)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(NoirTheme.imdb, in: RoundedRectangle(cornerRadius: 5))
                    }
                    Spacer()
                    if item.isWatchlist {
                        Image(systemName: "bookmark.fill")
                            .font(.caption2)
                            .foregroundStyle(NoirTheme.brandCyan)
                            .padding(5)
                            .background(.black.opacity(0.65), in: Circle())
                    }
                }
                .padding(6)

                // Alt ilerleme çubuğu (Kaldığın Yerden Devam)
                if item.progress > 0.02 {
                    VStack {
                        Spacer()
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.25))
                                Capsule()
                                    .fill(NoirTheme.brandGradient)
                                    .frame(width: geo.size.width * min(1, max(0, item.progress)))
                            }
                        }
                        .frame(height: 4)
                        .padding(.horizontal, 6)
                        .padding(.bottom, 6)
                    }
                }
            }
            .frame(width: width, height: posterHeight)
            .clipShape(RoundedRectangle(cornerRadius: NoirTheme.radiusMd))
            .overlay(
                RoundedRectangle(cornerRadius: NoirTheme.radiusMd)
                    .stroke(NoirTheme.border, lineWidth: 1)
            )

            Text(item.displayTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(NoirTheme.text)
                .lineLimit(2)
                .frame(width: width, alignment: .leading)

            let sub: String = {
                if showReason && !item.similarityReason.isEmpty { return item.similarityReason }
                if !item.subtitleHint.isEmpty { return item.subtitleHint }
                if item.effectiveYear > 0 { return "\(item.effectiveYear)" }
                return item.categoryName
            }()
            if !sub.isEmpty {
                Text(sub)
                    .font(.caption2)
                    .foregroundStyle(NoirTheme.muted)
                    .lineLimit(1)
                    .frame(width: width, alignment: .leading)
            }
        }
    }
}

// MARK: - Bölüm Başlığı (SectionHeader.qml karşılığı)

struct SectionHeaderView: View {
    let kicker: String
    let title: String
    var actionTitle: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                if !kicker.isEmpty {
                    Text(kicker)
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.2)
                        .foregroundStyle(NoirTheme.brandCyan)
                }
                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(NoirTheme.text)
            }
            Spacer()
            if let actionTitle = actionTitle, let onAction = onAction {
                Button(actionTitle, action: onAction)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(NoirTheme.brandBright)
            }
        }
        .padding(.horizontal, 16)
    }
}

// MARK: - 4'lü Letterboxd Kolaj Afişi (Listeler sayfası için)

struct CollagePosterView: View {
    let posters: [String]
    let fallbackTitle: String

    var body: some View {
        HStack(spacing: 2) {
            if posters.isEmpty {
                PosterImage(urlString: "", title: fallbackTitle)
            } else {
                ForEach(Array(posters.prefix(4).enumerated()), id: \.offset) { _, url in
                    PosterImage(urlString: url, title: fallbackTitle)
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                        .clipped()
                }
            }
        }
        .frame(height: 112)
        .clipShape(RoundedRectangle(cornerRadius: NoirTheme.radiusMd))
        .overlay(
            RoundedRectangle(cornerRadius: NoirTheme.radiusMd)
                .stroke(NoirTheme.border, lineWidth: 1)
        )
    }
}
