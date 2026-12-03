import Foundation

enum BrowserMedia {
    /// Brave's scripting interface accepts JavaScript for one specified tab.
    /// The tab identifier comes from Brave on Connect, so switching tabs doesn't move the controls.
    static func script(command: Media.Command, tabID: Int?, seekTo: TimeInterval? = nil) -> String {
        let action: String
        switch command {
        case .refresh: action = ""
        case .toggle: action = "if (media.paused) media.play().catch(() => {}); else media.pause();"
        case .previous: action = "if (Number.isFinite(media.duration)) media.currentTime = Math.max(0, media.currentTime - 15);"
        case .next: action = "if (Number.isFinite(media.duration)) media.currentTime = Math.min(media.duration, media.currentTime + 15);"
        }

        let inspect = """
        (() => {
            const players = Array.from(document.querySelectorAll('audio, video'));
            const media = players.find(el => !el.paused && !el.ended) ||
                          players.find(el => el.currentSrc && el.readyState > 0);
            if (!media) return '';
            \(seekTo.map { "media.currentTime = \($0);" } ?? action)
            const info = navigator.mediaSession && navigator.mediaSession.metadata;
            const artwork = info && info.artwork.length ? info.artwork[info.artwork.length - 1].src : '';
            return [media.paused ? 'paused' : 'playing', (info && info.title) || document.title,
                    (info && info.artist) || '', (info && info.album) || '', String(media.currentTime),
                    '', artwork, Number.isFinite(media.duration) ? String(media.duration) : '0'].join(String.fromCharCode(30));
        })()
        """
        let js = inspect.replacingOccurrences(of: "\n", with: " ")
        let resolve: String
        if let tabID {
            resolve = """
            repeat with openedWindow in windows
                set matchingTabs to tabs of openedWindow whose id is "\(tabID)"
                if (count of matchingTabs) > 0 then
                    set targetTab to item 1 of matchingTabs
                    exit repeat
                end if
            end repeat
            """
        } else {
            resolve = "if (count of windows) > 0 then set targetTab to active tab of front window"
        }
        return """
        tell application id "com.brave.Browser"
            set targetTab to missing value
            \(resolve)
            if targetTab is missing value then return "closed"
            set metadataText to execute targetTab javascript "\(js)"
            set tabNumber to (id of targetTab) as text
        end tell
        if metadataText is "" then return "empty" & (ASCII character 30) & tabNumber
        return metadataText & (ASCII character 30) & tabNumber
        """
    }
}
