import Foundation

/// Thin client for the JSON API that oshoworld.com's own web app calls.
/// It is undocumented, so every field is decoded leniently (see Models.swift).
///
///   GET /api/audio/catalog/{english|hindi}          -> { series: [...], masters: [...], topics: [...] }
///   GET /api/audio/get-all-audios-list/{seriesId}   -> [ { _id, title, index, duration, file, ... } ]
///
/// `file` is a site-relative MP3 path, e.g.
///   /wp-content/uploads/2020/11/Hindi%20Audio/OSHO-Tao_Upanishad_001.mp3
struct OshoAPI {
    static let base = URL(string: "https://oshoworld.com")!

    enum APIError: LocalizedError {
        case badStatus(Int)
        var errorDescription: String? {
            switch self {
            case .badStatus(let code): return "oshoworld.com answered with HTTP \(code)."
            }
        }
    }

    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.urlCache = nil                                  // nothing written to disk
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = ["Accept": "application/json"]
        session = URLSession(configuration: config)
    }

    func catalog(_ language: Language) async throws -> CatalogResponse {
        try await get("api/audio/catalog/\(language.rawValue)")
    }

    func tracks(seriesID: String) async throws -> [Track] {
        let response: TrackListResponse = try await get("api/audio/get-all-audios-list/\(seriesID)")
        return response.items
    }

    private func get<T: Decodable>(_ path: String) async throws -> T {
        let url = Self.base.appending(path: path)
        var lastError: Error = APIError.badStatus(-1)
        for attempt in 0..<3 {                                  // small retry for flaky mobile networks
            do {
                let (data, response) = try await session.data(from: url)
                let code = (response as? HTTPURLResponse)?.statusCode ?? -1
                guard (200..<300).contains(code) else { throw APIError.badStatus(code) }
                return try JSONDecoder().decode(T.self, from: data)
            } catch {
                lastError = error
                if error is DecodingError { break }                    // retrying won't help
                if let apiError = error as? APIError, case .badStatus(let code) = apiError,
                   code < 500, code != 429 { break }
                try? await Task.sleep(for: .milliseconds(400 * (attempt + 1)))
            }
        }
        throw lastError
    }

    /// Turns a site-relative path ("uploads/x y.jpg", "/wp-content/...%20...mp3") or an absolute URL
    /// into a correctly percent-encoded HTTPS URL. Paths are decoded once, then re-encoded once,
    /// so both raw spaces and already-encoded "%20" end up right.
    static func mediaURL(_ raw: String?) -> URL? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty,
              !raw.contains("no_image") else { return nil }

        var host = base.host() ?? "oshoworld.com"
        var path = raw
        if let schemeEnd = raw.range(of: "://") {
            let rest = raw[schemeEnd.upperBound...]
            guard let slash = rest.firstIndex(of: "/") else { return nil }
            host = String(rest[..<slash])
            path = String(rest[slash...])
        }
        if let q = path.firstIndex(of: "?") { path = String(path[..<q]) }

        let decoded = path.removingPercentEncoding ?? path
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = decoded.hasPrefix("/") ? decoded : "/" + decoded   // setter percent-encodes
        return components.url
    }
}
