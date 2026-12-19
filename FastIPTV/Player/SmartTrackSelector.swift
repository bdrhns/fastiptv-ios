import Foundation

struct SmartTrackChoice {
    let audioIndex: Int?
    let subIndex: Int? // -1 = kapalı
    let reason: String
}

/// Windows `player.py` (`choose_smart_tracks`) birebir karşılığı.
enum SmartTrackSelector {
    private static let trCodes: Set<String> = ["tur", "tr", "trk", "turkish", "türkçe", "turkce"]
    private static let enCodes: Set<String> = ["eng", "en", "english"]
    private static let trRegex = try! NSRegularExpression(
        pattern: "(?:^|[\\s\\[\\(\\-_:/|])(turkish|türkçe|turkce|tur|tr)(?:$|[\\s\\]\\)\\-_:/|])",
        options: .caseInsensitive
    )
    private static let enRegex = try! NSRegularExpression(
        pattern: "(?:^|[\\s\\[\\(\\-_:/|])(english|eng|en)(?:$|[\\s\\]\\)\\-_:/|])",
        options: .caseInsensitive
    )
    private static let origRegex = try! NSRegularExpression(pattern: "(orig|original|orijinal|orjinal)", options: .caseInsensitive)
    private static let dubRegex = try! NSRegularExpression(pattern: "(dub|dublaj|seslendirme)", options: .caseInsensitive)

    private static func matches(_ regex: NSRegularExpression, in text: String) -> Bool {
        guard !text.isEmpty else { return false }
        let r = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, range: r) != nil
    }

    static func isTurkish(_ track: TrackInfo) -> Bool {
        let lang = track.lang.trimmingCharacters(in: .whitespaces).lowercased()
        if trCodes.contains(lang) { return true }
        return matches(trRegex, in: track.title)
    }

    static func isEnglish(_ track: TrackInfo) -> Bool {
        let lang = track.lang.trimmingCharacters(in: .whitespaces).lowercased()
        if enCodes.contains(lang) { return true }
        return matches(enRegex, in: track.title)
    }

    static func isForced(_ track: TrackInfo) -> Bool {
        if track.isForced { return true }
        let low = track.title.lowercased()
        return low.contains("forced") || low.contains("zorunlu")
    }

    static func choose(
        audioTracks: [TrackInfo],
        subTracks: [TrackInfo],
        kind: String,
        mode: TrackSelectionMode,
        savedAudioAid: Int,
        savedSubSid: Int
    ) -> SmartTrackChoice {
        if kind == "live" {
            return SmartTrackChoice(audioIndex: nil, subIndex: -1, reason: "live_default")
        }

        let audioIds = Set(audioTracks.map { $0.id })
        let subIds = Set(subTracks.map { $0.id })

        // 1. Kullanıcının bu içerik için daha önce manuel kaydettiği seçim
        if audioIds.contains(savedAudioAid) || subIds.contains(savedSubSid) || savedSubSid == -1 {
            let aid = audioIds.contains(savedAudioAid) ? savedAudioAid : nil
            let sid: Int? = (savedSubSid == -1) ? -1 : (subIds.contains(savedSubSid) ? savedSubSid : nil)
            return SmartTrackChoice(audioIndex: aid, subIndex: sid, reason: "saved_user_choice")
        }

        // 2. Ses seçimi
        let trAudios = audioTracks.filter { isTurkish($0) }
        let nonTrAudios = audioTracks.filter { !isTurkish($0) }
        var chosenAudio: TrackInfo?

        if mode == .trDubPreferred {
            chosenAudio = trAudios.first ?? audioTracks.first
        } else {
            let origMarked = audioTracks.filter { matches(origRegex, in: $0.title) }
            if let firstOrig = origMarked.first {
                chosenAudio = firstOrig
            } else if !nonTrAudios.isEmpty {
                let nonDub = nonTrAudios.filter { !matches(dubRegex, in: $0.title) }
                let pool = nonDub.isEmpty ? nonTrAudios : nonDub
                chosenAudio = pool.first(where: { $0.isDefault }) ?? pool.first
            } else {
                chosenAudio = audioTracks.first
            }
        }

        let aidVal = chosenAudio?.id
        let audioIsTr = chosenAudio.map { isTurkish($0) } ?? false

        // 3. Seçili ses zaten Türkçe ise otomatik altyazı açma
        if audioIsTr {
            return SmartTrackChoice(audioIndex: aidVal, subIndex: -1, reason: "turkish_audio_no_sub")
        }

        // 4. Türkçe altyazı (önce normal, yoksa forced)
        let trSubs = subTracks.filter { isTurkish($0) }
        if !trSubs.isEmpty {
            let picked = trSubs.first(where: { !isForced($0) }) ?? trSubs[0]
            return SmartTrackChoice(audioIndex: aidVal, subIndex: picked.id, reason: "orig_audio_tr_sub")
        }

        // 5. İngilizce altyazı fallback
        let enSubs = subTracks.filter { isEnglish($0) }
        if !enSubs.isEmpty {
            let picked = enSubs.first(where: { !isForced($0) }) ?? enSubs[0]
            return SmartTrackChoice(audioIndex: aidVal, subIndex: picked.id, reason: "orig_audio_en_sub_fallback")
        }

        return SmartTrackChoice(audioIndex: aidVal, subIndex: -1, reason: "no_matching_sub")
    }
}
