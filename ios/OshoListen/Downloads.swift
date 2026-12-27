import Foundation
import Observation

/// Opt-in downloads. Nothing is saved unless the user taps a download button.
/// Files go to Documents/Osho Listen/<Series>/<Discourse>.mp3, which the Files app shows under
/// "On My iPhone › Osho Listen" (Info.plist: UIFileSharingEnabled + LSSupportsOpeningDocumentsInPlace).
@MainActor
@Observable
final class Downloads {
    enum State: Equatable {
        case none
        case downloading(Double)
        case done
    }

    private(set) var states: [String: State] = [:]
    private(set) var lastError: String?

    @ObservationIgnored private var tasks: [String: (task: URLSessionDownloadTask, observation: NSKeyValueObservation)] = [:]

    static let root: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appending(path: "Osho Listen", directoryHint: .isDirectory)

    // MARK: Paths

    func localFile(_ track: Track, in series: Series) -> URL {
        let stem = track.title.hasPrefix(series.title) ? track.title : "\(series.title) - \(track.title)"
        return Self.root
            .appending(path: Self.safeName(series.title), directoryHint: .isDirectory)
            .appending(path: Self.safeName(stem) + ".mp3", directoryHint: .notDirectory)
    }

    func state(_ track: Track, in series: Series) -> State {
        if let s = states[track.id], s != .none { return s }
        let exists = FileManager.default.fileExists(atPath: localFile(track, in: series).path(percentEncoded: false))
        return exists ? .done : .none
    }

    /// Downloaded copy if there is one, otherwise the stream URL.
    func playableURL(_ track: Track, in series: Series?) -> URL? {
        if let series, state(track, in: series) == .done { return localFile(track, in: series) }
        return track.audioURL
    }

    // MARK: Actions

    func toggle(_ track: Track, in series: Series) {
        switch state(track, in: series) {
        case .none: start(track, in: series)
        case .downloading: cancel(track)
        case .done: break
        }
    }

    func downloadAll(_ tracks: [Track], in series: Series) {
        for t in tracks where state(t, in: series) == .none { start(t, in: series) }
    }

    func cancel(_ track: Track) {
        tasks[track.id]?.task.cancel()
    }

    func delete(_ track: Track, in series: Series) {
        try? FileManager.default.removeItem(at: localFile(track, in: series))
        states[track.id] = State.none
    }

    func clearError() { lastError = nil }

    private func start(_ track: Track, in series: Series) {
        guard let remote = track.audioURL, tasks[track.id] == nil else { return }
        let id = track.id
        states[id] = .downloading(0)
        lastError = nil
        let pair = Self.makeTask(
            url: remote,
            destination: localFile(track, in: series),
            onProgress: { [weak self] fraction in
                Task { @MainActor in
                    guard let self, case .downloading? = self.states[id] else { return }
                    self.states[id] = .downloading(fraction)
                }
            },
            onFinish: { [weak self] error in
                Task { @MainActor in self?.finish(id, error: error) }
            }
        )
        tasks[id] = pair
        pair.task.resume()
    }

    private func finish(_ id: String, error: String?) {
        tasks[id] = nil
        if let error {
            states[id] = State.none
            if error != Self.cancelled { lastError = "Download failed: \(error)" }
        } else {
            states[id] = .done
        }
    }

    // MARK: Plumbing (deliberately off the main actor: URLSession calls these on its own queues)

    nonisolated private static let cancelled = "cancelled"

    nonisolated private static func makeTask(
        url: URL,
        destination: URL,
        onProgress: @escaping @Sendable (Double) -> Void,
        onFinish: @escaping @Sendable (String?) -> Void
    ) -> (task: URLSessionDownloadTask, observation: NSKeyValueObservation) {
        let task = URLSession.shared.downloadTask(with: url) { tmp, response, error in
            if let error {
                onFinish((error as NSError).code == NSURLErrorCancelled ? cancelled : error.localizedDescription)
                return
            }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 200
            guard let tmp, (200..<300).contains(code) else {
                onFinish("HTTP \(code)")
                return
            }
            // The temp file is deleted when this handler returns, so move it now.
            do {
                let fm = FileManager.default
                try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: destination.path(percentEncoded: false)) { try fm.removeItem(at: destination) }
                try fm.moveItem(at: tmp, to: destination)
                onFinish(nil)
            } catch {
                onFinish(error.localizedDescription)
            }
        }
        let observation = task.progress.observe(\.fractionCompleted) { progress, _ in
            onProgress(progress.fractionCompleted)
        }
        return (task, observation)
    }

    nonisolated private static func safeName(_ s: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let cleaned = s.unicodeScalars.map { bad.contains($0) ? " " : String($0) }.joined()
        let collapsed = cleaned.split(separator: " ").joined(separator: " ")
        return collapsed.isEmpty ? "Untitled" : String(collapsed.prefix(120))
    }
}
