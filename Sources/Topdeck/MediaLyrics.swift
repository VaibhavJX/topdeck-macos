import SwiftUI

struct TimedLyric: Equatable {
    let time: TimeInterval
    let text: String

    static func parse(_ input: String) -> [TimedLyric] {
        var lines: [TimedLyric] = []
        for line in input.components(separatedBy: .newlines) {
            var rest = line[...]
            var times: [TimeInterval] = []
            while rest.first == "[", let end = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<end]
                let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
                guard parts.count == 2, let minutes = Int(parts[0]), minutes >= 0,
                      let seconds = Double(parts[1]), seconds >= 0, seconds < 60 else { break }
                times.append(TimeInterval(minutes) * 60 + seconds)
                rest = rest[rest.index(after: end)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            for time in times { lines.append(TimedLyric(time: time, text: text)) }
        }
        return lines.sorted { $0.time < $1.time }
    }
}

struct TrackRecord: Hashable {
    let title: String
    let artist: String
    let album: String
    var duration: Double = 0

    var request: URLRequest? {
        guard !title.isEmpty, !artist.isEmpty else { return nil }
        var url = URLComponents()
        url.scheme = "https"
        url.host = "lrclib.net"
        url.path = "/api/get"
        var query = [URLQueryItem(name: "track_name", value: title),
                     URLQueryItem(name: "artist_name", value: artist)]
        if !album.isEmpty { query.append(URLQueryItem(name: "album_name", value: album)) }
        if (1...3600).contains(duration) {
            query.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded()))))
        }
        url.queryItems = query
        // The server reads query parameters as form data, where an unescaped + is a space.
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let destination = url.url else { return nil }
        var request = URLRequest(url: destination, timeoutInterval: 12)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1"
        request.setValue("Topdeck/\(version) (local.topdeck.mac)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }
}

private struct LyricsResponse: Decodable {
    let instrumental: Bool
    let plainLyrics: String?
    let syncedLyrics: String?
}

@MainActor
private final class LyricsLookup: ObservableObject {
    @Published var lines: [TimedLyric] = []
    @Published var plain = ""
    @Published var status = ""
    private var nextAllowed = Date.distantPast
    private var loadedTrack: TrackRecord?

    func reset() {
        loadedTrack = nil
        lines = []
        plain = ""
        status = ""
    }

    func load(_ track: TrackRecord) async {
        guard loadedTrack != track else { return }
        reset()
        guard let request = track.request else { return }
        guard Date.now >= nextAllowed else {
            status = "Lyrics service is busy. Try again later."
            return
        }
        loadedTrack = track
        status = "Looking up lyrics…"
        do {
            let (data, result) = try await URLSession.shared.data(for: request)
            try Task.checkCancellation()
            guard let response = result as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            switch response.statusCode {
            case 200:
                let record = try JSONDecoder().decode(LyricsResponse.self, from: data)
                lines = TimedLyric.parse(record.syncedLyrics ?? "")
                plain = record.plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                status = record.instrumental ? "Instrumental" :
                    (lines.isEmpty && plain.isEmpty ? "No lyrics for this track." : "")
            case 404:
                status = "No matching lyrics on LRCLIB."
            case 429, 503:
                let seconds = Double(response.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60
                nextAllowed = Date.now.addingTimeInterval(max(1, seconds) + Double.random(in: 0...1))
                loadedTrack = nil
                status = "Lyrics service is busy. Try again later."
            default: throw URLError(.badServerResponse)
            }
        } catch {
            if Task.isCancelled {
                if loadedTrack == track { loadedTrack = nil }
                return
            }
            status = "Couldn’t load lyrics. Check the connection and retry."
            loadedTrack = nil
        }
    }
}

struct MediaLyricsView: View {
    @ObservedObject var media: Media
    @StateObject private var lookup = LyricsLookup()
    @AppStorage("onlineLyrics") private var online = false
    @State private var expanded = true
    @State private var retry = 0

    private struct Load: Hashable {
        let track: TrackRecord
        let active: Bool
        let retry: Int
    }

    var body: some View {
        let track = TrackRecord(title: media.track, artist: media.artist, album: media.album, duration: media.duration)
        DisclosureGroup("Lyrics", isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Look up synced lyrics on LRCLIB", isOn: $online)
                    .help("Sends the current track title, artist, album, and duration to lrclib.net.")
                if media.track.isEmpty {
                    Text("Connect a player with a track queued.")
                } else {
                    let plain = lookup.plain.isEmpty ? media.embeddedLyrics : lookup.plain
                    if !lookup.lines.isEmpty && online {
                        TimelineView(.periodic(from: .now, by: 0.35)) { timeline in
                            let position = media.playbackPosition(at: timeline.date)
                            let lines = lookup.lines
                            let active = lines.lastIndex { $0.time <= position }
                            let next = (active ?? -1) + 1
                            VStack(alignment: .leading, spacing: 5) {
                                if let active, !lines[active].text.isEmpty {
                                    Text(lines[active].text).font(.body.weight(.semibold))
                                }
                                if lines.indices.contains(next) {
                                    Text(lines[next].text).foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else if !plain.isEmpty {
                        Text(plain).font(.callout).textSelection(.enabled)
                    } else if !online {
                        Text("Enable online lookup to find lyrics for this track.").foregroundStyle(.secondary)
                    }
                    if online && track.request == nil && plain.isEmpty {
                        Text("Lyrics lookup needs the track title and artist.").font(.caption).foregroundStyle(.secondary)
                    }
                    if online && !lookup.status.isEmpty {
                        Text(lookup.status).font(.caption).foregroundStyle(.secondary)
                        if lookup.status.hasPrefix("Couldn’t") || lookup.status.contains("busy") {
                            Button("Retry") { retry += 1 }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
        }
        .task(id: Load(track: track, active: online && expanded, retry: retry)) {
            if online && expanded {
                await lookup.load(track)
            } else {
                lookup.reset()
            }
        }
    }
}
