import SwiftUI

@main
struct OshoListenApp: App {
    @State private var library = Library()
    @State private var player = Player()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(player)
                .tint(.orange)
        }
    }
}

struct RootView: View {
    @Environment(Library.self) private var library

    var body: some View {
        TabView {
            NavigationStack { BrowseView().withRoutes() }
                .miniPlayerInset()
                .tabItem { Label("Discourses", systemImage: "headphones") }

            NavigationStack { SearchView().withRoutes() }
                .miniPlayerInset()
                .tabItem { Label("Search", systemImage: "magnifyingglass") }
        }
        .task { await library.loadAll() }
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
