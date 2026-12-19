import MobileVLCKit
import SwiftUI

/// Windows `multiview.py` karşılığı: Aynı anda 2–4 canlı yayını yan yana izleme (dokunduğun ekranın sesi aktif).
struct MultiviewView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var focusedIndex = 0

    var body: some View {
        ZStack {
            NoirTheme.bg.ignoresSafeArea()

            VStack(spacing: 8) {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Label("Kapat", systemImage: "xmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(NoirTheme.surface, in: Capsule())
                    }
                    Spacer()
                    Text("Multiview (\(appState.multiviewChannels.count)/4)")
                        .font(.headline)
                        .foregroundStyle(NoirTheme.text)
                    Spacer()
                    Button("Temizle") {
                        appState.multiviewChannels.removeAll()
                        dismiss()
                    }
                    .font(.subheadline)
                    .foregroundStyle(NoirTheme.brandCyan)
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)

                if appState.multiviewChannels.isEmpty {
                    Spacer()
                    Text("Canlı TV listesinden kanallara uzun basarak Multiview'a ekleyebilirsiniz.")
                        .foregroundStyle(NoirTheme.muted)
                        .multilineTextAlignment(.center)
                        .padding()
                    Spacer()
                } else {
                    let cols = appState.multiviewChannels.count <= 2
                        ? [GridItem(.flexible(), spacing: 6)]
                        : [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

                    LazyVGrid(columns: cols, spacing: 6) {
                        ForEach(Array(appState.multiviewChannels.enumerated()), id: \.element.id) { idx, channel in
                            MultiviewCell(
                                channel: channel,
                                urlString: appState.resolveStreamURL(for: channel).url,
                                isAudioFocused: focusedIndex == idx
                            )
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .onTapGesture {
                                focusedIndex = idx
                            }
                        }
                    }
                    .padding(.horizontal, 6)
                    Spacer()
                }
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}

private struct MultiviewCell: View {
    let channel: MediaItem
    let urlString: String
    let isAudioFocused: Bool

    @StateObject private var cellPlayer = MiniVLCPlayer()

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            MiniVLCSurface(player: cellPlayer.player)
                .background(Color.black)

            HStack(spacing: 6) {
                Image(systemName: isAudioFocused ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.caption2)
                    .foregroundStyle(isAudioFocused ? NoirTheme.brandCyan : NoirTheme.muted)
                Text(channel.name)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.black.opacity(0.65), in: Capsule())
            .padding(6)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isAudioFocused ? NoirTheme.brandCyan : NoirTheme.border, lineWidth: isAudioFocused ? 2 : 1)
        )
        .onAppear {
            cellPlayer.start(urlString: urlString, muted: !isAudioFocused)
        }
        .onChange(of: isAudioFocused) { newVal in
            cellPlayer.setMuted(!newVal)
        }
        .onDisappear {
            cellPlayer.stop()
        }
    }
}

@MainActor
private final class MiniVLCPlayer: ObservableObject {
    let player = VLCMediaPlayer()

    func start(urlString: String, muted: Bool) {
        guard let url = URL(string: urlString) else { return }
        let media = VLCMedia(url: url)
        media.addOptions([
            "network-caching": 1500,
            "live-caching": 1500,
            "http-reconnect": true,
            "avcodec-hw": "videotoolbox",
        ])
        player.media = media
        player.audio?.volume = muted ? 0 : 100
        player.play()
    }

    func setMuted(_ muted: Bool) {
        player.audio?.volume = muted ? 0 : 100
    }

    func stop() {
        player.stop()
    }
}

private struct MiniVLCSurface: UIViewRepresentable {
    let player: VLCMediaPlayer

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .black
        player.drawable = v
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        player.drawable = uiView
    }
}
