import SwiftUI

@main
struct OshoListenApp: App {
    @State private var library = Library()
    @State private var player = Player()
    @State private var downloads = Downloads()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(player)
                .environment(downloads)
                .tint(.orange)
        }
    }
}

struct RootView: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Downloads.self) private var downloads

    var body: some View {
        TabView {
            NavigationStack { BrowseView().withRoutes() }
                .miniPlayerInset()
                .tabItem { Label("Discourses", systemImage: "headphones") }

            NavigationStack { SearchView().withRoutes() }
                .miniPlayerInset()
                .tabItem { Label("Search", systemImage: "magnifyingglass") }
        }
        .task {
            player.resolveURL = { [downloads] track, series in downloads.playableURL(track, in: series) }
            await library.loadAll()
        }
        .alert("Download problem",
               isPresented: Binding(get: { downloads.lastError != nil }, set: { if !$0 { downloads.clearError() } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(downloads.lastError ?? "")
        }
    }
}

// MARK: - Navigation

enum Route: Hashable {
    case series(Series)
    case master(MasterRef)
}

extension View {
    func withRoutes() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .series(let s): SeriesView(series: s)
            case .master(let m): MasterView(ref: m)
            }
        }
    }
}
