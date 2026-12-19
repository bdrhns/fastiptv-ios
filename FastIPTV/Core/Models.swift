import Foundation

// MARK: - Temel Enum'lar

enum ContentKind: String, Codable, CaseIterable, Hashable {
    case live
    case movie
    case series

    var displayTitle: String {
        switch self {
        case .live: return "Canlı TV"
        case .movie: return "Filmler"
        case .series: return "Diziler"
        }
    }
}

enum SourceType: String, Codable {
    case xtream
    case m3u
}

enum TrackSelectionMode: String, Codable, CaseIterable, Identifiable {
    case origAudioTrSub = "orig_audio_tr_sub"
    case trDubPreferred = "tr_dub_preferred"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .origAudioTrSub: return "Orijinal Ses + TR Altyazı"
        case .trDubPreferred: return "Türkçe Dublaj Öncelikli"
        }
    }
}

enum PlaybackProfile: String, Codable, CaseIterable, Identifiable {
    case ultraLow = "ultra_low"
    case balanced = "balanced"
    case zeroBuffer = "zero_buffer"
    case vod = "vod"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .ultraLow: return "Ultra Düşük Gecikme"
        case .balanced: return "Dengeli-Hızlı"
        case .zeroBuffer: return "Sıfır Donma"
        case .vod: return "Film / Dizi"
        }
    }

    var shortLabel: String {
        switch self {
        case .ultraLow: return "⚡ Düşük Gecikme"
        case .balanced: return "⚖️ Dengeli"
        case .zeroBuffer: return "🛡️ Sıfır Donma"
        case .vod: return "🎬 VOD"
        }
    }

    var descriptionText: String {
        switch self {
        case .ultraLow: return "Canlı maç/yayın için minimum önbellek (~600ms)"
        case .balanced: return "2.5 sn önbellek ile hız ve kararlılık dengesi"
        case .zeroBuffer: return "Zayıf/dalgalı sunucular için yüksek tampon (8 sn)"
        case .vod: return "Film/dizi için akıcı sarma ve büyük önbellek"
        }
    }

    /// VLC `network-caching` değeri (milisaniye)
    var networkCachingMs: Int {
        switch self {
        case .ultraLow: return 650
        case .balanced: return 2500
        case .zeroBuffer: return 8000
        case .vod: return 5000
        }
    }

    static var liveProfiles: [PlaybackProfile] {
        [.ultraLow, .balanced, .zeroBuffer]
    }
}

enum DiscoverySort: String, CaseIterable, Identifiable {
    case rating
    case added
    case year
    case name

    var id: String { rawValue }

    var label: String {
        switch self {
        case .rating: return "Puan (IMDb)"
        case .added: return "Yeni Eklenen"
        case .year: return "Yıl (Yeni)"
        case .name: return "Alfabetik"
        }
    }

    func next() -> DiscoverySort {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

// MARK: - Veritabanı & Domain Modelleri

struct IPTVSource: Identifiable, Hashable {
    let id: Int64
    var name: String
    var sourceType: SourceType
    var serverURL: String
    var username: String
    var password: String
    var isActive: Bool
    var lastSyncAt: Double
    var metaJSON: String
}

struct Category: Identifiable, Hashable {
    var id: String { "\(sourceId):\(kind.rawValue):\(categoryId)" }
    let sourceId: Int64
    let kind: ContentKind
    let categoryId: String
    let name: String
    let sortOrder: Int
    var isHidden: Bool
    var customGroup: String
    var itemCount: Int
}

struct MediaItem: Identifiable, Hashable {
    var id: String { itemKey }
    let dbId: Int64
    let sourceId: Int64
    let kind: ContentKind
    let remoteId: String
    let itemKey: String
    let categoryId: String
    let categoryName: String
    let name: String
    let streamURL: String
    let containerExt: String
    let logoURL: String
    let rating: String
    let year: String
    let languageTag: String
    let hasTrSupport: Bool
    let isForeignDub: Bool
    let plot: String
    let epgId: String
    let addedTs: Int64

    // Zenginleştirilmiş Meta & Kullanıcı Durumu
    var isFavorite: Bool = false
    var isWatchlist: Bool = false
    var progress: Double = 0.0
    var subtitleHint: String = ""
    var similarityReason: String = ""

    var tmdbId: Int = 0
    var imdbId: String = ""
    var titleClean: String = ""
    var originalTitle: String = ""
    var releaseYear: Int = 0
    var runtimeMin: Int = 0
    var tmdbRating: Double = 0
    var tmdbVotes: Int = 0
    var imdbRating: Double = 0
    var imdbVotes: Int = 0
    var lbRating: Double = 0
    var lbVotes: Int = 0
    var reliableRating: Double = 0
    var reliableVotes: Int = 0
    var bayesianScore: Double = 0
    var genres: [String] = []
    var directors: [String] = []
    var cast: [String] = []
    var collectionName: String = ""
    var overview: String = ""
    var posterURL: String = ""
    var backdropURL: String = ""
    var originalLang: String = ""

    var displayTitle: String {
        titleClean.isEmpty ? name : titleClean
    }

    var effectivePoster: String {
        posterURL.isEmpty ? logoURL : posterURL
    }

    var effectiveOverview: String {
        overview.isEmpty ? plot : overview
    }

    var effectiveYear: Int {
        if releaseYear > 0 { return releaseYear }
        if let y = Int(year.prefix(4)), y >= 1900 { return y }
        return 0
    }

    var validImdb: Bool { imdbRating > 0 && imdbVotes >= 200 }
    var validLb: Bool { lbRating > 0 && lbVotes >= 100 }
    var validTmdb: Bool { tmdbRating > 0 && tmdbVotes >= 50 }

    var imdbBadgeText: String {
        if validImdb { return String(format: "IMDb %.1f", imdbRating) }
        if validTmdb { return String(format: "★ %.1f", tmdbRating) }
        return ""
    }

    var lbBadgeText: String {
        validLb ? String(format: "LB %.1f", lbRating) : ""
    }

    var shortMetaLine: String {
        var parts: [String] = []
        if effectiveYear > 0 { parts.append("\(effectiveYear)") }
        if runtimeMin > 0 { parts.append("\(runtimeMin) dk") }
        if !genres.isEmpty { parts.append(genres.prefix(3).joined(separator: " · ")) }
        return parts.joined(separator: "  •  ")
    }
}

struct Episode: Identifiable, Hashable {
    var id: String { "\(sourceId):\(seriesRemoteId):\(episodeRemoteId)" }
    let sourceId: Int64
    let seriesRemoteId: String
    let episodeRemoteId: String
    let seasonNum: Int
    let episodeNum: Int
    let title: String
    let containerExt: String
    let durationSec: Int
    let plot: String
    let stillURL: String
    let streamURL: String
}

struct WatchHistoryEntry: Identifiable, Hashable {
    var id: String { contentKey }
    let contentKey: String
    let sourceId: Int64
    let kind: String // "live" | "movie" | "episode"
    let itemRemoteId: String
    let episodeRemoteId: String
    let seasonNum: Int
    let episodeNum: Int
    let title: String
    let subtitleText: String
    let logoURL: String
    let positionSec: Double
    let durationSec: Double
    let audioAid: Int
    let subSid: Int
    let updatedAt: Double

    var progress: Double {
        durationSec > 0 ? min(1.0, max(0.0, positionSec / durationSec)) : 0.0
    }
}

struct MediaMeta: Hashable {
    let itemKey: String
    var tmdbId: Int = 0
    var imdbId: String = ""
    var titleClean: String = ""
    var originalTitle: String = ""
    var releaseYear: Int = 0
    var runtimeMin: Int = 0
    var tmdbRating: Double = 0
    var tmdbVotes: Int = 0
    var imdbRating: Double = 0
    var imdbVotes: Int = 0
    var lbRating: Double = 0
    var lbVotes: Int = 0
    var lbURL: String = ""
    var reliableRating: Double = 0
    var reliableVotes: Int = 0
    var bayesianScore: Double = 0
    var genres: [String] = []
    var directors: [String] = []
    var cast: [String] = []
    var collectionName: String = ""
    var overview: String = ""
    var posterURL: String = ""
    var backdropURL: String = ""
    var originalLang: String = ""
    var similarTmdbIds: [Int] = []
    var provider: String = ""
}

struct EPGProgram: Identifiable, Hashable {
    var id: String { "\(startTs)-\(title)" }
    let title: String
    let description: String
    let startTs: Int
    let stopTs: Int
    let startHHMM: String
    let stopHHMM: String
    let isNow: Bool
    let progress: Double
}

// MARK: - Vitrin & Kürasyon Modelleri

struct ShowcaseShelf: Identifiable {
    let id: String
    let title: String
    let kicker: String
    let items: [MediaItem]
    let ranked: Bool
    let showReason: Bool
    let actionGenre: String?
}

struct CuratedListCard: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let kicker: String
    let count: Int
    let posters: [String]
    let targetType: String // "top100" | "directors" | "grid"
}

struct FacetCount: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let count: Int
    var posters: [String] = []
}

// MARK: - Oynatıcı İzleri & İstek

struct TrackInfo: Identifiable, Hashable {
    let id: Int
    let type: String // "audio" | "sub"
    let lang: String
    let title: String
    let isDefault: Bool
    let isForced: Bool

    var displayLabel: String {
        var parts: [String] = ["#\(id)"]
        if !lang.isEmpty { parts.append("[\(lang.uppercased())]") }
        if !title.isEmpty {
            parts.append(title)
        } else if lang.isEmpty {
            parts.append("Parça \(id)")
        }
        if isForced { parts.append("• Zorunlu") }
        return parts.joined(separator: " ")
    }
}

struct PlaybackRequest: Identifiable, Hashable {
    let id = UUID()
    let sourceId: Int64
    let kind: String // "live" | "movie" | "episode"
    let itemRemoteId: String
    let episodeRemoteId: String
    let seasonNum: Int
    let episodeNum: Int
    let title: String
    let subtitleText: String
    let logoURL: String
    let url: String
    let isCustomURL: Bool
    let startSec: Double
    let savedAudioAid: Int
    let savedSubSid: Int
    let liveChannelList: [MediaItem]
}

// MARK: - Anahtar Yardımcıları

func makeItemKey(sourceId: Int64, kind: ContentKind, remoteId: String) -> String {
    "\(sourceId):\(kind.rawValue):\(remoteId)"
}

func makeContentKey(sourceId: Int64, kind: String, itemRemoteId: String, episodeRemoteId: String = "") -> String {
    if kind == "episode", !episodeRemoteId.isEmpty {
        return "\(sourceId):episode:\(itemRemoteId):\(episodeRemoteId)"
    }
    return "\(sourceId):\(kind):\(itemRemoteId)"
}

func formatDuration(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "00:00" }
    let total = Int(seconds)
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    if h > 0 {
        return String(format: "%d:%02d:%02d", h, m, s)
    }
    return String(format: "%02d:%02d", m, s)
}

func formatVotes(_ votes: Int) -> String {
    if votes >= 1_000_000 {
        return String(format: "%.1fM", Double(votes) / 1_000_000.0)
    }
    if votes >= 1_000 {
        return String(format: "%.0fK", Double(votes) / 1_000.0)
    }
    return votes > 0 ? "\(votes)" : ""
}
