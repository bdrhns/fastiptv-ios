import SwiftUI

/// Windows `dialogs.py` (Kaynak Girişi & Tercihler) karşılığı.
struct SetupSourceView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var sourceMode = 0 // 0: Xtream, 1: M3U
    @State private var sourceName = "IPTV Hesabım"
    @State private var serverURL = ""
    @State private var username = ""
    @State private var password = ""
    @State private var m3uURL = ""
    @State private var statusText = ""
    @State private var isTesting = false

    @State private var selectedProfile: PlaybackProfile = .ultraLow
    @State private var selectedTrackMode: TrackSelectionMode = .origAudioTrSub
    @State private var tmdbKey = ""

    var body: some View {
        NavigationStack {
            Form {
                // MARK: - Yeni Kaynak Ekle
                Section("Yeni IPTV Kaynağı Ekle") {
                    Picker("Kaynak Türü", selection: $sourceMode) {
                        Text("Xtream Codes").tag(0)
                        Text("M3U URL").tag(1)
                    }
                    .pickerStyle(.segmented)

                    TextField("Kaynak Adı", text: $sourceName)

                    if sourceMode == 0 {
                        TextField("Sunucu URL (http://...)", text: $serverURL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Kullanıcı Adı", text: $username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("Şifre", text: $password)
                    } else {
                        TextField("M3U Liste URL (http://...)", text: $m3uURL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }

                    Button {
                        Task { await saveAndConnect() }
                    } label: {
                        HStack {
                            Spacer()
                            if isTesting || appState.isSyncing {
                                ProgressView().tint(.white)
                                Text(appState.syncStatus.isEmpty ? "Bağlanıyor..." : appState.syncStatus)
                            } else {
                                Text("Kaydet ve Senkronize Et").fontWeight(.bold)
                            }
                            Spacer()
                        }
                    }
                    .disabled(isTesting || appState.isSyncing)

                    if !statusText.isEmpty {
                        Text(statusText)
                            .font(.caption)
                            .foregroundStyle(statusText.hasPrefix("✓") ? NoirTheme.letterboxdText : NoirTheme.danger)
                    }
                }

                // MARK: - Kayıtlı Kaynaklar
                if !appState.sources.isEmpty {
                    Section("Kayıtlı Kaynaklar (\(appState.sources.count))") {
                        ForEach(appState.sources) { src in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(src.name).font(.subheadline.weight(.semibold))
                                    Text("\(src.sourceType.rawValue.uppercased()) • \(src.serverURL)")
                                        .font(.caption2)
                                        .foregroundStyle(NoirTheme.muted)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button {
                                    Task { try? await appState.syncSource(id: src.id) }
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                }
                            }
                        }
                        .onDelete { offsets in
                            for idx in offsets {
                                appState.deleteSource(appState.sources[idx])
                            }
                        }
                    }
                }

                // MARK: - Oynatıcı & Akıllı Parça Tercihleri
                Section("Oynatıcı & Ses/Altyazı Otomasyonu") {
                    Picker("Canlı TV Profili", selection: $selectedProfile) {
                        ForEach(PlaybackProfile.liveProfiles) { p in
                            Text(p.label).tag(p)
                        }
                    }
                    Picker("Film / Dizi Ses & Altyazı", selection: $selectedTrackMode) {
                        ForEach(TrackSelectionMode.allCases) { m in
                            Text(m.label).tag(m)
                        }
                    }
                }

                // MARK: - TMDB & IMDb Meta Veri Zenginleştirme
                Section("TMDB & IMDb Puan Zenginleştirme") {
                    SecureField("TMDB API Key veya v4 Read Token", text: $tmdbKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button("Tercihleri Kaydet") {
                        appState.savePreferences(liveProfile: selectedProfile, trackMode: selectedTrackMode, tmdbKey: tmdbKey)
                        statusText = "✓ Tercihler kaydedildi."
                    }

                    Button {
                        appState.savePreferences(liveProfile: selectedProfile, trackMode: selectedTrackMode, tmdbKey: tmdbKey)
                        Task { await appState.downloadImdbDataset() }
                    } label: {
                        Label("Resmi IMDb Puan Veri Setini İndir (~7 MB)", systemImage: "arrow.down.circle")
                    }
                    .disabled(appState.isEnriching)

                    if !tmdbKey.isEmpty {
                        Button {
                            appState.savePreferences(liveProfile: selectedProfile, trackMode: selectedTrackMode, tmdbKey: tmdbKey)
                            Task { await appState.enrichPendingCatalog(batchSize: 50) }
                        } label: {
                            Label("Kataloğu TMDB ile Zenginleştir (50 öğe)", systemImage: "sparkles")
                        }
                        .disabled(appState.isEnriching)
                    }

                    if !appState.enrichStatus.isEmpty {
                        Text(appState.enrichStatus)
                            .font(.caption)
                            .foregroundStyle(NoirTheme.brandCyan)
                    }
                }
            }
            .navigationTitle("Ayarlar & Kaynaklar")
            .onAppear {
                selectedProfile = appState.liveProfile
                selectedTrackMode = appState.trackMode
                tmdbKey = appState.tmdbApiKey
            }
        }
    }

    private func saveAndConnect() async {
        isTesting = true
        statusText = ""
        defer { isTesting = false }
        do {
            if sourceMode == 0 {
                try await appState.addAndSyncXtream(name: sourceName, serverURL: serverURL, username: username, password: password)
            } else {
                try await appState.addAndSyncM3U(name: sourceName, m3uURL: m3uURL)
            }
            statusText = "✓ Kaynak eklendi ve katalog senkronize edildi."
            serverURL = ""
            username = ""
            password = ""
            m3uURL = ""
        } catch {
            statusText = "Hata: \(error.localizedDescription)"
        }
    }
}
