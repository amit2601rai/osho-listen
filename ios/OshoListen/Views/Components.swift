import SwiftUI

struct Artwork: View {
    let url: URL?
    var size: CGFloat = 56

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [.orange.opacity(0.85), .brown],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "waveform")
                        .font(.system(size: size * 0.35, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.14, style: .continuous))
    }
}

struct SeriesRow: View {
    let series: Series
    var showLanguage = false

    var body: some View {
        HStack(spacing: 12) {
            Artwork(url: series.imageURL, size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(series.title).font(.body).lineLimit(2)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if series.count > 0 { parts.append("\(series.count) discourse\(series.count == 1 ? "" : "s")") }
        if showLanguage { parts.append(series.language.title) }
        return parts.joined(separator: " · ")
    }
}

struct TrackRow: View {
    let track: Track
    var subtitle: String? = nil
    var isCurrent = false
    var isPlaying = false

    var body: some View {
        HStack(spacing: 12) {
            Text(track.number > 0 ? String(format: "%02d", track.number) : "–")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 28, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .foregroundStyle(isCurrent ? Color.accentColor : .primary)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    if let subtitle { Text(subtitle).lineLimit(1) }
                    if let d = track.durationSeconds { Text(formatTime(d)) }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if isCurrent {
                Image(systemName: isPlaying ? "speaker.wave.2.fill" : "pause.circle")
                    .foregroundStyle(Color.accentColor)
                    .symbolEffect(.variableColor.iterative, isActive: isPlaying)
            }
        }
        .contentShape(Rectangle())
    }
}

struct MasterCard: View {
    let master: Master
    let seriesCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Artwork(url: master.imageURL, size: 112)
            Text(master.title)
                .font(.caption.weight(.semibold))
                .lineLimit(2)
                .foregroundStyle(.primary)
            Text("\(seriesCount) series")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(width: 112, alignment: .leading)
    }
}
