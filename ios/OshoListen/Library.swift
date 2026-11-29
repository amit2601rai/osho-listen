import Foundation
import Observation

/// In-memory catalog of everything on oshoworld.com. Nothing is persisted:
/// it is rebuilt from the API each time the app launches.
@MainActor
@Observable
final class Library {
    enum Status: Equatable {
        case idle, loading, loaded
        case failed(String)
    }

    struct IndexedTrack: Identifiable, Hashable {
        let track: Track
        let series: Series
        let key: String
        var id: String { track.id }
    }

    struct SearchResults {
        var masters: [MasterRef] = []
        var series: [Series] = []
        var tracks: [IndexedTrack] = []
        var isEmpty: Bool { masters.isEmpty && series.isEmpty && tracks.isEmpty }
    }

    private struct LanguageCatalog {
        var series: [Series]
        var masters: [Master]
    }

    private(set) var statuses: [Language: Status] = [:]
    private var catalogs: [Language: LanguageCatalog] = [:]
    private var seriesByID: [String: Series] = [:]
    private var trackCache: [String: [Track]] = [:]

    // Discourse-level search index (built lazily, in memory only)
    private(set) var index: [IndexedTrack] = []
    private(set) var indexProgress: Double = 0
    private(set) var isIndexing = false
    private(set) var indexComplete = false

    @ObservationIgnored private let api = OshoAPI()

    // MARK: Catalog

    func status(for language: Language) -> Status { statuses[language] ?? .idle }

    func series(for language: Language) -> [Series] { catalogs[language]?.series ?? [] }

    func masters(for language: Language) -> [Master] {
        (catalogs[language]?.masters ?? []).filter { !series(in: $0).isEmpty }
    }

    func series(in master: Master) -> [Series] {
        master.seriesIDs.compactMap { seriesByID[$0] }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    func cachedTracks(for series: Series) -> [Track]? { trackCache[series.id] }

    func loadAll() async {
        async let english: Void = loadIfNeeded(.english)
        async let hindi: Void = loadIfNeeded(.hindi)
        _ = await (english, hindi)
    }

    func loadIfNeeded(_ language: Language, force: Bool = false) async {
        switch status(for: language) {
        case .loading: return
        case .loaded where !force: return
        default: break
        }
        statuses[language] = .loading
        do {
            let response = try await api.catalog(language)
            var seen = Set<String>()
            let list = response.series
                .map { s -> Series in var s = s; s.language = language; return s }
                .filter { seen.insert($0.id).inserted }
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            for s in list { seriesByID[s.id] = s }
            let masters = response.masters
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            catalogs[language] = LanguageCatalog(series: list, masters: masters)
            statuses[language] = list.isEmpty ? .failed("The catalog came back empty.") : .loaded
        } catch {
            statuses[language] = .failed(error.localizedDescription)
        }
    }

    // MARK: Tracks

    func tracks(for series: Series) async throws -> [Track] {
        if let cached = trackCache[series.id] { return cached }
        let raw = try await api.tracks(seriesID: series.id)
        var seenURLs = Set<URL>()
        let tracks = raw
            .compactMap { t -> Track? in
                // drop records with no MP3 and duplicate records pointing at the same file
                guard let url = t.audioURL, seenURLs.insert(url).inserted else { return nil }
                var t = t
                t.seriesID = series.id
                return t
            }
            .sorted { ($0.number, $0.title) < ($1.number, $1.title) }
        trackCache[series.id] = tracks
        return tracks
    }

    // MARK: Search

    /// Fetches every series' track list (4 at a time) so individual discourses become searchable.
    func buildIndexIfNeeded() async {
        guard !isIndexing, !indexComplete else { return }
        isIndexing = true
        defer { isIndexing = false }

        await loadAll()
        let all = Language.allCases.flatMap { series(for: $0) }
        guard !all.isEmpty else { return }

        index = []          // safe to rebuild on retry: already-fetched series come from trackCache
        indexProgress = 0
        var done = 0
        var start = 0
        while start < all.count {
            let chunk = Array(all[start..<min(start + 4, all.count)])
            start += chunk.count
            await withTaskGroup(of: Void.self) { group in
                for s in chunk {
                    group.addTask { _ = try? await self.tracks(for: s) }
                }
            }
            for s in chunk {
                for t in trackCache[s.id] ?? [] {
                    index.append(IndexedTrack(track: t, series: s, key: t.title.searchKey))
                }
            }
            done += chunk.count
            indexProgress = Double(done) / Double(all.count)
        }
        indexComplete = statuses.values.allSatisfy { $0 == .loaded }
    }

    func search(_ query: String, trackLimit: Int = 150) -> SearchResults {
        let tokens = query.searchTokens
        guard !tokens.isEmpty else { return SearchResults() }
        let joined = tokens.joined(separator: " ")
        var results = SearchResults()

        for language in Language.allCases {
            results.masters += masters(for: language)
                .filter { $0.title.searchKey.matches(tokens: tokens) }
                .map { MasterRef(master: $0, language: language) }
        }

        let allSeries = Language.allCases.flatMap { series(for: $0) }
        results.series = allSeries
            .filter { $0.title.searchKey.matches(tokens: tokens) }
            .sorted { a, b in
                let ap = a.title.searchKey.hasPrefix(joined), bp = b.title.searchKey.hasPrefix(joined)
                if ap != bp { return ap }
                return a.title.localizedStandardCompare(b.title) == .orderedAscending
            }

        var hits: [IndexedTrack] = []
        for item in index where item.key.matches(tokens: tokens) {
            hits.append(item)
            if hits.count >= trackLimit { break }
        }
        results.tracks = hits
        return results
    }
}
