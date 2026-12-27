import SwiftUI

// MARK: - Mini player pinned above the tab bar

struct MiniPlayerInset: ViewModifier {
    @Environment(Player.self) private var player
    @Environment(Downloads.self) private var downloads
    @State private var showNowPlaying = false

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if player.current != nil {
                    MiniPlayerBar { showNowPlaying = true }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 6)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .sheet(isPresented: $showNowPlaying) {
                NowPlayingView()
                    .environment(player)
                    .environment(downloads)
                    .presentationDragIndicator(.visible)
            }
    }
}

extension View {
    func miniPlayerInset() -> some View { modifier(MiniPlayerInset()) }
}

struct MiniPlayerBar: View {
    @Environment(Player.self) private var player
    let onOpen: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Artwork(url: player.series?.imageURL, size: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text(player.current?.title ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(player.series?.title ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                Button { player.togglePlayPause() } label: {
                    Group {
                        if player.isBuffering { ProgressView() }
                        else { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill") }
                    }
                    .font(.title3)
                    .frame(width: 36, height: 36)
                }
                Button { player.skip(by: 30) } label: {
                    Image(systemName: "goforward.30").font(.title3).frame(width: 36, height: 36)
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            ProgressView(value: player.duration > 0 ? min(player.currentTime / player.duration, 1) : 0)
                .progressViewStyle(.linear)
                .scaleEffect(x: 1, y: 0.6)
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
    }
}

// MARK: - Full-screen player

struct NowPlayingView: View {
    @Environment(Player.self) private var player
    @State private var scrubValue: Double = 0
    @State private var isScrubbing = false

    private let rates: [Float] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
    private let sleepOptions = [15, 30, 45, 60, 90]

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Artwork(url: player.series?.imageURL, size: 260)
                    .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
                    .padding(.top, 36)

                VStack(spacing: 4) {
                    Text(player.current?.title ?? "Nothing playing")
                        .font(.title3.weight(.bold))
                        .multilineTextAlignment(.center)
                    Text(player.series?.title ?? "")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal)

                scrubber
                transport
                extras

                if let error = player.errorMessage {
                    Text(error).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
                }

                upNext
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
    }

    private var shownTime: Double { isScrubbing ? scrubValue : player.currentTime }

    private var scrubber: some View {
        VStack(spacing: 4) {
            Slider(
                value: Binding(get: { shownTime }, set: { scrubValue = $0 }),
                in: 0...max(player.duration, 1),
                onEditingChanged: { editing in
                    if editing {
                        scrubValue = player.currentTime
                        isScrubbing = true
                    } else {
                        player.seek(to: scrubValue)
                        isScrubbing = false
                    }
                }
            )
            HStack {
                Text(formatTime(shownTime))
                Spacer()
                Text("-" + formatTime(max(player.duration - shownTime, 0)))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    private var transport: some View {
        HStack(spacing: 0) {
            control("backward.end.fill", size: 22) { player.previous() }
            control("gobackward.15", size: 28) { player.skip(by: -15) }
            Button { player.togglePlayPause() } label: {
                ZStack {
                    Circle().fill(Color.accentColor).frame(width: 72, height: 72)
                    if player.isBuffering {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            control("goforward.30", size: 28) { player.skip(by: 30) }
            control("forward.end.fill", size: 22) { player.next() }
                .disabled(!player.hasNext)
        }
        .buttonStyle(.plain)
    }

    private func control(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size)).frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    private var extras: some View {
        HStack {
            Menu {
                ForEach(rates, id: \.self) { r in
                    Button { player.setRate(r) } label: {
                        if r == player.rate { Label(rateLabel(r), systemImage: "checkmark") } else { Text(rateLabel(r)) }
                    }
                }
            } label: {
                Label(rateLabel(player.rate), systemImage: "speedometer")
            }

            Spacer()

            if let track = player.current, let series = player.series {
                DownloadButton(track: track, series: series)
                Spacer()
            }

            Menu {
                Button("Off") { player.setSleepTimer(minutes: nil) }
                ForEach(sleepOptions, id: \.self) { m in
                    Button("\(m) minutes") { player.setSleepTimer(minutes: m) }
                }
                Button("End of this discourse") { player.sleepAtEndOfCurrentTrack() }
            } label: {
                if let end = player.sleepTimerEnd {
                    Label { Text(end, style: .timer) } icon: { Image(systemName: "moon.zzz.fill") }
                } else if player.sleepAtEndOfTrack {
                    Label("End of discourse", systemImage: "moon.zzz.fill")
                } else {
                    Label("Sleep", systemImage: "moon.zzz")
                }
            }
        }
        .font(.subheadline.weight(.medium))
    }

    private func rateLabel(_ r: Float) -> String { String(format: "%g×", r) }

    @ViewBuilder
    private var upNext: some View {
        let next = player.upNext.prefix(30)
        if !next.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("Up next").font(.headline).padding(.bottom, 8)
                ForEach(Array(next.enumerated()), id: \.element.id) { offset, track in
                    Button {
                        if let i = player.currentIndex { player.jump(to: i + 1 + offset) }
                    } label: {
                        TrackRow(track: track).padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                    Divider()
                }
            }
        }
    }
}
