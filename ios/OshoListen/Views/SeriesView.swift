import SwiftUI

struct SeriesView: View {
    let series: Series
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Downloads.self) private var downloads

    private enum Phase: Equatable { case loading, loaded, failed(String) }

    @State private var tracks: [Track] = []
    @State private var phase: Phase = .loading
    @State private var filter = ""

    var body: some View {
        List {
            Section { header }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))

            switch phase {
            case .loading:
                HStack { Spacer(); ProgressView(); Spacer() }
            case .failed(let message):
                VStack(alignment: .leading, spacing: 8) {
                    Text(message).foregroundStyle(.secondary)
                    Button("Try again") { Task { await load() } }
                }
            case .loaded:
                Section {
                    ForEach(filtered) { t in
                        HStack(spacing: 4) {
                            Button { play(t) } label: {
                                TrackRow(track: t,
                                         isCurrent: player.current?.id == t.id,
                                         isPlaying: player.isPlaying)
                            }
                            .buttonStyle(.plain)
                            DownloadButton(track: t, series: series)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(series.title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $filter, prompt: "Find in this series")
        .task { await load() }
        .refreshable { await load() }
    }

    private var filtered: [Track] {
        let tokens = filter.searchTokens
        guard !tokens.isEmpty else { return tracks }
        return tracks.filter { "\($0.title) \($0.number)".searchKey.matches(tokens: tokens) }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            Artwork(url: series.imageURL, size: 104)
            VStack(alignment: .leading, spacing: 6) {
                Text(series.title).font(.title3.weight(.semibold)).lineLimit(3)
                Text(summary).font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Button {
                        if let first = tracks.first { play(first) }
                    } label: {
                        Label("Play", systemImage: "play.fill").padding(.horizontal, 8)
                    }
                    .buttonStyle(.borderedProminent)

                    let remaining = tracks.filter { downloads.state($0, in: series) == .none }.count
                    Button {
                        downloads.downloadAll(tracks, in: series)
                    } label: {
                        Label(remaining == 0 && !tracks.isEmpty ? "Downloaded" : "Download all",
                              systemImage: remaining == 0 && !tracks.isEmpty ? "checkmark.circle" : "arrow.down.circle")
                    }
                    .buttonStyle(.bordered)
                    .disabled(remaining == 0)
                }
                .disabled(tracks.isEmpty)
            }
        }
        .padding(.horizontal, 4)
    }

    private var summary: String {
        let n = tracks.isEmpty ? series.count : tracks.count
        let total = tracks.compactMap(\.durationSeconds).reduce(0, +)
        var s = "\(n) discourse\(n == 1 ? "" : "s") · \(series.language.title)"
        if total > 0 { s += " · \(Int((total / 3600).rounded())) h" }
        return s
    }

    private func load() async {
        if tracks.isEmpty { phase = .loading }
        do {
            tracks = try await library.tracks(for: series)
            phase = tracks.isEmpty ? .failed("This series has no playable audio on oshoworld.com.") : .loaded
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func play(_ track: Track) {
        guard let i = tracks.firstIndex(of: track) else { return }
        player.play(tracks, startAt: i, in: series)
    }
}
