import MediaPlayer
import SwiftUI

/// iPhone 14 Pro dokunmatik & jest odaklı tam ekran FastIPTV Oynatıcısı.
struct PlayerView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject var controller: VLCPlayerController
    let onDismiss: () -> Void

    @State private var showControls = true
    @State private var isLocked = false
    @State private var showTrackSheet = false
    @State private var showProfileSheet = false
    @State private var hideTask: Task<Void, Never>?
    @State private var osdMessage = ""
    @State private var showOSD = false

    private let speedOptions: [Float] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VLCVideoSurfaceView(controller: controller)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showControls.toggle()
                    }
                    scheduleAutoHide()
                }

            // Çift tıkla ±10s sarma bölgeleri (VOD için)
            if !isLocked, let req = controller.activeRequest, req.kind != "live" {
                HStack(spacing: 0) {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            controller.jump(by: -10)
                            flashOSD("↺ -10 sn")
                        }
                        .onTapGesture(count: 1) {
                            toggleControls()
                        }
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            controller.jump(by: 10)
                            flashOSD("↻ +10 sn")
                        }
                        .onTapGesture(count: 1) {
                            toggleControls()
                        }
                }
                .ignoresSafeArea()
            }

            // Buffering göstergesi
            if controller.isBuffering {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(NoirTheme.brandCyan)
                    .scaleEffect(1.4)
                    .padding(20)
                    .background(.ultraThinMaterial, in: Circle())
            }

            // OSD / Durum Bannerı
            if showOSD || !controller.statusBanner.isEmpty {
                VStack {
                    Text(showOSD ? osdMessage : controller.statusBanner)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(NoirTheme.text)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(NoirTheme.glassStrong, in: Capsule())
                        .overlay(Capsule().stroke(NoirTheme.glassBorder, lineWidth: 1))
                        .padding(.top, 70)
                    Spacer()
                }
                .transition(.opacity)
            }

            // Kilitli ekran tuşu
            if isLocked && showControls {
                VStack {
                    HStack {
                        Button {
                            isLocked = false
                            scheduleAutoHide()
                        } label: {
                            Label("Kilidi Aç", systemImage: "lock.open.fill")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(NoirTheme.glassStrong, in: Capsule())
                        }
                        Spacer()
                    }
                    .padding()
                    Spacer()
                }
            }

            // Ana Kontroller Overlay
            if showControls && !isLocked {
                controlsOverlay
                    .transition(.opacity)
            }
        }
        .statusBarHidden(!showControls)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            scheduleAutoHide()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            hideTask?.cancel()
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
    }

    private var controlsOverlay: some View {
        VStack(spacing: 0) {
            // ÜST BAR
            HStack(spacing: 12) {
                Button {
                    controller.stop()
                    onDismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(NoirTheme.glassStrong, in: Circle())
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        if controller.activeRequest?.kind == "live" {
                            Text("CANLI")
                                .font(.caption2.weight(.black))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(NoirTheme.danger, in: RoundedRectangle(cornerRadius: 4))
                                .foregroundStyle(.white)
                        }
                        Text(controller.activeRequest?.title ?? "FastIPTV")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    if let nowProg = controller.currentEPG.first(where: { $0.isNow }) ?? controller.currentEPG.first {
                        Text("\(nowProg.startHHMM)–\(nowProg.stopHHMM) • \(nowProg.title)")
                            .font(.caption)
                            .foregroundStyle(NoirTheme.brandCyan)
                            .lineLimit(1)
                    } else if let sub = controller.activeRequest?.subtitleText, !sub.isEmpty {
                        Text(sub)
                            .font(.caption)
                            .foregroundStyle(NoirTheme.textSoft)
                            .lineLimit(1)
                    }
                }

                Spacer()

                // Canlı Profil Seçici
                if controller.activeRequest?.kind == "live" {
                    Button {
                        showProfileSheet = true
                    } label: {
                        Text(controller.liveProfile.shortLabel)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(NoirTheme.glassStrong, in: Capsule())
                            .overlay(Capsule().stroke(NoirTheme.glassBorder, lineWidth: 1))
                    }
                } else {
                    // VOD Hız Seçici
                    Button {
                        let idx = speedOptions.firstIndex(of: controller.playbackRate) ?? 1
                        let next = speedOptions[(idx + 1) % speedOptions.count]
                        controller.setRate(next)
                        flashOSD(String(format: "Hız %.2gx", next))
                    } label: {
                        Text(String(format: "%.2gx", controller.playbackRate))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(NoirTheme.glassStrong, in: Capsule())
                    }
                }

                // Ses & Altyazı
                Button {
                    showTrackSheet = true
                } label: {
                    Image(systemName: "captions.bubble")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(NoirTheme.glassStrong, in: Circle())
                }

                // Ekran Kilidi
                Button {
                    isLocked = true
                } label: {
                    Image(systemName: "lock")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(NoirTheme.glassStrong, in: Circle())
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 20)
            .background(
                LinearGradient(colors: [.black.opacity(0.82), .clear], startPoint: .top, endPoint: .bottom)
            )

            Spacer()

            // ORTA OYNAT/DURAKLAT & SARMA
            HStack(spacing: 38) {
                if controller.activeRequest?.kind == "live" {
                    Button {
                        appState.zapLiveChannel(delta: -1)
                    } label: {
                        Image(systemName: "backward.end.fill")
                            .font(.title2)
                            .foregroundStyle(.white)
                            .frame(width: 52, height: 52)
                            .background(NoirTheme.glassStrong, in: Circle())
                    }
                } else {
                    Button {
                        controller.jump(by: -10)
                        flashOSD("↺ -10 sn")
                    } label: {
                        Image(systemName: "gobackward.10")
                            .font(.title2)
                            .foregroundStyle(.white)
                            .frame(width: 52, height: 52)
                            .background(NoirTheme.glassStrong, in: Circle())
                    }
                }

                Button {
                    controller.togglePlayPause()
                    scheduleAutoHide()
                } label: {
                    Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.white)
                        .frame(width: 68, height: 68)
                        .background(NoirTheme.brandGradient, in: Circle())
                        .shadow(color: NoirTheme.brand.opacity(0.5), radius: 12)
                }

                if controller.activeRequest?.kind == "live" {
                    Button {
                        appState.zapLiveChannel(delta: 1)
                    } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.title2)
                            .foregroundStyle(.white)
                            .frame(width: 52, height: 52)
                            .background(NoirTheme.glassStrong, in: Circle())
                    }
                } else {
                    Button {
                        controller.jump(by: 10)
                        flashOSD("↻ +10 sn")
                    } label: {
                        Image(systemName: "goforward.10")
                            .font(.title2)
                            .foregroundStyle(.white)
                            .frame(width: 52, height: 52)
                            .background(NoirTheme.glassStrong, in: Circle())
                    }
                }
            }

            Spacer()

            // ALT BAR (Zaman Çubuğu / EPG)
            VStack(spacing: 8) {
                if controller.activeRequest?.kind != "live", controller.durationSec > 0 {
                    HStack(spacing: 10) {
                        Text(formatDuration(controller.currentTimeSec))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(NoirTheme.textSoft)

                        Slider(
                            value: Binding(
                                get: { controller.currentTimeSec },
                                set: { controller.seek(to: $0) }
                            ),
                            in: 0...max(1, controller.durationSec)
                        )
                        .tint(NoirTheme.brandCyan)

                        Text(formatDuration(controller.durationSec))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(NoirTheme.textSoft)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 20)
            .padding(.top, 16)
            .background(
                LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
            )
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
        guard showControls else { return }
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            if !Task.isCancelled && controller.isPlaying && !showTrackSheet && !showProfileSheet {
                await MainActor.run {
                    withAnimation(.easeOut(duration: 0.25)) {
                        showControls = false
                    }
                }
            }
        }
    }

    private func flashOSD(_ text: String) {
        osdMessage = text
        withAnimation { showOSD = true }
        Task {
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            await MainActor.run {
                withAnimation { showOSD = false }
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
