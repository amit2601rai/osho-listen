import Foundation

// MARK: - Language

enum Language: String, CaseIterable, Identifiable, Hashable {
    case english
    case hindi

    var id: String { rawValue }
    var title: String { self == .english ? "English" : "हिन्दी" }
}

// MARK: - Series (one discourse series, e.g. "Tao Upanishad")

struct Series: Identifiable, Hashable, Decodable {
    let id: String
    let title: String
    let slug: String
    let sortIndex: Int
    let imagePath: String?
    let count: Int
    /// Not part of the JSON; filled in by `Library` after decoding.
    var language: Language = .english

    enum CodingKeys: String, CodingKey {
        case id = "_id", title, slug, index, image, count
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = (c.flexibleString(.title) ?? "Untitled").trimmingCharacters(in: .whitespacesAndNewlines)
        slug = c.flexibleString(.slug) ?? ""
        sortIndex = c.flexibleInt(.index) ?? Int.max
        imagePath = c.flexibleString(.image)
        count = c.flexibleInt(.count) ?? 0
    }

    var imageURL: URL? { OshoAPI.mediaURL(imagePath) }

    /// First letter used for the A–Z sections.
    var sortLetter: String {
        guard let ch = title.first(where: { !$0.isWhitespace }) else { return "#" }
        return ch.isLetter ? String(ch).uppercased() : "#"
    }
}

// MARK: - Master (category: "Buddha And Buddhist", "Kabir", "Zen" ...)

struct Master: Identifiable, Hashable, Decodable {
    let id: String
    let title: String
    let seriesIDs: [String]
    let imagePaths: [String]

    enum CodingKeys: String, CodingKey {
        case id = "_id", title, seriesList = "series_list", image, images
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = (c.flexibleString(.title) ?? "Untitled").trimmingCharacters(in: .whitespacesAndNewlines)
        seriesIDs = (try? c.decode([IDRef].self, forKey: .seriesList))?.map(\.id) ?? []
        let many = (try? c.decode([String].self, forKey: .images)) ?? []
        let one = c.flexibleString(.image).map { [$0] } ?? []
        imagePaths = (many + one).filter { !$0.contains("no_image") }
    }

    var imageURL: URL? { imagePaths.lazy.compactMap { OshoAPI.mediaURL($0) }.first }
}

/// A master only makes sense together with the language catalog it came from.
struct MasterRef: Identifiable, Hashable {
    let master: Master
    let language: Language
    var id: String { language.rawValue + "-" + master.id }
}

// MARK: - Track (one discourse = one MP3)

struct Track: Identifiable, Hashable, Decodable {
    let id: String
    let title: String
    var seriesID: String
    let number: Int
    let durationText: String?
    let filePath: String?

    enum CodingKeys: String, CodingKey {
        case id = "_id", title, seriesID = "series_id", index, audioIndex = "audio_index", duration, file
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = (c.flexibleString(.title) ?? "Untitled").trimmingCharacters(in: .whitespacesAndNewlines)
        seriesID = c.flexibleString(.seriesID) ?? ""
        number = c.flexibleInt(.index) ?? c.flexibleInt(.audioIndex) ?? 0
        durationText = c.flexibleString(.duration)
        filePath = c.flexibleString(.file)
    }

    var audioURL: URL? { OshoAPI.mediaURL(filePath) }

    /// "01:25:26" -> 5126 seconds
    var durationSeconds: Double? {
        guard let text = durationText else { return nil }
        let parts = text.split(separator: ":").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard !parts.isEmpty else { return nil }
        return parts.reduce(0) { $0 * 60 + $1 }
    }
}

// MARK: - API envelopes

struct CatalogResponse: Decodable {
    let series: [Series]
    let masters: [Master]

    enum CodingKeys: String, CodingKey { case series, masters }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        series = (try? c.decode(Lossy<Series>.self, forKey: .series))?.items ?? []
        masters = (try? c.decode(Lossy<Master>.self, forKey: .masters))?.items ?? []
    }
}

/// The track endpoint returns a bare JSON array today; this also tolerates `{ "data": [...] }`.
struct TrackListResponse: Decodable {
    let items: [Track]

    init(from decoder: Decoder) throws {
        if let list = try? Lossy<Track>(from: decoder) {
            items = list.items
            return
        }
        let c = try decoder.container(keyedBy: AnyKey.self)
        for key in c.allKeys {
            if let list = try? c.decode(Lossy<Track>.self, forKey: key), !list.items.isEmpty {
                items = list.items
                return
            }
        }
        items = []
    }
}

// MARK: - Lenient decoding helpers

/// Decodes an array, silently skipping elements that fail to decode.
struct Lossy<T: Decodable>: Decodable {
    let items: [T]

    private struct Skip: Decodable {
        init(from decoder: Decoder) throws {}
    }

    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        var out: [T] = []
        while !c.isAtEnd {
            if let value = try? c.decode(T.self) {
                out.append(value)
            } else {
                _ = try? c.decode(Skip.self)   // advance past the bad element
            }
        }
        items = out
    }
}

/// An ID that may arrive as `"abc"` or as `{ "_id": "abc" }`.
struct IDRef: Decodable {
    let id: String
    private enum K: String, CodingKey { case id = "_id" }

    init(from decoder: Decoder) throws {
        if let s = try? decoder.singleValueContainer().decode(String.self) {
            id = s
        } else {
            id = try decoder.container(keyedBy: K.self).decode(String.self, forKey: .id)
        }
    }
}

struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int?
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { self.stringValue = String(intValue); self.intValue = intValue }
}

extension KeyedDecodingContainer {
    func flexibleString(_ key: Key) -> String? {
        if let s = try? decode(String.self, forKey: key) { return s }
        if let i = try? decode(Int.self, forKey: key) { return String(i) }
        if let d = try? decode(Double.self, forKey: key) { return String(d) }
        return nil
    }

    func flexibleInt(_ key: Key) -> Int? {
        if let i = try? decode(Int.self, forKey: key) { return i }
        if let s = try? decode(String.self, forKey: key) { return Int(s.trimmingCharacters(in: .whitespaces)) }
        if let d = try? decode(Double.self, forKey: key) { return Int(d) }
        return nil
    }
}

// MARK: - Search normalisation

extension String {
    /// Lowercased, accent-folded, punctuation replaced by single spaces.
    var searchKey: String {
        let folded = folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let scalars = folded.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(scalars).split(separator: " ").joined(separator: " ")
    }

    var searchTokens: [String] { searchKey.split(separator: " ").map(String.init) }

    /// True when every query token appears somewhere in this (already normalised) key.
    func matches(tokens: [String]) -> Bool {
        !tokens.isEmpty && tokens.allSatisfy { contains($0) }
    }
}

// MARK: - Natural ordering

private let volumeWords: Set<String> = ["vol", "volume", "part", "pt", "bhag", "bhaag", "khand", "book",
                                        "chapter", "adhyay", "adhyaya"]

private func romanValue(_ s: String) -> Int {
    // Canonical numerals I...XXXIX only, so ordinary words are never mistaken for numbers.
    guard !s.isEmpty, s.range(of: "^x{0,3}(ix|iv|v?i{0,3})$", options: .regularExpression) != nil else { return 0 }
    let values: [Character: Int] = ["i": 1, "v": 5, "x": 10]
    let chars = Array(s)
    var total = 0
    for (i, ch) in chars.enumerated() {
        let a = values[ch]!, b = i + 1 < chars.count ? values[chars[i + 1]]! : 0
        total += a < b ? -a : a
    }
    return total
}

extension String {
    /// "Geeta Darshan Vol-02" -> "geeta darshan vol 02"; "Bhag IV" -> "bhag 4".
    var naturalSortKey: String {
        let words = lowercased()
            .split(whereSeparator: { !($0.isLetter || $0.isNumber) })
            .map(String.init)
        return words.enumerated().map { i, w in
            if i > 0, volumeWords.contains(words[i - 1]), romanValue(w) > 0 { return String(romanValue(w)) }
            return w
        }.joined(separator: " ")
    }

    /// Finder-style order: numbers by value ("Vol 2" < "Vol 10"), Roman volume numbers as numbers.
    func naturallyPrecedes(_ other: String) -> Bool {
        naturalSortKey.localizedStandardCompare(other.naturalSortKey) == .orderedAscending
    }
}

extension Array where Element == Track {
    /// Trust the site's index when it is complete and unique; otherwise order by title.
    func naturallyOrdered() -> [Track] {
        let numbers = map(\.number)
        let indexIsReliable = numbers.allSatisfy { $0 > 0 } && Set(numbers).count == numbers.count
        return sorted { a, b in
            if indexIsReliable, a.number != b.number { return a.number < b.number }
            if a.title.naturalSortKey != b.title.naturalSortKey { return a.title.naturallyPrecedes(b.title) }
            return a.number < b.number
        }
    }
}

// MARK: - Time formatting

func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    let s = Int(seconds.rounded(.down))
    let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}
