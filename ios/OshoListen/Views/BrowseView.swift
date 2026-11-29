import SwiftUI

struct BrowseView: View {
    @Environment(Library.self) private var library
    @State private var language: Language = .english
    @State private var filter = ""

    private struct LetterGroup: Identifiable {
        let letter: String
        let series: [Series]
        var id: String { letter }
    }

    var body: some View {
        content
            .navigationTitle("Osho Discourses")
            .searchable(text: $filter, prompt: "Filter \(language == .english ? "English" : "Hindi") series")
            .refreshable { await library.loadIfNeeded(language, force: true) }
    }

    @ViewBuilder
    private var content: some View {
        switch library.status(for: language) {
        case .idle, .loading:
            VStack(spacing: 16) {
                languagePicker.padding(.horizontal)
                Spacer()
                ProgressView("Loading catalog…")
                Spacer()
            }
        case .failed(let message):
            VStack(spacing: 16) {
                languagePicker.padding(.horizontal)
                ContentUnavailableView {
                    Label("Couldn't load", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try again") { Task { await library.loadIfNeeded(language, force: true) } }
                        .buttonStyle(.borderedProminent)
                }
            }
        case .loaded:
            list
        }
    }

    private var languagePicker: some View {
        Picker("Language", selection: $language) {
            ForEach(Language.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
    }

    private var list: some View {
        let tokens = filter.searchTokens
        let all = library.series(for: language)
        let shown = tokens.isEmpty ? all : all.filter { $0.title.searchKey.matches(tokens: tokens) }
        let masters = library.masters(for: language)

        return List {
            Section {
                languagePicker
            } footer: {
                Text("\(all.count) series · \(all.reduce(0) { $0 + max($1.count, 0) }) discourses")
            }

            if tokens.isEmpty && !masters.isEmpty {
                Section("Masters & Traditions") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 14) {
                            ForEach(masters) { m in
                                NavigationLink(value: Route.master(MasterRef(master: m, language: language))) {
                                    MasterCard(master: m, seriesCount: library.series(in: m).count)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                    .listRowInsets(EdgeInsets())
                }
            }

            ForEach(grouped(shown)) { group in
                Section(group.letter) {
                    ForEach(group.series) { s in
                        NavigationLink(value: Route.series(s)) { SeriesRow(series: s) }
                    }
                }
            }

            if shown.isEmpty {
                Text("No series match “\(filter)”. Try the Search tab to search inside discourses too.")
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
    }

    private func grouped(_ list: [Series]) -> [LetterGroup] {
        let dict = Dictionary(grouping: list, by: \.sortLetter)
        return dict.keys
            .sorted { a, b in
                if a == "#" { return false }
                if b == "#" { return true }
                return a.localizedStandardCompare(b) == .orderedAscending
            }
            .map { LetterGroup(letter: $0, series: dict[$0] ?? []) }
    }
}

struct MasterView: View {
    let ref: MasterRef
    @Environment(Library.self) private var library

    var body: some View {
        let list = library.series(in: ref.master)
        List(list) { s in
            NavigationLink(value: Route.series(s)) { SeriesRow(series: s) }
        }
        .navigationTitle(ref.master.title)
        .overlay {
            if list.isEmpty {
                ContentUnavailableView("No series", systemImage: "music.note.list")
            }
        }
    }
}
