import SwiftUI

struct SearchView: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player

    enum Scope: String, CaseIterable, Identifiable {
        case all = "All", series = "Series", discourses = "Discourses"
        var id: String { rawValue }
    }

    @State private var query = ""
    @State private var scope: Scope = .all

    var body: some View {
        let results = library.search(query)

        List {
            if library.isIndexing || !library.indexComplete {
                Section { indexStatus }
            }

            if query.searchTokens.isEmpty {
                Section {
                    Label("Search by series (“Tao Upanishad”), master (“Kabir”), or a single discourse (“Art of Dying 03”).",
                          systemImage: "lightbulb")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } else {
                if scope != .discourses && !results.masters.isEmpty {
                    Section("Masters & Traditions") {
                        ForEach(results.masters) { ref in
                            NavigationLink(value: Route.master(ref)) {
                                Label("\(ref.master.title) · \(ref.language.title)", systemImage: "person.2")
                            }
                        }
                    }
                }
                if scope != .discourses && !results.series.isEmpty {
                    Section("Series (\(results.series.count))") {
                        ForEach(results.series.prefix(scope == .all ? 25 : 500)) { s in
                            NavigationLink(value: Route.series(s)) { SeriesRow(series: s, showLanguage: true) }
                        }
                    }
                }
                if scope != .series && !results.tracks.isEmpty {
                    Section("Discourses (\(results.tracks.count)\(results.tracks.count >= 150 ? "+" : ""))") {
                        ForEach(results.tracks) { hit in
                            HStack(spacing: 4) {
                                Button { play(hit) } label: {
                                    TrackRow(track: hit.track,
                                             subtitle: hit.series.title,
                                             isCurrent: player.current?.id == hit.track.id,
                                             isPlaying: player.isPlaying)
                                }
                                .buttonStyle(.plain)
                                DownloadButton(track: hit.track, series: hit.series)
                            }
                        }
                    }
                }
                if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Search")
        .searchable(text: $query,
                    placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Series, master or discourse")
        .searchScopes($scope) {
            ForEach(Scope.allCases) { Text($0.rawValue).tag($0) }
        }
        .autocorrectionDisabled()
        .task { await library.buildIndexIfNeeded() }
    }

    @ViewBuilder
    private var indexStatus: some View {
        if library.isIndexing {
            VStack(alignment: .leading, spacing: 6) {
                Text("Preparing discourse search… \(Int(library.indexProgress * 100))%")
                    .font(.callout)
                ProgressView(value: library.indexProgress)
                Text("Series names are searchable already.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } else {
            Button("Retry building discourse search") {
                Task { await library.buildIndexIfNeeded() }
            }
        }
    }

    private func play(_ hit: Library.IndexedTrack) {
        guard let tracks = library.cachedTracks(for: hit.series),
              let i = tracks.firstIndex(of: hit.track) else { return }
        player.play(tracks, startAt: i, in: hit.series)
    }
}
