import SwiftUI

struct RootTabView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        TabView {
            HomeHubView()
                .tabItem {
                    Label("Ana Sayfa", systemImage: "house.fill")
                }

            LiveTVView()
                .tabItem {
                    Label("Canlı TV", systemImage: "tv.fill")
                }

            ShowcaseView(kind: .movie)
                .tabItem {
                    Label("Filmler", systemImage: "film.fill")
                }

            ShowcaseView(kind: .series)
                .tabItem {
                    Label("Diziler", systemImage: "play.rectangle.on.rectangle.fill")
                }

            SetupSourceView()
                .tabItem {
                    Label("Ayarlar", systemImage: "gearshape.fill")
                }
        }
        .tint(NoirTheme.brandCyan)
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: $appState.isPlayerPresented) {
            PlayerView(controller: appState.playerController) {
                appState.isPlayerPresented = false
            }
            .environmentObject(appState)
        }
        .fullScreenCover(isPresented: $appState.isMultiviewPresented) {
            MultiviewView()
                .environmentObject(appState)
        }
        .alert("Bilgi", isPresented: Binding(
            get: { appState.errorMessage != nil },
            set: { if !$0 { appState.errorMessage = nil } }
        )) {
            Button("Tamam", role: .cancel) { appState.errorMessage = nil }
        } message: {
            Text(appState.errorMessage ?? "")
        }
    }
}
