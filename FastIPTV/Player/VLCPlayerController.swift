import AVFoundation
import Foundation
import MediaPlayer
import MobileVLCKit
import SwiftUI

enum VideoAspectMode: String, CaseIterable {
    case fit = "Sığdır"
    case fill = "Doldur"
    case ratio16x9 = "16:9"
    case ratio4x3 = "4:3"

    func next() -> VideoAspectMode {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

/// `MobileVLCKit` tabanlı düşük gecikmeli, donanım hızlandırmalı (VideoToolbox),
/// akıllı ses/altyazı seçicili ve otomatik `.ts`↔`.m3u8` failover destekli oynatıcı denetleyicisi.
@MainActor
final class VLCPlayerController: NSObject, ObservableObject {
    let mediaPlayer = VLCMediaPlayer()

    @Published var isPlaying = false
    @Published var isBuffering = true
    @Published var currentTimeSec: Double = 0
    @Published var durationSec: Double = 0
    @Published var playbackRate: Float = 1.0
    @Published var audioTracks: [TrackInfo] = []
    @Published var subTracks: [TrackInfo] = []
    @Published var selectedAudioIndex: Int = -1
    @Published var selectedSubIndex: Int = -1
    @Published var subDelaySec: Double = 0.0
    @Published var statusBanner: String = ""
    @Published var currentEPG: [EPGProgram] = []
    @Published var liveProfile: PlaybackProfile = .ultraLow
    @Published var aspectMode: VideoAspectMode = .fit
    @Published var volumeLevel: Double = 1.0
    @Published var activeRequest: PlaybackRequest?

    private var trackMode: TrackSelectionMode = .origAudioTrSub
    private var tracksAppliedForCurrent = false
    private var didSeekInitial = false
    private var failoverAttempted = false
    private var currentLiveFormat = "ts"
    private var lastProgressSaveAt: Date = .distantPast
    private var playStartedAt: Date = .distantPast
    private var stalledTimer: Timer?
    private var activeCropPtr: UnsafeMutablePointer<CChar>?
    private var activeAspectPtr: UnsafeMutablePointer<CChar>?

    override init() {
        super.init()
        mediaPlayer.delegate = self
        configureAudioSession()
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay])
        try? session.setActive(true)
    }

    func attachDrawable(_ view: UIView) {
        mediaPlayer.drawable = view
    }

    func play(request: PlaybackRequest, liveProfile: PlaybackProfile, trackMode: TrackSelectionMode) {
        self.activeRequest = request
        self.liveProfile = liveProfile
        self.trackMode = trackMode
        self.tracksAppliedForCurrent = false
        self.didSeekInitial = false
        self.failoverAttempted = false
        self.currentLiveFormat = request.url.lowercased().hasSuffix(".m3u8") ? "m3u8" : "ts"
        self.subDelaySec = 0.0
        self.audioTracks = []
        self.subTracks = []
        self.currentEPG = []
        self.statusBanner = ""
        self.isBuffering = true
        self.playStartedAt = Date()

        startStream(urlString: request.url, isLive: request.kind == "live")
        updateNowPlaying(title: request.title, subtitle: request.subtitleText)

        if request.kind == "live" {
            fetchEPGForCurrent(request: request)
            startFailoverWatchdog()
        } else {
            stalledTimer?.invalidate()
        }
    }

    private func startStream(urlString: String, isLive: Bool) {
        guard let url = URL(string: urlString) else {
            statusBanner = "Geçersiz yayın adresi"
            return
        }
        let profile: PlaybackProfile = isLive ? liveProfile : .vod
        let media = VLCMedia(url: url)
        media.addOptions([
            "network-caching": profile.networkCachingMs,
            "live-caching": profile.networkCachingMs,
            "file-caching": profile.networkCachingMs,
            "clock-jitter": 0,
            "clock-synchro": 0,
            "http-reconnect": true,
            "http-user-agent": "FastIPTV/1.0 (iOS; MobileVLCKit)",
            "avcodec-hw": "videotoolbox",
        ])
        mediaPlayer.media = media
        mediaPlayer.rate = isLive ? 1.0 : playbackRate
        mediaPlayer.play()
    }

    func togglePlayPause() {
        if mediaPlayer.isPlaying {
            mediaPlayer.pause()
            isPlaying = false
        } else {
            mediaPlayer.play()
            isPlaying = true
        }
    }

    func stop() {
        saveProgressNow()
        stalledTimer?.invalidate()
        stalledTimer = nil
        mediaPlayer.stop()
        isPlaying = false
        isBuffering = false
    }

    func seek(to seconds: Double) {
        guard durationSec > 0 else { return }
        let clamped = max(0, min(durationSec, seconds))
        mediaPlayer.position = Float(clamped / durationSec)
        currentTimeSec = clamped
    }

    func jump(by seconds: Int32) {
        if seconds > 0 {
            mediaPlayer.jumpForward(seconds)
        } else {
            mediaPlayer.jumpBackward(abs(seconds))
        }
    }

    func setRate(_ rate: Float) {
        playbackRate = rate
        mediaPlayer.rate = rate
    }

    func setVolume(_ normalized: Double) {
        let clamped = max(0.0, min(1.0, normalized))
        volumeLevel = clamped
        mediaPlayer.audio?.volume = Int32((clamped * 100.0).rounded())
    }

    func setAspectMode(_ mode: VideoAspectMode) {
        aspectMode = mode
        if let p = activeCropPtr { free(p); activeCropPtr = nil }
        if let p = activeAspectPtr { free(p); activeAspectPtr = nil }
        mediaPlayer.videoCropGeometry = nil
        mediaPlayer.videoAspectRatio = nil

        switch mode {
        case .fit:
            break
        case .fill:
            let bounds = UIScreen.main.bounds
            let w = max(1, Int(bounds.width.rounded()))
            let h = max(1, Int(bounds.height.rounded()))
            let str = "\(w):\(h)"
            activeCropPtr = strdup(str)
            mediaPlayer.videoCropGeometry = activeCropPtr
        case .ratio16x9:
            activeAspectPtr = strdup("16:9")
            mediaPlayer.videoAspectRatio = activeAspectPtr
        case .ratio4x3:
            activeAspectPtr = strdup("4:3")
            mediaPlayer.videoAspectRatio = activeAspectPtr
        }
    }

    func setLiveProfile(_ profile: PlaybackProfile) {
        liveProfile = profile
        CatalogDB.shared.setSetting("live_profile", value: profile.rawValue)
        if let req = activeRequest, req.kind == "live" {
            statusBanner = "\(profile.shortLabel) uygulanıyor..."
            startStream(urlString: req.url, isLive: true)
        }
    }

    func selectAudioTrack(index: Int) {
        mediaPlayer.currentAudioTrackIndex = Int32(index)
        selectedAudioIndex = index
        persistTrackSelection()
    }

    func selectSubTrack(index: Int) {
        mediaPlayer.currentVideoSubTitleIndex = Int32(index)
        selectedSubIndex = index
        persistTrackSelection()
    }

    func adjustSubDelay(by deltaSec: Double) {
        subDelaySec = ((subDelaySec + deltaSec) * 10).rounded() / 10
        mediaPlayer.currentVideoSubTitleDelay = Int(subDelaySec * 1_000_000)
    }

    func resetSubDelay() {
        subDelaySec = 0
        mediaPlayer.currentVideoSubTitleDelay = 0
    }

    private func persistTrackSelection() {
        guard let req = activeRequest else { return }
        CatalogDB.shared.saveWatchProgress(
            sourceId: req.sourceId,
            kind: req.kind,
            itemRemoteId: req.itemRemoteId,
            episodeRemoteId: req.episodeRemoteId,
            seasonNum: req.seasonNum,
            episodeNum: req.episodeNum,
            title: req.title,
            subtitleText: req.subtitleText,
            logoURL: req.logoURL,
            positionSec: currentTimeSec,
            durationSec: durationSec,
            audioAid: selectedAudioIndex,
            subSid: selectedSubIndex
        )
    }

    func saveProgressNow() {
        guard let req = activeRequest else { return }
        if req.kind != "live" && currentTimeSec < 5 { return }
        lastProgressSaveAt = Date()
        CatalogDB.shared.saveWatchProgress(
            sourceId: req.sourceId,
            kind: req.kind,
            itemRemoteId: req.itemRemoteId,
            episodeRemoteId: req.episodeRemoteId,
            seasonNum: req.seasonNum,
            episodeNum: req.episodeNum,
            title: req.title,
            subtitleText: req.subtitleText,
            logoURL: req.logoURL,
            positionSec: currentTimeSec,
            durationSec: durationSec
        )
    }

    // MARK: - Akıllı Parça Okuma & Uygulama

    private func refreshAndApplyTracksIfNeeded() {
        let aIndexes = (mediaPlayer.audioTrackIndexes as? [NSNumber])?.map { $0.intValue } ?? []
        let aNames = (mediaPlayer.audioTrackNames as? [String]) ?? []
        var parsedAudio: [TrackInfo] = []
        for (i, idx) in aIndexes.enumerated() where idx >= 0 {
            let title = i < aNames.count ? aNames[i] : "Ses #\(idx)"
            parsedAudio.append(TrackInfo(id: idx, type: "audio", lang: "", title: title, isDefault: i == 0, isForced: false))
        }

        let sIndexes = (mediaPlayer.videoSubTitlesIndexes as? [NSNumber])?.map { $0.intValue } ?? []
        let sNames = (mediaPlayer.videoSubTitlesNames as? [String]) ?? []
        var parsedSubs: [TrackInfo] = []
        for (i, idx) in sIndexes.enumerated() where idx >= 0 {
            let title = i < sNames.count ? sNames[i] : "Altyazı #\(idx)"
            parsedSubs.append(TrackInfo(id: idx, type: "sub", lang: "", title: title, isDefault: false, isForced: title.lowercased().contains("forced")))
        }

        self.audioTracks = parsedAudio
        self.subTracks = parsedSubs
        self.selectedAudioIndex = Int(mediaPlayer.currentAudioTrackIndex)
        self.selectedSubIndex = Int(mediaPlayer.currentVideoSubTitleIndex)

        guard !tracksAppliedForCurrent, let req = activeRequest, (!parsedAudio.isEmpty || !parsedSubs.isEmpty) else {
            return
        }
        tracksAppliedForCurrent = true

        let choice = SmartTrackSelector.choose(
            audioTracks: parsedAudio,
            subTracks: parsedSubs,
            kind: req.kind,
            mode: trackMode,
            savedAudioAid: req.savedAudioAid,
            savedSubSid: req.savedSubSid
        )
        if let aid = choice.audioIndex {
            mediaPlayer.currentAudioTrackIndex = Int32(aid)
            selectedAudioIndex = aid
        }
        if let sid = choice.subIndex {
            mediaPlayer.currentVideoSubTitleIndex = Int32(sid)
            selectedSubIndex = sid
        }
    }

    // MARK: - Canlı TV Failover (.ts ↔ .m3u8) & Short EPG

    private func startFailoverWatchdog() {
        stalledTimer?.invalidate()
        stalledTimer = Timer.scheduledTimer(withTimeInterval: 9.0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.attemptLiveFailoverIfStalled()
            }
        }
    }

    private func attemptLiveFailoverIfStalled() {
        guard let req = activeRequest,
              req.kind == "live",
              !req.isCustomURL,
              !failoverAttempted,
              !isPlaying else { return }

        guard let src = CatalogDB.shared.getSource(id: req.sourceId), src.sourceType == .xtream else { return }
        failoverAttempted = true
        let nextFmt = currentLiveFormat == "m3u8" ? "ts" : "m3u8"
        currentLiveFormat = nextFmt
        let fallbackURL = XtreamClient.buildLiveURL(
            serverURL: src.serverURL,
            username: src.username,
            password: src.password,
            streamId: req.itemRemoteId,
            format: nextFmt
        )
        statusBanner = "Yayın yanıt vermedi → .\(nextFmt) yedeğine geçiliyor..."
        startStream(urlString: fallbackURL, isLive: true)
    }

    private func fetchEPGForCurrent(request: PlaybackRequest) {
        guard let src = CatalogDB.shared.getSource(id: request.sourceId), src.sourceType == .xtream else { return }
        let client = XtreamClient(serverURL: src.serverURL, username: src.username, password: src.password)
        Task {
            let programs = await client.fetchShortEPG(streamId: request.itemRemoteId, limit: 4)
            await MainActor.run {
                if self.activeRequest?.itemRemoteId == request.itemRemoteId {
                    self.currentEPG = programs
                }
            }
        }
    }

    private func updateNowPlaying(title: String, subtitle: String) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: subtitle.isEmpty ? "FastIPTV" : subtitle,
        ]
        if durationSec > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = durationSec
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTimeSec
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

extension VLCPlayerController: VLCMediaPlayerDelegate {
    nonisolated func mediaPlayerStateChanged(_ aNotification: Notification) {
        Task { @MainActor in
            switch mediaPlayer.state {
            case .playing:
                isPlaying = true
                isBuffering = false
                statusBanner = ""
                refreshAndApplyTracksIfNeeded()
                if let req = activeRequest, !didSeekInitial, req.kind != "live", req.startSec >= 5 {
                    let lenMs = Double(mediaPlayer.media?.length.intValue ?? 0)
                    if lenMs > 0 {
                        didSeekInitial = true
                        seek(to: req.startSec)
                    }
                }
            case .buffering, .opening:
                isBuffering = true
            case .paused:
                isPlaying = false
                isBuffering = false
                saveProgressNow()
            case .error:
                isPlaying = false
                isBuffering = false
                if activeRequest?.kind == "live" && !failoverAttempted {
                    attemptLiveFailoverIfStalled()
                } else {
                    statusBanner = "Yayın açılamadı. Tekrar deneyin."
                }
            case .ended, .stopped:
                isPlaying = false
                isBuffering = false
            default:
                break
            }
        }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        Task { @MainActor in
            let curMs = Double(mediaPlayer.time.intValue)
            let lenMs = Double(mediaPlayer.media?.length.intValue ?? 0)
            if curMs >= 0 { currentTimeSec = curMs / 1000.0 }
            if lenMs > 0 { durationSec = lenMs / 1000.0 }
            isBuffering = false

            if !tracksAppliedForCurrent {
                refreshAndApplyTracksIfNeeded()
            }
            if let req = activeRequest, !didSeekInitial, req.kind != "live", req.startSec >= 5, durationSec > 10 {
                didSeekInitial = true
                seek(to: req.startSec)
            }
            if Date().timeIntervalSince(lastProgressSaveAt) >= 5.0 {
                saveProgressNow()
            }
        }
    }
}

/// `MobileVLCKit` video yüzeyini SwiftUI içine gömen UIViewRepresentable.
struct VLCVideoSurfaceView: UIViewRepresentable {
    let controller: VLCPlayerController

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        controller.attachDrawable(view)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        controller.attachDrawable(uiView)
    }
}
