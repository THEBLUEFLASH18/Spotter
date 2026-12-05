import Foundation

// Finds YouTube videos for a coding step and turns their captions into a compact,
// timestamped text block an AI model can pick a moment from. Everything that touches
// the helper (yt-dlp) is in `search` and `details`; every parsing step is a pure function.

struct VideoResult: Equatable {
    let id: String
    let title: String
    let channel: String
    let duration: Int
    let views: Int?
}

struct VideoChapter: Equatable {
    let start: Int
    let title: String
}

struct VideoCandidate: Equatable {
    let result: VideoResult
    let chapters: [VideoChapter]
    /// Compressed "m:ss text" lines; may be empty.
    let transcript: String
}

struct CaptionLine: Equatable {
    let seconds: Double
    let text: String
}

enum VideoFinder {

    static let searchTimeout: TimeInterval = 25
    static let detailsTimeout: TimeInterval = 30
    /// Seconds of speech per transcript line.
    static let transcriptBucket = 15
    /// About 3,000 tokens of transcript per video.
    static let transcriptLimit = 12_000

    // MARK: Search

    /// Search for up to `count` videos.
    static func search(_ query: String, count: Int, helper: URL) async throws -> [VideoResult] {
        guard let arguments = searchArguments(query: query, count: count) else {
            throw VideoError(message: "There was nothing to search YouTube for.")
        }
        let output = try await VideoHelper.run(helper, arguments, timeout: searchTimeout)
        if output.status != 0 {
            // A partial failure can still print usable JSON; only give up if it did not.
            if let partial = try? parseSearch(output.stdout), !partial.isEmpty { return partial }
            throw describe(stderr: output.stderr, status: output.status)
        }
        return try parseSearch(output.stdout)
    }

    /// Pure: the helper arguments for a search, or nil when the query is empty once tidied.
    /// The query is a single argv entry behind "--" and a "ytsearchN:" prefix, so it can
    /// never be read as an option or as a URL.
    static func searchArguments(query: String, count: Int) -> [String]? {
        let tidy = tidied(query, limit: 200)
        guard !tidy.isEmpty else { return nil }
        let number = min(max(count, 1), 25)
        return [
            "--ignore-config", "--no-warnings",
            "--flat-playlist", "--dump-single-json",
            "--socket-timeout", "15",
            "--", "ytsearch\(number):\(tidy)",
        ]
    }

    /// Pure: parses the flat-playlist JSON into results (skips entries without a valid id
    /// or a title, live streams, and anything whose URL is a /shorts/ link).
    static func parseSearch(_ data: Data) throws -> [VideoResult] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let entries = root["entries"] as? [Any] else {
            throw VideoError(message: "YouTube's search results came back in a form Spotter couldn't read. Updating the video helper may fix this.")
        }
        var results: [VideoResult] = []
        var seen = Set<String>()
        for case let entry as [String: Any] in entries {
            guard let id = entry["id"] as? String, isValidID(id), !seen.contains(id) else { continue }
            let title = tidied(entry["title"] as? String ?? "", limit: 300)
            guard !title.isEmpty else { continue }
            if let status = entry["live_status"] as? String,
               ["is_live", "is_upcoming", "post_live"].contains(status) { continue }
            if entry["is_live"] as? Bool == true { continue }
            if integer(entry["concurrent_view_count"]) != nil { continue }
            if let url = entry["url"] as? String, url.contains("/shorts/") { continue }
            if let url = entry["webpage_url"] as? String, url.contains("/shorts/") { continue }
            let channel = tidied((entry["channel"] as? String) ?? (entry["uploader"] as? String) ?? "", limit: 120)
            seen.insert(id)
            results.append(VideoResult(id: id,
                                       title: title,
                                       channel: channel,
                                       duration: max(0, integer(entry["duration"]) ?? 0),
                                       views: integer(entry["view_count"]).map { max(0, $0) }))
        }
        return results
    }

    /// Pure: keeps videos of a sensible length for a tutorial (2 to 40 minutes), ranks by
    /// how many distinct query words appear in the title (case-insensitive, ignoring words
    /// shorter than 3 letters), then by views; returns at most `limit`.
    static func shortlist(_ results: [VideoResult], query: String, limit: Int) -> [VideoResult] {
        guard limit > 0 else { return [] }
        let words = Set(query.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { $0.count >= 3 })
        let scored = results.enumerated()
            .filter { (120...2400).contains($0.element.duration) }
            .map { item -> (index: Int, score: Int, views: Int, result: VideoResult) in
                let title = item.element.title.lowercased()
                let score = words.reduce(0) { $0 + (title.contains($1) ? 1 : 0) }
                return (item.offset, score, item.element.views ?? -1, item.element)
            }
            .sorted { a, b in
                if a.score != b.score { return a.score > b.score }
                if a.views != b.views { return a.views > b.views }
                return a.index < b.index
            }
        return scored.prefix(limit).map(\.result)
    }

    // MARK: Details

    /// Fetches chapters (from the info JSON) and English captions (json3; manual captions
    /// preferred, auto-captions otherwise) for one video into a temp directory, parses and
    /// compresses them, and cleans up. A video with no captions yields an empty transcript,
    /// not an error.
    static func details(for result: VideoResult, helper: URL) async throws -> VideoCandidate {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory
            .appendingPathComponent("Spotter-video-\(UUID().uuidString)", isDirectory: true)
        guard let arguments = detailsArguments(id: result.id, directory: directory) else {
            throw VideoError(message: "That doesn't look like a YouTube video Spotter can open.")
        }
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw VideoError(message: "Spotter couldn't make a temporary folder to read the video's captions.")
        }
        defer { try? fm.removeItem(at: directory) }

        let output = try await VideoHelper.run(helper, arguments, timeout: detailsTimeout)
        let hasInfo = fm.fileExists(atPath: directory.appendingPathComponent("\(result.id).info.json").path)
        let hasCaptions = !captionFileOrder(names: (try? fm.contentsOfDirectory(atPath: directory.path)) ?? [],
                                            id: result.id, manualLanguages: []).isEmpty
        if output.status != 0, !hasInfo, !hasCaptions {
            throw describe(stderr: output.stderr, status: output.status)
        }
        return loadCandidate(for: result, from: directory)
    }

    /// Pure: the helper arguments for one video's chapters and captions, or nil for an
    /// id that is not a valid YouTube id. Nothing is downloaded except the two small files.
    static func detailsArguments(id: String, directory: URL) -> [String]? {
        guard isValidID(id) else { return nil }
        return [
            "--ignore-config", "--no-warnings",
            "--no-playlist", "--skip-download", "--ignore-no-formats-error",
            // A caption that fails to download (HTTP 429) must not cost us the chapters.
            "--ignore-errors",
            "--write-subs", "--write-auto-subs",
            "--sub-langs", "en.*",
            "--sub-format", "json3",
            "--extractor-args", "youtube:skip=translated_subs",
            "--write-info-json",
            "--socket-timeout", "15",
            "-P", directory.path,
            "-o", "%(id)s.%(ext)s",
            "--", "https://www.youtube.com/watch?v=\(id)",
        ]
    }

    /// Reads whatever the helper wrote for this video in `directory` ("<id>.info.json" and
    /// "<id>.<lang>.json3") and builds the candidate. Missing files simply mean no
    /// chapters or no transcript.
    static func loadCandidate(for result: VideoResult, from directory: URL) -> VideoCandidate {
        guard isValidID(result.id) else {
            return VideoCandidate(result: result, chapters: [], transcript: "")
        }
        let fm = FileManager.default
        let info = (try? Data(contentsOf: directory.appendingPathComponent("\(result.id).info.json"))) ?? Data()
        let chapters = parseChapters(infoJSON: info)
        let names = (try? fm.contentsOfDirectory(atPath: directory.path)) ?? []
        var transcript = ""
        for name in captionFileOrder(names: names, id: result.id, manualLanguages: manualCaptionLanguages(infoJSON: info)) {
            guard let data = try? Data(contentsOf: directory.appendingPathComponent(name)) else { continue }
            transcript = compress(parseJSON3(data), bucket: transcriptBucket, limit: transcriptLimit)
            if !transcript.isEmpty { break }
        }
        return VideoCandidate(result: result, chapters: chapters, transcript: transcript)
    }

    /// Pure: the English caption files for `id` among `names`, best first: captions a
    /// person wrote (languages listed under "subtitles" in the info JSON), then the
    /// original-language auto-captions ("en-orig"), then plain "en", then other English.
    static func captionFileOrder(names: [String], id: String, manualLanguages: Set<String>) -> [String] {
        let prefix = id + "."
        let suffix = ".json3"
        var ranked: [(rank: Int, language: String, name: String)] = []
        for name in names where name.hasPrefix(prefix) && name.hasSuffix(suffix)
            && name.count > prefix.count + suffix.count {
            let language = String(name.dropFirst(prefix.count).dropLast(suffix.count))
            let lower = language.lowercased()
            guard lower == "en" || lower.hasPrefix("en-") || lower.hasPrefix("en_") else { continue }
            let rank: Int
            if manualLanguages.contains(language) {
                rank = lower == "en" ? 0 : 1
            } else if lower == "en-orig" {
                rank = 2
            } else if lower == "en" {
                rank = 3
            } else {
                rank = 4
            }
            ranked.append((rank, language, name))
        }
        return ranked
            .sorted { $0.rank != $1.rank ? $0.rank < $1.rank : $0.language < $1.language }
            .map(\.name)
    }

    /// Pure: the languages that have captions written by a person ("subtitles" in the info JSON).
    static func manualCaptionLanguages(infoJSON data: Data) -> Set<String> {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let subtitles = root["subtitles"] as? [String: Any] else { return [] }
        return Set(subtitles.keys.filter { $0 != "live_chat" })
    }

    // MARK: Captions and chapters

    /// Pure: parses YouTube's json3 captions (events[].tStartMs, segs[].utf8). Events
    /// without segs (window setup) and events whose text is only whitespace or newlines
    /// (the auto-caption "append" events) are skipped. Malformed input gives no lines.
    static func parseJSON3(_ data: Data) -> [CaptionLine] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let events = root["events"] as? [Any] else { return [] }
        var lines: [CaptionLine] = []
        for case let event as [String: Any] in events {
            guard let segments = event["segs"] as? [Any] else { continue }
            var text = ""
            for case let segment as [String: Any] in segments {
                if let piece = segment["utf8"] as? String { text += piece }
            }
            let flat = collapseWhitespace(text)
            guard !flat.isEmpty, let start = number(event["tStartMs"]) else { continue }
            lines.append(CaptionLine(seconds: max(0, start / 1000), text: flat))
        }
        return lines
    }

    /// Pure: chapters from an info JSON ("chapters": [{"start_time": 0.0, "title": "..."}]).
    static func parseChapters(infoJSON data: Data) -> [VideoChapter] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let chapters = root["chapters"] as? [Any] else { return [] }
        var list: [VideoChapter] = []
        for case let chapter as [String: Any] in chapters {
            let title = tidied(chapter["title"] as? String ?? "", limit: 200)
            guard !title.isEmpty, let start = integer(chapter["start_time"]) else { continue }
            list.append(VideoChapter(start: max(0, start), title: title))
        }
        return list.enumerated()
            .sorted { $0.element.start != $1.element.start ? $0.element.start < $1.element.start : $0.offset < $1.offset }
            .map(\.element)
    }

    /// Pure: merges caption lines into buckets of about `bucket` seconds, one output line
    /// each as "m:ss text" ("h:mm:ss" past an hour) stamped with the time of the bucket's
    /// first caption. Collapses whitespace, drops bracketed sound tags like [Music], and
    /// removes the immediate repeats auto-captions produce. Stops at `limit` characters,
    /// ending on a whole line.
    static func compress(_ lines: [CaptionLine], bucket: Int, limit: Int) -> String {
        guard limit > 0 else { return "" }
        let size = max(1, bucket)

        let ordered = lines.enumerated()
            .filter { $0.element.seconds.isFinite }
            .sorted { $0.element.seconds != $1.element.seconds ? $0.element.seconds < $1.element.seconds : $0.offset < $1.offset }
            .map(\.element)

        var buckets: [(index: Int, start: Int, words: [String])] = []
        var previous = ""
        for line in ordered {
            let text = collapseWhitespace(strippingSoundTags(line.text))
            guard !text.isEmpty else { continue }
            let key = text.lowercased()
            if key == previous { continue }   // the same caption shown twice in a row
            previous = key
            let second = Int(min(max(0, line.seconds), 1_000_000))
            let index = second / size
            if buckets.last?.index != index { buckets.append((index, second, [])) }
            for word in text.split(separator: " ") {
                appendDroppingRepeat(String(word), to: &buckets[buckets.count - 1].words)
            }
        }

        var output = ""
        var used = 0
        for item in buckets where !item.words.isEmpty {
            let line = timestamp(item.start) + " " + item.words.joined(separator: " ")
            let cost = line.count + (output.isEmpty ? 0 : 1)
            if used + cost > limit { break }
            if !output.isEmpty { output += "\n" }
            output += line
            used += cost
        }
        return output
    }

    /// Appends a word, then removes it again together with the words before it if the
    /// tail has just become the same phrase (2 to 12 words) said twice in a row.
    private static func appendDroppingRepeat(_ word: String, to words: inout [String]) {
        words.append(word)
        let count = words.count
        guard count >= 4 else { return }
        for length in 2...min(12, count / 2) {
            var same = true
            for offset in 0..<length where
                words[count - 1 - offset].caseInsensitiveCompare(words[count - 1 - offset - length]) != .orderedSame {
                same = false
                break
            }
            if same {
                words.removeLast(length)
                return
            }
        }
    }

    /// Removes sound tags such as [Music], [Applause] and the censor mark [ __ ]. A
    /// bracket that follows a letter, digit, bracket or parenthesis is left alone, so
    /// spoken code like "items[index]" survives.
    private static func strippingSoundTags(_ text: String) -> String {
        guard text.contains("[") else { return text }
        return text.replacingOccurrences(
            of: #"(?<![\w\]\)])\[(?:\s*_+\s*|[A-Za-z][A-Za-z ]{1,30})\]"#,
            with: " ",
            options: .regularExpression)
    }

    // MARK: Prompt

    /// Pure: the text block given to the AI model: for each candidate a header with id,
    /// title, channel and length, its chapters as "m:ss # Title" lines, then its
    /// transcript (or "(no transcript available)").
    static func promptBlock(_ candidates: [VideoCandidate]) -> String {
        var blocks: [String] = []
        for (index, candidate) in candidates.enumerated() {
            let video = candidate.result
            var lines = [
                "=== VIDEO \(index + 1) ===",
                "id: \(video.id)",
                "title: \(tidied(video.title, limit: 300))",
                "channel: \(video.channel.isEmpty ? "(unknown)" : tidied(video.channel, limit: 120))",
                "length: \(video.duration > 0 ? timestamp(video.duration) : "(unknown)")",
            ]
            if let views = video.views { lines.append("views: \(views)") }
            if !candidate.chapters.isEmpty {
                lines.append("chapters:")
                for chapter in candidate.chapters {
                    lines.append("\(timestamp(chapter.start)) # \(tidied(chapter.title, limit: 200))")
                }
            }
            lines.append("transcript:")
            lines.append(candidate.transcript.isEmpty ? "(no transcript available)" : candidate.transcript)
            blocks.append(lines.joined(separator: "\n"))
        }
        return blocks.joined(separator: "\n\n")
    }

    // MARK: URLs and embedding

    /// Pure: true for a syntactically valid 11-character YouTube video id.
    static func isValidID(_ id: String) -> Bool {
        let bytes = Array(id.utf8)
        guard bytes.count == 11 else { return false }
        return bytes.allSatisfy { byte in
            (byte >= 0x30 && byte <= 0x39) || (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A)
                || byte == 0x5F || byte == 0x2D
        }
    }

    /// Pure: https://www.youtube.com/watch?v=ID&t=123s  (start clamped to >= 0; no t
    /// parameter when start is 0). The id is percent-encoded by URLComponents, so even an
    /// unexpected one cannot change the host or path.
    static func watchURL(id: String, start: Int) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.youtube.com"
        components.path = "/watch"
        var items = [URLQueryItem(name: "v", value: id)]
        if start > 0 { items.append(URLQueryItem(name: "t", value: "\(start)s")) }
        components.queryItems = items
        return components.url ?? URL(string: "https://www.youtube.com/")!
    }

    /// Pure: an HTML page embedding the YouTube IFrame player, for a WKWebView loaded with
    /// `loadHTMLString(_:baseURL:)` and an https base URL that identifies the app (without
    /// that Referer the player shows error 153). Returns nil unless the id is a valid
    /// YouTube id, so nothing untrusted is ever interpolated into the HTML.
    static func embedHTML(id: String, start: Int) -> String? {
        guard isValidID(id) else { return nil }
        let source = "https://www.youtube.com/embed/\(id)?start=\(max(0, start))&autoplay=1&playsinline=1&rel=0"
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>
        html, body { margin: 0; padding: 0; width: 100%; height: 100%; background: #000; overflow: hidden; }
        iframe { position: fixed; top: 0; left: 0; width: 100%; height: 100%; border: 0; }
        </style>
        </head>
        <body>
        <iframe src="\(source)" referrerpolicy="strict-origin-when-cross-origin" allow="autoplay; encrypted-media; picture-in-picture; fullscreen" allowfullscreen></iframe>
        </body>
        </html>
        """
    }

    // MARK: Errors

    /// Pure: turns helper stderr into a plain message. Raw helper output is never shown.
    static func describe(stderr: String, status: Int32) -> VideoError {
        let text = stderr.lowercased()
        func has(_ needles: String...) -> Bool { needles.contains { text.contains($0) } }

        if has("sign in to confirm", "not a bot") {
            return VideoError(message: "YouTube is limiting requests from this network right now. Try again later, or from a different network.")
        }
        if has("http error 429", "too many requests", " 429") {
            return VideoError(message: "YouTube says there have been too many requests. Wait a few minutes and try again.")
        }
        if has("getaddrinfo", "nodename nor servname", "name or service not known", "name resolution",
               "network is unreachable", "no route to host", "connection refused", "connection reset",
               "timed out", "timeout", "certificate verify failed", "ssl:", "unable to connect") {
            return VideoError(message: "Spotter couldn't reach YouTube. Check your internet connection and try again.")
        }
        if has("confirm your age", "age-restricted", "members-only", "join this channel", "private video") {
            return VideoError(message: "That video needs a signed-in YouTube account, so Spotter can't read it.")
        }
        if has("video unavailable", "has been removed", "is not available", "account associated with this video has been terminated") {
            return VideoError(message: "That video isn't available any more.")
        }
        if has("bad cpu type", "cannot execute", "permission denied", "killed: 9") {
            return VideoError(message: "The video helper couldn't run on this Mac. Reinstalling it may fix this.")
        }
        return VideoError(message: "The video helper ran into a problem (code \(status)). Updating the helper may fix it.")
    }

    // MARK: Small helpers

    /// "m:ss", or "h:mm:ss" from one hour up.
    static func timestamp(_ seconds: Int) -> String {
        let total = max(0, seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let rest = total % 60
        let padded = rest < 10 ? "0\(rest)" : "\(rest)"
        if hours > 0 {
            return "\(hours):\(minutes < 10 ? "0" : "")\(minutes):\(padded)"
        }
        return "\(minutes):\(padded)"
    }

    /// A JSON number (Int or Double, or a numeric string) as a Double; nil for null or anything else.
    private static func number(_ value: Any?) -> Double? {
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
            let double = number.doubleValue
            return double.isFinite ? double : nil
        }
        if let string = value as? String, let double = Double(string), double.isFinite { return double }
        return nil
    }

    private static func integer(_ value: Any?) -> Int? {
        guard let double = number(value), abs(double) < 9e15 else { return nil }
        return Int(double)
    }

    /// All runs of whitespace and newlines become one space; trimmed.
    private static func collapseWhitespace(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
    }

    /// One line, no control characters, at most `limit` characters.
    private static func tidied(_ text: String, limit: Int) -> String {
        let scalars = text.unicodeScalars.map { scalar -> Character in
            CharacterSet.controlCharacters.contains(scalar) || CharacterSet.newlines.contains(scalar) ? " " : Character(scalar)
        }
        return String(collapseWhitespace(String(scalars)).prefix(limit))
    }
}
