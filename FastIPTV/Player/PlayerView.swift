import MediaPlayer
import SwiftUI

/// iPhone 14 Pro dokunmatik & jest odaklı tam ekran FastIPTV Oynatıcısı.
/// - Ekran Kilidi (kilitliyken dokununca 1.8 sn Kilit Aç butonu görünür)
/// - Film/Dizide sağa çift tık +5 sn, sola çift tık -5 sn (birikimli animasyonlu geri bildirim)
/// - Sol kenar dikey kaydırma: Parlaklık | Sağ kenar dikey kaydırma: Ses
/// - İki parmakla yakınlaştırma (Pinch) & En-Boy Oranı (Sığdır / Doldur / 16:9 / 4:3)
/// - Tek tık Yatay/Dikey döndürme + Canlı TV Hızlı Kanal Listesi
struct PlayerView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject var controller: VLCPlayerController
    let onDismiss: () -> Void

    @State private var showControls = true
    @State private var isLocked = false
    @State private var showUnlockButton = false
    @State private var unlockHideTask: Task<Void, Never>?

    @State private var showTrackSheet = false
    @State private var showProfileSheet = false
    @State private var showChannelSheet = false
    @State private var hideTask: Task<Void, Never>?

    @State private var osdMessage = ""
    @State private var showOSD = false
    @State private var osdTask: Task<Void, Never>?

    // Çift tık ±5s birikimli geri bildirim
    @State private var seekIndicatorSide: Int = 0 // -1: sol, 1: sağ, 0: yok
    @State private var seekAccumulatedSec: Int = 0
    @State private var seekBadgeTask: Task<Void, Never>?

    // Dikey sürükleme (parlaklık / ses)
    @State private var dragStartBrightness: CGFloat?
    @State private var dragStartVolume: Double?
    @State private var activeGaugeIcon: String = ""
    @State private var activeGaugeValue: Double = 0
    @State private var showGauge = false

    @State private var isLandscape = false

    private let speedOptions: [Float] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
    private var isLive: Bool { controller.activeRequest?.kind == "live" }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()

                VLCVideoSurfaceView(controller: controller)
                    .ignoresSafeArea()

                // Dokunmatik Jest Katmanı
                gestureLayer(size: geo.size)

                // Çift Tık ±5 sn Sol/Sağ Geri Bildirim Rozetleri
                if seekIndicatorSide != 0 {
                    seekFeedbackOverlay
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }

                // Parlaklık / Ses Sürükleme Göstergesi
                if showGauge {
                    gaugeOverlay
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }

                // Buffering göstergesi
                if controller.isBuffering {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(NoirTheme.brandCyan)
                        .scaleEffect(1.35)
                        .padding(18)
                        .background(.ultraThinMaterial, in: Circle())
                        .allowsHitTesting(false)
                }

                // OSD / Durum Bannerı
                if showOSD || !controller.statusBanner.isEmpty {
                    VStack {
                        Text(showOSD ? osdMessage : controller.statusBanner)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(NoirTheme.text)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(NoirTheme.glassStrong, in: Capsule())
                            .overlay(Capsule().stroke(NoirTheme.glassBorder, lineWidth: 1))
                            .padding(.top, 64)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }

                // EKRAN KİLİTLİ MOD: Dokununca 1.8 saniyeliğine Kilit Aç butonu görünür
                if isLocked && showUnlockButton {
                    VStack {
                        Spacer()
                        Button {
                            unlockScreen()
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "lock.open.fill")
                                    .font(.headline)
                                Text("Kilidi Aç")
                                    .font(.subheadline.weight(.bold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 13)
                            .background(NoirTheme.glassStrong, in: Capsule())
                            .overlay(Capsule().stroke(NoirTheme.brandCyan.opacity(0.75), lineWidth: 1.5))
                            .shadow(color: .black.opacity(0.6), radius: 12)
                        }
                        .padding(.bottom, 44)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }

                // Ana Kontroller Overlay
                if showControls && !isLocked {
                    controlsOverlay
                        .transition(.opacity)
                }
            }
        }
        .statusBarHidden(!showControls || isLocked)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            scheduleAutoHide()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            hideTask?.cancel()
            unlockHideTask?.cancel()
            seekBadgeTask?.cancel()
            osdTask?.cancel()
            requestOrientation(.portrait)
            controller.saveProgressNow()
        }
        .sheet(isPresented: $showTrackSheet) {
            TrackSelectionSheet(controller: controller)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showProfileSheet) {
            LiveProfileSheet(controller: controller)
                .presentationDetents([.medium])
        }
        .sheet(isPresented: $showChannelSheet) {
            QuickLiveChannelSheet(
                channels: controller.activeRequest?.liveChannelList ?? [],
                currentRemoteId: controller.activeRequest?.itemRemoteId ?? ""
            ) { selected in
                showChannelSheet = false
                appState.playItem(selected, liveChannelList: controller.activeRequest?.liveChannelList ?? [])
            }
            .presentationDetents([.medium, .large])
        }
    }

    // MARK: - Dokunmatik Jest Katmanı

    @ViewBuilder
    private func gestureLayer(size: CGSize) -> some View {
        if isLocked {
            // Kilitliyken sadece ekrana dokunmayı dinle → Unlock butonunu 1.8 sn göster
            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .onTapGesture {
                    revealUnlockBriefly()
                }
        } else {
            HStack(spacing: 0) {
                // SOL YARI: VOD'da çift tık -5 sn | tek tık kontroller
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        if !isLive {
                            performDoubleTapSeek(seconds: -5, side: -1)
                        }
                    }
                    .onTapGesture(count: 1) {
                        toggleControls()
                    }

                // SAĞ YARI: VOD'da çift tık +5 sn | tek tık kontroller
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        if !isLive {
                            performDoubleTapSeek(seconds: 5, side: 1)
                        }
                    }
                    .onTapGesture(count: 1) {
                        toggleControls()
                    }
            }
            .ignoresSafeArea()
            // Dikey kaydırma: Sol yarı = Parlaklık, Sağ yarı = Ses
            .highPriorityGesture(
                DragGesture(minimumDistance: 18)
                    .onChanged { value in
                        let dx = abs(value.translation.width)
                        let dy = abs(value.translation.height)
                        guard dy > dx * 1.15 else { return }

                        let delta = Double(-value.translation.height / max(220, size.height * 0.55))
                        if value.startLocation.x < size.width * 0.5 {
                            if dragStartBrightness == nil {
                                dragStartBrightness = UIScreen.main.brightness
                            }
                            let base = Double(dragStartBrightness ?? UIScreen.main.brightness)
                            let next = max(0.02, min(1.0, base + delta))
                            UIScreen.main.brightness = CGFloat(next)
                            activeGaugeIcon = next < 0.35 ? "sun.min.fill" : "sun.max.fill"
                            activeGaugeValue = next
                            showGauge = true
                        } else {
                            if dragStartVolume == nil {
                                dragStartVolume = controller.volumeLevel
                            }
                            let base = dragStartVolume ?? controller.volumeLevel
                            let next = max(0.0, min(1.0, base + delta))
                            controller.setVolume(next)
                            activeGaugeIcon = next <= 0.01 ? "speaker.slash.fill" : (next < 0.5 ? "speaker.wave.1.fill" : "speaker.wave.3.fill")
                            activeGaugeValue = next
                            showGauge = true
                        }
                    }
                    .onEnded { _ in
                        dragStartBrightness = nil
                        dragStartVolume = nil
                        withAnimation(.easeOut(duration: 0.25)) {
                            showGauge = false
                        }
                    }
            )
            // İki parmakla yakınlaştır/uzaklaştır (Sığdır ↔ Doldur)
            .simultaneousGesture(
                MagnificationGesture()
                    .onEnded { scale in
                        if scale > 1.12 && controller.aspectMode != .fill {
                            controller.setAspectMode(.fill)
                            flashOSD("Ekranı Doldur")
                            haptic(.light)
                        } else if scale < 0.88 && controller.aspectMode != .fit {
                            controller.setAspectMode(.fit)
                            flashOSD("Ekrana Sığdır")
                            haptic(.light)
                        }
                    }
            )
        }
    }

    // MARK: - Çift Tık & Gauge Göstergeleri

    private var seekFeedbackOverlay: some View {
        HStack {
            if seekIndicatorSide == -1 {
                VStack(spacing: 6) {
                    Image(systemName: "gobackward.5")
                        .font(.title.weight(.bold))
                    Text("\(seekAccumulatedSec) sn")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .background(NoirTheme.glassStrong, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(NoirTheme.brandCyan.opacity(0.5), lineWidth: 1))
                .padding(.leading, 32)
                Spacer()
            } else {
                Spacer()
                VStack(spacing: 6) {
                    Image(systemName: "goforward.5")
                        .font(.title.weight(.bold))
                    Text("+\(seekAccumulatedSec) sn")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .background(NoirTheme.glassStrong, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(NoirTheme.brandCyan.opacity(0.5), lineWidth: 1))
                .padding(.trailing, 32)
            }
        }
    }

    private var gaugeOverlay: some View {
        VStack(spacing: 8) {
            Image(systemName: activeGaugeIcon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoirTheme.brandCyan)
            ProgressView(value: activeGaugeValue)
                .tint(NoirTheme.brandCyan)
                .frame(width: 110)
            Text("\(Int((activeGaugeValue * 100).rounded()))%")
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(NoirTheme.glassStrong, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(NoirTheme.glassBorder, lineWidth: 1))
    }

    // MARK: - Ana Kontroller Overlay

    private var controlsOverlay: some View {
        VStack(spacing: 0) {
            // ÜST BAR (Safe Area uyumlu)
            HStack(spacing: 10) {
                Button {
                    controller.stop()
                    onDismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(NoirTheme.glassStrong, in: Circle())
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        if isLive {
                            Text("CANLI")
                                .font(.caption2.weight(.black))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(NoirTheme.danger, in: RoundedRectangle(cornerRadius: 4))
                                .foregroundStyle(.white)
                        }
                        Text(controller.activeRequest?.title ?? "FastIPTV")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    if let nowProg = controller.currentEPG.first(where: { $0.isNow }) ?? controller.currentEPG.first {
                        Text("\(nowProg.startHHMM)–\(nowProg.stopHHMM) • \(nowProg.title)")
                            .font(.caption2)
                            .foregroundStyle(NoirTheme.brandCyan)
                            .lineLimit(1)
                    } else if let sub = controller.activeRequest?.subtitleText, !sub.isEmpty {
                        Text(sub)
                            .font(.caption2)
                            .foregroundStyle(NoirTheme.textSoft)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                // Canlı TV Hızlı Kanal Listesi
                if isLive, !(controller.activeRequest?.liveChannelList.isEmpty ?? true) {
                    Button {
                        showChannelSheet = true
                    } label: {
                        Image(systemName: "list.bullet")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(NoirTheme.glassStrong, in: Circle())
                    }
                }

                // Canlı Profil / VOD Hız
                if isLive {
                    Button {
                        showProfileSheet = true
                    } label: {
                        Image(systemName: "bolt.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(NoirTheme.brandCyan)
                            .frame(width: 38, height: 38)
                            .background(NoirTheme.glassStrong, in: Circle())
                    }
                } else {
                    Button {
                        let idx = speedOptions.firstIndex(of: controller.playbackRate) ?? 1
                        let next = speedOptions[(idx + 1) % speedOptions.count]
                        controller.setRate(next)
                        flashOSD(String(format: "Hız %.2gx", next))
                        scheduleAutoHide()
                    } label: {
                        Text(String(format: "%.2gx", controller.playbackRate))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .frame(height: 38)
                            .background(NoirTheme.glassStrong, in: Capsule())
                    }
                }

                // Ses & Altyazı
                Button {
                    showTrackSheet = true
                } label: {
                    Image(systemName: "captions.bubble")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(NoirTheme.glassStrong, in: Circle())
                }

                // Ekran Kilidi
                Button {
                    lockScreen()
                } label: {
                    Image(systemName: "lock.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(NoirTheme.glassStrong, in: Circle())
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 16)
            .background(
                LinearGradient(colors: [.black.opacity(0.84), .clear], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea(edges: .top)
            )

            Spacer()

            // ORTA OYNAT/DURAKLAT & SARMA / ZAP
            HStack(spacing: 40) {
                if isLive {
                    Button {
                        haptic(.light)
                        appState.zapLiveChannel(delta: -1)
                        scheduleAutoHide()
                    } label: {
                        Image(systemName: "backward.end.fill")
                            .font(.title2)
                            .foregroundStyle(.white)
                            .frame(width: 54, height: 54)
                            .background(NoirTheme.glassStrong, in: Circle())
                    }
                } else {
                    Button {
                        performDoubleTapSeek(seconds: -5, side: -1)
                        scheduleAutoHide()
                    } label: {
                        Image(systemName: "gobackward.5")
                            .font(.title2)
                            .foregroundStyle(.white)
                            .frame(width: 54, height: 54)
                            .background(NoirTheme.glassStrong, in: Circle())
                    }
                }

                Button {
                    haptic(.medium)
                    controller.togglePlayPause()
                    scheduleAutoHide()
                } label: {
                    Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.white)
                        .frame(width: 70, height: 70)
                        .background(NoirTheme.brandGradient, in: Circle())
                        .shadow(color: NoirTheme.brand.opacity(0.55), radius: 14)
                }

                if isLive {
                    Button {
                        haptic(.light)
                        appState.zapLiveChannel(delta: 1)
                        scheduleAutoHide()
                    } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.title2)
                            .foregroundStyle(.white)
                            .frame(width: 54, height: 54)
                            .background(NoirTheme.glassStrong, in: Circle())
                    }
                } else {
                    Button {
                        performDoubleTapSeek(seconds: 5, side: 1)
                        scheduleAutoHide()
                    } label: {
                        Image(systemName: "goforward.5")
                            .font(.title2)
                            .foregroundStyle(.white)
                            .frame(width: 54, height: 54)
                            .background(NoirTheme.glassStrong, in: Circle())
                    }
                }
            }

            Spacer()

            // ALT BAR (Zaman Çubuğu + En-Boy Oranı + Döndürme)
            VStack(spacing: 10) {
                if !isLive, controller.durationSec > 0 {
                    HStack(spacing: 10) {
                        Text(formatDuration(controller.currentTimeSec))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(NoirTheme.textSoft)

                        Slider(
                            value: Binding(
                                get: { controller.currentTimeSec },
                                set: { controller.seek(to: $0); scheduleAutoHide() }
                            ),
                            in: 0...max(1, controller.durationSec)
                        )
                        .tint(NoirTheme.brandCyan)

                        Text("-" + formatDuration(max(0, controller.durationSec - controller.currentTimeSec)))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(NoirTheme.textSoft)
                    }
                }

                HStack(spacing: 12) {
                    // En-Boy Oranı / Doldur
                    Button {
                        let next = controller.aspectMode.next()
                        controller.setAspectMode(next)
                        flashOSD("Oran: \(next.rawValue)")
                        haptic(.light)
                        scheduleAutoHide()
                    } label: {
                        Label(controller.aspectMode.rawValue, systemImage: "aspectratio")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(NoirTheme.glassStrong, in: Capsule())
                    }

                    Spacer()

                    // Yatay / Dikey Döndür
                    Button {
                        haptic(.light)
                        isLandscape.toggle()
                        requestOrientation(isLandscape ? .landscapeRight : .portrait)
                        scheduleAutoHide()
                    } label: {
                        Label(isLandscape ? "Dikey" : "Yatay", systemImage: "rotate.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(NoirTheme.glassStrong, in: Capsule())
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 16)
            .padding(.top, 14)
            .background(
                LinearGradient(colors: [.clear, .black.opacity(0.86)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea(edges: .bottom)
            )
        }
    }

    // MARK: - Yardımcı Aksiyonlar

    private func lockScreen() {
        haptic(.medium)
        hideTask?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            isLocked = true
            showControls = false
            showUnlockButton = false
        }
        flashOSD("🔒 Ekran Kilitlendi")
    }

    private func revealUnlockBriefly() {
        unlockHideTask?.cancel()
        withAnimation(.easeInOut(duration: 0.18)) {
            showUnlockButton = true
        }
        unlockHideTask = Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if !Task.isCancelled {
                await MainActor.run {
                    withAnimation(.easeOut(duration: 0.22)) {
                        showUnlockButton = false
                    }
                }
            }
        }
    }

    private func unlockScreen() {
        haptic(.medium)
        unlockHideTask?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            isLocked = false
            showUnlockButton = false
            showControls = true
        }
        flashOSD("🔓 Kilit Açıldı")
        scheduleAutoHide()
    }

    private func performDoubleTapSeek(seconds: Int32, side: Int) {
        haptic(.light)
        controller.jump(by: seconds)
        if seekIndicatorSide == side {
            seekAccumulatedSec += Int(seconds)
        } else {
            seekIndicatorSide = side
            seekAccumulatedSec = Int(seconds)
        }
        seekBadgeTask?.cancel()
        seekBadgeTask = Task {
            try? await Task.sleep(nanoseconds: 900_000_000)
            if !Task.isCancelled {
                await MainActor.run {
                    withAnimation(.easeOut(duration: 0.2)) {
                        seekIndicatorSide = 0
                        seekAccumulatedSec = 0
                    }
                }
            }
        }
    }

    private func toggleControls() {
        withAnimation(.easeInOut(duration: 0.2)) {
            showControls.toggle()
        }
        scheduleAutoHide()
    }

    private func scheduleAutoHide() {
        hideTask?.cancel()
        guard showControls, !isLocked else { return }
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled && controller.isPlaying && !showTrackSheet && !showProfileSheet && !showChannelSheet {
                await MainActor.run {
                    withAnimation(.easeOut(duration: 0.25)) {
                        showControls = false
                    }
                }
            }
        }
    }

    private func flashOSD(_ text: String) {
        osdTask?.cancel()
        osdMessage = text
        withAnimation { showOSD = true }
        osdTask = Task {
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            if !Task.isCancelled {
                await MainActor.run {
                    withAnimation { showOSD = false }
                }
            }
        }
    }

    private func requestOrientation(_ mask: UIInterfaceOrientationMask) {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
    }

    private func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}

// MARK: - Canlı TV Hızlı Kanal Seçici Sheet

struct QuickLiveChannelSheet: View {
    let channels: [MediaItem]
    let currentRemoteId: String
    let onSelect: (MediaItem) -> Void
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    private var filtered: [MediaItem] {
        let q = CatalogRules.normalizeSearchText(query).trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return channels }
        return channels.filter { CatalogRules.normalizeSearchText($0.name).contains(q) }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { ch in
                Button {
                    onSelect(ch)
                } label: {
                    HStack(spacing: 10) {
                        PosterImage(urlString: ch.logoURL, title: ch.name, contentMode: .fit)
                            .frame(width: 34, height: 34)
                            .background(NoirTheme.bgElevated, in: RoundedRectangle(cornerRadius: 6))
                        Text(ch.name)
                            .font(.subheadline.weight(ch.remoteId == currentRemoteId ? .bold : .regular))
                            .foregroundStyle(ch.remoteId == currentRemoteId ? NoirTheme.brandCyan : NoirTheme.text)
                            .lineLimit(1)
                        Spacer()
                        if ch.remoteId == currentRemoteId {
                            Image(systemName: "waveform").foregroundStyle(NoirTheme.brandCyan)
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Kanal ara...")
            .navigationTitle("Kanallar (\(filtered.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Ses & Altyazı Seçim Sheet'i

struct TrackSelectionSheet: View {
    @ObservedObject var controller: VLCPlayerController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Ses Parçaları") {
                    if controller.audioTracks.isEmpty {
                        Text("Ses parçası bulunamadı").foregroundStyle(NoirTheme.muted)
                    } else {
                        ForEach(controller.audioTracks) { track in
                            Button {
                                controller.selectAudioTrack(index: track.id)
                            } label: {
                                HStack {
                                    Text(track.displayLabel).foregroundStyle(NoirTheme.text)
                                    Spacer()
                                    if controller.selectedAudioIndex == track.id {
                                        Image(systemName: "checkmark").foregroundStyle(NoirTheme.brandCyan)
                                    }
                                }
                            }
                        }
                    }
                }

                Section("Altyazılar") {
                    Button {
                        controller.selectSubTrack(index: -1)
                    } label: {
                        HStack {
                            Text("Altyazı Kapalı").foregroundStyle(NoirTheme.text)
                            Spacer()
                            if controller.selectedSubIndex == -1 {
                                Image(systemName: "checkmark").foregroundStyle(NoirTheme.brandCyan)
                            }
                        }
                    }
                    ForEach(controller.subTracks) { track in
                        Button {
                            controller.selectSubTrack(index: track.id)
                        } label: {
                            HStack {
                                Text(track.displayLabel).foregroundStyle(NoirTheme.text)
                                Spacer()
                                if controller.selectedSubIndex == track.id {
                                    Image(systemName: "checkmark").foregroundStyle(NoirTheme.brandCyan)
                                }
                            }
                        }
                    }
                }

                Section("Altyazı Gecikmesi") {
                    HStack {
                        Button("-0.1 sn") { controller.adjustSubDelay(by: -0.1) }
                            .buttonStyle(.bordered)
                        Spacer()
                        Text(String(format: "%+.1f sn", controller.subDelaySec))
                            .font(.headline.monospacedDigit())
                        Spacer()
                        Button("Sıfırla") { controller.resetSubDelay() }
                            .buttonStyle(.bordered)
                        Button("+0.1 sn") { controller.adjustSubDelay(by: 0.1) }
                            .buttonStyle(.bordered)
                    }
                }
            }
            .navigationTitle("Ses & Altyazı")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tamam") { dismiss() }
                }
            }
        }
    }
}

struct LiveProfileSheet: View {
    @ObservedObject var controller: VLCPlayerController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(PlaybackProfile.liveProfiles) { prof in
                    Button {
                        controller.setLiveProfile(prof)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(prof.label).font(.headline).foregroundStyle(NoirTheme.text)
                                Text(prof.descriptionText).font(.caption).foregroundStyle(NoirTheme.muted)
                            }
                            Spacer()
                            if controller.liveProfile == prof {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(NoirTheme.brandCyan)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Canlı Yayın Profili")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
