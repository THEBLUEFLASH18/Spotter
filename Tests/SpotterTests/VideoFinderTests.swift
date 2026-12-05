import XCTest
@testable import Spotter

/// Everything here is offline: inline fixtures, temp directories, and system tools
/// (/bin/echo, /bin/sleep) standing in for the helper. Nothing needs yt-dlp or the network.
final class VideoFinderTests: XCTestCase {

    private func data(_ text: String) -> Data { Data(text.utf8) }

    private func makeTempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpotterVideoTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    // MARK: Fixtures

    private let searchJSON = """
    {
      "_type": "playlist",
      "id": "javascript set add tutorial",
      "extractor_key": "YoutubeSearch",
      "entries": [
        {"_type": "url", "ie_key": "Youtube", "id": "W6NZfCO5SIk",
         "url": "https://www.youtube.com/watch?v=W6NZfCO5SIk",
         "title": "JavaScript Tutorial for Beginners", "description": null,
         "duration": 2921.0, "channel": "Programming with Mosh", "uploader": "Programming with Mosh",
         "view_count": 123456, "live_status": null, "channel_is_verified": true, "something_new": {"a": [1, 2]}},
        {"_type": "url", "id": "abcdefghijk", "url": "https://www.youtube.com/shorts/abcdefghijk",
         "title": "Sets in 30 seconds", "duration": 45, "channel": "Shorty", "view_count": 999},
        {"_type": "url", "id": "liveAAAAAAA", "url": "https://www.youtube.com/watch?v=liveAAAAAAA",
         "title": "Coding live now", "duration": null, "channel": "Streamer",
         "concurrent_view_count": 300, "live_status": "is_live"},
        {"_type": "url", "id": "notitle0000", "url": "https://www.youtube.com/watch?v=notitle0000",
         "title": null, "duration": 300},
        {"_type": "url", "url": "https://www.youtube.com/watch?v=missing", "title": "No id at all", "duration": 300},
        {"_type": "url", "id": "num_-567890", "url": "https://www.youtube.com/watch?v=num_-567890",
         "title": "  Set.add()\\n explained  ", "duration": 754, "uploader": "Up Loader", "view_count": null},
        {"_type": "url", "id": "nullDur0001", "url": "https://www.youtube.com/watch?v=nullDur0001",
         "title": "Unknown length", "duration": null, "channel": "Someone", "view_count": 9.0},
        "not an object"
      ]
    }
    """

    /// Auto-captions: a window-setup event, word-offset segs, and newline-only append events.
    private let autoJSON3 = """
    {"wireMagic":"pb3","pens":[{}],"wsWinStyles":[{}],"wpWinPositions":[{}],"events":[
     {"tStartMs":0,"dDurationMs":2560,"id":1,"wpWinPosId":1,"wsWinStyleId":1},
     {"tStartMs":80,"dDurationMs":4240,"wWinId":1,"segs":[
       {"utf8":"a","acAsrConf":0},{"utf8":" set","tOffsetMs":320},{"utf8":" stores","tOffsetMs":640}]},
     {"tStartMs":2150,"dDurationMs":2170,"wWinId":1,"aAppend":1,"segs":[{"utf8":"\\n"}]},
     {"tStartMs":2160,"dDurationMs":4000,"wWinId":1,"segs":[
       {"utf8":"unique","acAsrConf":0},{"utf8":" values","tOffsetMs":400}]},
     {"tStartMs":4310,"dDurationMs":1850,"wWinId":1,"aAppend":1,"segs":[{"utf8":"\\n"}]},
     {"tStartMs":4320,"wWinId":1,"segs":[{"utf8":"[Music]"}]}
    ]}
    """

    /// Manual captions: one seg per event, line breaks inside the text.
    private let manualJSON3 = """
    {"wireMagic":"pb3","events":[
     {"tStartMs":1200.0,"dDurationMs":3000,"segs":[{"utf8":"First we create\\na new Set."}]},
     {"tStartMs":4500,"dDurationMs":2500,"segs":[{"utf8":"Then we call add()."}]},
     {"tStartMs":7000,"dDurationMs":500,"segs":[{"utf8":"   "}]},
     {"dDurationMs":500,"segs":[{"utf8":"no start time"}]},
     {"tStartMs":9000,"dDurationMs":500,"segs":[]}
    ]}
    """

    private let infoJSON = """
    {"id": "W6NZfCO5SIk", "title": "JavaScript Sets", "duration": 754,
     "chapters": [
       {"start_time": 95.5, "end_time": 300.0, "title": "Adding values"},
       {"start_time": 0.0, "end_time": 95.5, "title": "Intro"},
       {"start_time": 400, "end_time": 500},
       {"start_time": null, "title": "No start"},
       {"start_time": 600, "end_time": 754, "title": "Wrap up"}
     ],
     "subtitles": {"en-GB": [{"ext": "json3", "url": "https://example.invalid/x"}], "live_chat": []},
     "automatic_captions": {"en": [], "en-orig": []}}
    """

    // MARK: parseSearch

    func testParseSearchKeepsOnlyUsableVideos() throws {
        let results = try VideoFinder.parseSearch(data(searchJSON))
        XCTAssertEqual(results, [
            VideoResult(id: "W6NZfCO5SIk", title: "JavaScript Tutorial for Beginners",
                        channel: "Programming with Mosh", duration: 2921, views: 123456),
            VideoResult(id: "num_-567890", title: "Set.add() explained", channel: "Up Loader", duration: 754, views: nil),
            VideoResult(id: "nullDur0001", title: "Unknown length", channel: "Someone", duration: 0, views: 9),
        ])
    }

    func testParseSearchSkipsShortsLiveAndIncompleteEntries() throws {
        let ids = try VideoFinder.parseSearch(data(searchJSON)).map(\.id)
        XCTAssertFalse(ids.contains("abcdefghijk"), "a /shorts/ link")
        XCTAssertFalse(ids.contains("liveAAAAAAA"), "a live stream")
        XCTAssertFalse(ids.contains("notitle0000"), "no title")
        XCTAssertEqual(ids.count, 3)
    }

    func testParseSearchAcceptsEmptyResultsAndDropsDuplicates() throws {
        XCTAssertEqual(try VideoFinder.parseSearch(data(#"{"entries": []}"#)), [])
        let twice = #"{"entries":[{"id":"W6NZfCO5SIk","title":"A","duration":"300"},{"id":"W6NZfCO5SIk","title":"B"}]}"#
        XCTAssertEqual(try VideoFinder.parseSearch(data(twice)),
                       [VideoResult(id: "W6NZfCO5SIk", title: "A", channel: "", duration: 300, views: nil)])
    }

    func testParseSearchThrowsOnMalformedJSON() {
        for bad in ["", "not json", "[1,2,3]", #"{"entries": "nope"}"#, #"{"title": "no entries"}"#] {
            XCTAssertThrowsError(try VideoFinder.parseSearch(data(bad)), bad) { error in
                XCTAssertTrue(error is VideoError)
                XCTAssertFalse(error.localizedDescription.isEmpty)
            }
        }
    }

    // MARK: shortlist

    private func video(_ id: String, _ title: String, _ duration: Int, _ views: Int?) -> VideoResult {
        VideoResult(id: id, title: title, channel: "c", duration: duration, views: views)
    }

    func testShortlistRanksByTitleWordsThenViews() {
        let results = [
            video("C", "Cooking pasta at home", 600, 9_999_999),
            video("B", "JavaScript Set explained", 600, 1_000_000),
            video("F", "JAVASCRIPT SET ADD TUTORIAL", 300, nil),
            video("A", "JavaScript Set add tutorial", 600, 100),
        ]
        let picked = VideoFinder.shortlist(results, query: "JavaScript Set add tutorial in JS", limit: 10)
        XCTAssertEqual(picked.map(\.id), ["A", "F", "B", "C"])
        XCTAssertEqual(VideoFinder.shortlist(results, query: "JavaScript Set add tutorial in JS", limit: 2).map(\.id), ["A", "F"])
        XCTAssertEqual(VideoFinder.shortlist(results, query: "javascript", limit: 0), [])
    }

    func testShortlistIgnoresShortQueryWords() {
        // "in" and "JS" are under three letters, so they must not count as matches.
        let results = [
            video("X", "JS in action", 600, 10),
            video("Y", "Plain title", 600, 20),
        ]
        XCTAssertEqual(VideoFinder.shortlist(results, query: "in JS", limit: 5).map(\.id), ["Y", "X"])
    }

    func testShortlistKeepsTwoToFortyMinutes() {
        let results = [
            video("tooShort", "Set tutorial", 119, 5),
            video("min", "Set tutorial", 120, 4),
            video("max", "Set tutorial", 2400, 3),
            video("tooLong", "Set tutorial", 2401, 2),
            video("unknown", "Set tutorial", 0, 1),
        ]
        XCTAssertEqual(VideoFinder.shortlist(results, query: "set tutorial", limit: 10).map(\.id), ["min", "max"])
    }

    // MARK: parseJSON3

    func testParseJSON3AutoCaptions() {
        let lines = VideoFinder.parseJSON3(data(autoJSON3))
        XCTAssertEqual(lines.map(\.text), ["a set stores", "unique values", "[Music]"])
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines[0].seconds, 0.08, accuracy: 0.0001)
        XCTAssertEqual(lines[1].seconds, 2.16, accuracy: 0.0001)
        XCTAssertEqual(lines[2].seconds, 4.32, accuracy: 0.0001)
    }

    func testParseJSON3ManualCaptions() {
        let lines = VideoFinder.parseJSON3(data(manualJSON3))
        XCTAssertEqual(lines.map(\.text), ["First we create a new Set.", "Then we call add()."])
        XCTAssertEqual(lines.first?.seconds ?? -1, 1.2, accuracy: 0.0001)
        XCTAssertEqual(lines.last?.seconds ?? -1, 4.5, accuracy: 0.0001)
    }

    func testParseJSON3MalformedGivesNothing() {
        XCTAssertEqual(VideoFinder.parseJSON3(Data()), [])
        XCTAssertEqual(VideoFinder.parseJSON3(data("<html>429</html>")), [])
        XCTAssertEqual(VideoFinder.parseJSON3(data(#"{"events": 5}"#)), [])
        XCTAssertEqual(VideoFinder.parseJSON3(data(#"{"events": [1, "x", {"segs": "no"}]}"#)), [])
    }

    // MARK: compress

    func testCompressBucketsLines() {
        let lines = [
            CaptionLine(seconds: 0.08, text: "a set stores"),
            CaptionLine(seconds: 4.2, text: "unique   values"),
            CaptionLine(seconds: 16.9, text: "you add one\nwith add"),
            CaptionLine(seconds: 31.5, text: "done"),
            CaptionLine(seconds: 600, text: "ten minutes in"),
        ]
        XCTAssertEqual(VideoFinder.compress(lines, bucket: 15, limit: 10_000), """
        0:00 a set stores unique values
        0:16 you add one with add
        0:31 done
        10:00 ten minutes in
        """)
    }

    func testCompressSortsByTime() {
        let lines = [CaptionLine(seconds: 40, text: "second"), CaptionLine(seconds: 1, text: "first")]
        XCTAssertEqual(VideoFinder.compress(lines, bucket: 15, limit: 1000), "0:01 first\n0:40 second")
    }

    func testCompressDropsSoundTags() {
        let lines = [
            CaptionLine(seconds: 0, text: "[Music]"),
            CaptionLine(seconds: 2, text: "hello [Applause] world"),
            CaptionLine(seconds: 5, text: "oh [ __ ] items[index] stays"),
            CaptionLine(seconds: 30, text: "[Music]"),
        ]
        XCTAssertEqual(VideoFinder.compress(lines, bucket: 15, limit: 1000), "0:02 hello world oh items[index] stays")
    }

    func testCompressRemovesImmediateRepeats() {
        let lines = [
            CaptionLine(seconds: 0, text: "we call the add method"),
            CaptionLine(seconds: 3, text: "we call the add method on the set"),
            CaptionLine(seconds: 20, text: "okay"),
            CaptionLine(seconds: 21, text: "Okay"),
            CaptionLine(seconds: 31, text: "so that works"),
            CaptionLine(seconds: 33, text: "so that works"),
        ]
        XCTAssertEqual(VideoFinder.compress(lines, bucket: 15, limit: 1000), """
        0:00 we call the add method on the set
        0:20 okay
        0:31 so that works
        """)
    }

    func testCompressFormatsHours() {
        let lines = [
            CaptionLine(seconds: 3599, text: "almost"),
            CaptionLine(seconds: 3725.4, text: "late"),
            CaptionLine(seconds: 36_000, text: "very late"),
        ]
        XCTAssertEqual(VideoFinder.compress(lines, bucket: 15, limit: 1000), "59:59 almost\n1:02:05 late\n10:00:00 very late")
        XCTAssertEqual(VideoFinder.timestamp(0), "0:00")
        XCTAssertEqual(VideoFinder.timestamp(65), "1:05")
        XCTAssertEqual(VideoFinder.timestamp(3600), "1:00:00")
        XCTAssertEqual(VideoFinder.timestamp(-5), "0:00")
    }

    func testCompressLimitEndsOnAWholeLine() {
        let lines = (0..<40).map { CaptionLine(seconds: Double($0 * 15), text: "line number \($0) is here") }
        let full = VideoFinder.compress(lines, bucket: 15, limit: 100_000)
        XCTAssertEqual(full.split(separator: "\n").count, 40)

        let limited = VideoFinder.compress(lines, bucket: 15, limit: 100)
        XCTAssertFalse(limited.isEmpty)
        XCTAssertLessThanOrEqual(limited.count, 100)
        XCTAssertTrue(full.hasPrefix(limited + "\n"), "must stop at a line boundary")
        XCTAssertFalse(limited.hasSuffix("\n"))

        // Exactly enough room for the first two lines, and one character too few.
        let two = full.split(separator: "\n").prefix(2).joined(separator: "\n")
        XCTAssertEqual(VideoFinder.compress(lines, bucket: 15, limit: two.count), two)
        XCTAssertEqual(VideoFinder.compress(lines, bucket: 15, limit: two.count - 1),
                       String(full.split(separator: "\n")[0]))
        XCTAssertEqual(VideoFinder.compress(lines, bucket: 15, limit: 3), "")
        XCTAssertEqual(VideoFinder.compress(lines, bucket: 15, limit: 0), "")
        XCTAssertEqual(VideoFinder.compress([], bucket: 15, limit: 100), "")
    }

    func testCompressOfParsedAutoCaptions() {
        let text = VideoFinder.compress(VideoFinder.parseJSON3(data(autoJSON3)), bucket: 15, limit: 1000)
        XCTAssertEqual(text, "0:00 a set stores unique values")
    }

    // MARK: parseChapters

    func testParseChapters() {
        XCTAssertEqual(VideoFinder.parseChapters(infoJSON: data(infoJSON)), [
            VideoChapter(start: 0, title: "Intro"),
            VideoChapter(start: 95, title: "Adding values"),
            VideoChapter(start: 600, title: "Wrap up"),
        ])
    }

    func testParseChaptersToleratesMissingOrBrokenInput() {
        XCTAssertEqual(VideoFinder.parseChapters(infoJSON: data(#"{"id": "x", "chapters": null}"#)), [])
        XCTAssertEqual(VideoFinder.parseChapters(infoJSON: data(#"{"id": "x"}"#)), [])
        XCTAssertEqual(VideoFinder.parseChapters(infoJSON: data("oops")), [])
        XCTAssertEqual(VideoFinder.parseChapters(infoJSON: Data()), [])
    }

    // MARK: promptBlock

    func testPromptBlockWithAndWithoutTranscript() {
        let first = VideoCandidate(
            result: VideoResult(id: "W6NZfCO5SIk", title: "JavaScript Sets", channel: "Code Channel", duration: 754, views: 1000),
            chapters: [VideoChapter(start: 0, title: "Intro"), VideoChapter(start: 95, title: "Adding values")],
            transcript: "0:00 a set stores unique values\n0:16 you add one with add")
        let second = VideoCandidate(
            result: VideoResult(id: "num_-567890", title: "No captions\nhere", channel: "", duration: 300, views: nil),
            chapters: [],
            transcript: "")
        XCTAssertEqual(VideoFinder.promptBlock([first, second]), """
        === VIDEO 1 ===
        id: W6NZfCO5SIk
        title: JavaScript Sets
        channel: Code Channel
        length: 12:34
        views: 1000
        chapters:
        0:00 # Intro
        1:35 # Adding values
        transcript:
        0:00 a set stores unique values
        0:16 you add one with add

        === VIDEO 2 ===
        id: num_-567890
        title: No captions here
        channel: (unknown)
        length: 5:00
        transcript:
        (no transcript available)
        """)
        XCTAssertEqual(VideoFinder.promptBlock([]), "")
    }

    // MARK: URLs and HTML

    func testWatchURL() {
        XCTAssertEqual(VideoFinder.watchURL(id: "W6NZfCO5SIk", start: 0).absoluteString,
                       "https://www.youtube.com/watch?v=W6NZfCO5SIk")
        XCTAssertEqual(VideoFinder.watchURL(id: "W6NZfCO5SIk", start: 123).absoluteString,
                       "https://www.youtube.com/watch?v=W6NZfCO5SIk&t=123s")
        XCTAssertEqual(VideoFinder.watchURL(id: "W6NZfCO5SIk", start: -40).absoluteString,
                       "https://www.youtube.com/watch?v=W6NZfCO5SIk")
        XCTAssertEqual(VideoFinder.watchURL(id: "num_-567890", start: 5).absoluteString,
                       "https://www.youtube.com/watch?v=num_-567890&t=5s")
    }

    func testWatchURLCannotBeSteeredByAStrangeID() {
        let url = VideoFinder.watchURL(id: "x&list=PL1#@evil.example/", start: 3)
        XCTAssertEqual(url.host, "www.youtube.com")
        XCTAssertEqual(url.path, "/watch")
        XCTAssertNil(url.fragment)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.map(\.name), ["v", "t"])
        XCTAssertEqual(items.first?.value, "x&list=PL1#@evil.example/")
    }

    func testEmbedHTMLForAValidID() throws {
        let html = try XCTUnwrap(VideoFinder.embedHTML(id: "W6NZfCO5SIk", start: 90))
        XCTAssertTrue(html.contains(#"src="https://www.youtube.com/embed/W6NZfCO5SIk?start=90&autoplay=1&playsinline=1&rel=0""#))
        XCTAssertTrue(html.contains(#"referrerpolicy="strict-origin-when-cross-origin""#))
        XCTAssertTrue(html.contains(#"allow="autoplay; encrypted-media; picture-in-picture; fullscreen""#))
        XCTAssertTrue(html.contains("background: #000"))
        XCTAssertFalse(html.contains("youtube-nocookie"))

        let clamped = try XCTUnwrap(VideoFinder.embedHTML(id: "num_-567890", start: -7))
        XCTAssertTrue(clamped.contains("/embed/num_-567890?start=0&"))
    }

    func testEmbedHTMLRejectsUnsafeIDs() {
        XCTAssertNil(VideoFinder.embedHTML(id: #"abc"onload="x"#, start: 0))
        XCTAssertNil(VideoFinder.embedHTML(id: "abc\"defghij", start: 0))
        XCTAssertNil(VideoFinder.embedHTML(id: "<script>abc", start: 0))
        XCTAssertNil(VideoFinder.embedHTML(id: "abc>defghij", start: 0))
        XCTAssertNil(VideoFinder.embedHTML(id: "short", start: 0))
        XCTAssertNil(VideoFinder.embedHTML(id: "W6NZfCO5SIkW6NZfCO5SIk", start: 0))
        XCTAssertNil(VideoFinder.embedHTML(id: "", start: 0))
    }

    func testIsValidID() {
        XCTAssertTrue(VideoFinder.isValidID("W6NZfCO5SIk"))
        XCTAssertTrue(VideoFinder.isValidID("-_-_-_-_-_-"))
        XCTAssertTrue(VideoFinder.isValidID("00000000000"))
        XCTAssertFalse(VideoFinder.isValidID(""))
        XCTAssertFalse(VideoFinder.isValidID("W6NZfCO5SI"))
        XCTAssertFalse(VideoFinder.isValidID("W6NZfCO5SIkk"))
        XCTAssertFalse(VideoFinder.isValidID("W6NZfCO5 Ik"))
        XCTAssertFalse(VideoFinder.isValidID("W6NZfCO5/Ik"))
        XCTAssertFalse(VideoFinder.isValidID("W6NZfCO5.Ik"))
        XCTAssertFalse(VideoFinder.isValidID("W6NZfCO5SI\n"))
        XCTAssertFalse(VideoFinder.isValidID("W6NZfCO5SIé"))
        XCTAssertFalse(VideoFinder.isValidID("ＷＷＷＷＷＷＷＷＷＷＷ"), "full-width letters are not ASCII")
    }

    // MARK: Helper arguments

    func testSearchArgumentsKeepTheQueryInOneSafeArgument() throws {
        let arguments = try XCTUnwrap(VideoFinder.searchArguments(query: "  --exec rm\n-rf \u{0}x ", count: 5))
        XCTAssertEqual(arguments.last, "ytsearch5:--exec rm -rf x")
        XCTAssertEqual(arguments[arguments.count - 2], "--")
        XCTAssertTrue(arguments.contains("--ignore-config"))
        XCTAssertTrue(arguments.contains("--no-warnings"))
        XCTAssertTrue(arguments.contains("--flat-playlist"))
        XCTAssertTrue(arguments.contains("--dump-single-json"))
        XCTAssertFalse(arguments.contains { $0.contains("cookies") })

        XCTAssertEqual(VideoFinder.searchArguments(query: "sets", count: 0)?.last, "ytsearch1:sets")
        XCTAssertEqual(VideoFinder.searchArguments(query: "sets", count: 500)?.last, "ytsearch25:sets")
        XCTAssertNil(VideoFinder.searchArguments(query: " \n\t ", count: 5))
        let long = try XCTUnwrap(VideoFinder.searchArguments(query: String(repeating: "a", count: 5000), count: 5))
        XCTAssertEqual(long.last?.count, "ytsearch5:".count + 200)
    }

    func testDetailsArguments() throws {
        let directory = URL(fileURLWithPath: "/tmp/spotter-test-dir")
        let arguments = try XCTUnwrap(VideoFinder.detailsArguments(id: "-6NZfCO5SIk", directory: directory))
        XCTAssertEqual(arguments.last, "https://www.youtube.com/watch?v=-6NZfCO5SIk")
        XCTAssertEqual(arguments[arguments.count - 2], "--")
        for flag in ["--ignore-config", "--no-warnings", "--skip-download", "--no-playlist",
                     "--write-subs", "--write-auto-subs", "--write-info-json"] {
            XCTAssertTrue(arguments.contains(flag), flag)
        }
        let pathIndex = try XCTUnwrap(arguments.firstIndex(of: "-P"))
        XCTAssertEqual(arguments[pathIndex + 1], directory.path)
        let formatIndex = try XCTUnwrap(arguments.firstIndex(of: "--sub-format"))
        XCTAssertEqual(arguments[formatIndex + 1], "json3")
        XCTAssertFalse(arguments.contains { $0.contains("cookies") || $0.contains("netrc") || $0.contains("password") })

        XCTAssertNil(VideoFinder.detailsArguments(id: "../../etc/pw", directory: directory))
        XCTAssertNil(VideoFinder.detailsArguments(id: "--exec=x;yz", directory: directory))
    }

    // MARK: Caption files

    func testCaptionFileOrderPrefersManualThenOriginalAuto() {
        let names = ["W6NZfCO5SIk.info.json", "W6NZfCO5SIk.en.json3", "W6NZfCO5SIk.en-orig.json3",
                     "W6NZfCO5SIk.en-GB.json3", "W6NZfCO5SIk.fr.json3", "W6NZfCO5SIk.end.json3",
                     "otherVideo1.en.json3", "W6NZfCO5SIk.en.vtt", "W6NZfCO5SIk..json3"]
        XCTAssertEqual(VideoFinder.captionFileOrder(names: names, id: "W6NZfCO5SIk", manualLanguages: ["en-GB"]),
                       ["W6NZfCO5SIk.en-GB.json3", "W6NZfCO5SIk.en-orig.json3", "W6NZfCO5SIk.en.json3"])
        XCTAssertEqual(VideoFinder.captionFileOrder(names: names, id: "W6NZfCO5SIk", manualLanguages: ["en", "en-GB"]),
                       ["W6NZfCO5SIk.en.json3", "W6NZfCO5SIk.en-GB.json3", "W6NZfCO5SIk.en-orig.json3"])
        XCTAssertEqual(VideoFinder.captionFileOrder(names: names, id: "W6NZfCO5SIk", manualLanguages: []),
                       ["W6NZfCO5SIk.en-orig.json3", "W6NZfCO5SIk.en.json3", "W6NZfCO5SIk.en-GB.json3"])
        XCTAssertEqual(VideoFinder.captionFileOrder(names: [], id: "W6NZfCO5SIk", manualLanguages: []), [])
        XCTAssertEqual(VideoFinder.manualCaptionLanguages(infoJSON: data(infoJSON)), ["en-GB"])
        XCTAssertEqual(VideoFinder.manualCaptionLanguages(infoJSON: data("nope")), [])
    }

    func testLoadCandidateReadsTheHelperOutput() throws {
        let directory = try makeTempDirectory()
        let result = VideoResult(id: "W6NZfCO5SIk", title: "JavaScript Sets", channel: "Code", duration: 754, views: 10)
        try data(infoJSON).write(to: directory.appendingPathComponent("W6NZfCO5SIk.info.json"))
        try data(autoJSON3).write(to: directory.appendingPathComponent("W6NZfCO5SIk.en.json3"))
        try data(manualJSON3).write(to: directory.appendingPathComponent("W6NZfCO5SIk.en-GB.json3"))

        let candidate = VideoFinder.loadCandidate(for: result, from: directory)
        XCTAssertEqual(candidate.result, result)
        XCTAssertEqual(candidate.chapters.map(\.title), ["Intro", "Adding values", "Wrap up"])
        XCTAssertEqual(candidate.transcript, "0:01 First we create a new Set. Then we call add().",
                       "the captions a person wrote win over auto-captions")
    }

    func testLoadCandidateFallsBackWhenTheBestFileIsUnreadable() throws {
        let directory = try makeTempDirectory()
        let result = VideoResult(id: "W6NZfCO5SIk", title: "t", channel: "c", duration: 300, views: nil)
        try data("<html>Too Many Requests</html>").write(to: directory.appendingPathComponent("W6NZfCO5SIk.en-orig.json3"))
        try data(autoJSON3).write(to: directory.appendingPathComponent("W6NZfCO5SIk.en.json3"))
        let candidate = VideoFinder.loadCandidate(for: result, from: directory)
        XCTAssertEqual(candidate.chapters, [])
        XCTAssertEqual(candidate.transcript, "0:00 a set stores unique values")
    }

    func testLoadCandidateWithoutCaptionsIsEmptyNotAnError() throws {
        let directory = try makeTempDirectory()
        let result = VideoResult(id: "W6NZfCO5SIk", title: "t", channel: "c", duration: 300, views: nil)
        XCTAssertEqual(VideoFinder.loadCandidate(for: result, from: directory),
                       VideoCandidate(result: result, chapters: [], transcript: ""))
        let odd = VideoResult(id: "../escape", title: "t", channel: "c", duration: 300, views: nil)
        XCTAssertEqual(VideoFinder.loadCandidate(for: odd, from: directory).transcript, "")
    }

    // MARK: Checksums

    func testExpectedDigest() {
        let a = "57654854886d0398a798895aadf5173e2749fbb5e249b9f3728022ab376e11fb"
        let b = "BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD"
        let c = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        let sums = """
        \(c)  yt-dlp
        \(c)  yt-dlp_macos.zip
        \(a)  yt-dlp_macos
        \(b) *yt-dlp.exe
        tooshort  yt-dlp_linux
        \(c)  yt-dlp_macos_legacy\r

        """
        XCTAssertEqual(VideoHelper.expectedDigest(for: "yt-dlp_macos", inSums: sums), a)
        XCTAssertEqual(VideoHelper.expectedDigest(for: "yt-dlp.exe", inSums: sums), b.lowercased())
        XCTAssertEqual(VideoHelper.expectedDigest(for: "yt-dlp", inSums: sums), c)
        XCTAssertEqual(VideoHelper.expectedDigest(for: "yt-dlp_macos_legacy", inSums: sums), c)
        XCTAssertNil(VideoHelper.expectedDigest(for: "yt-dlp_linux", inSums: sums), "not a SHA-256 digest")
        XCTAssertNil(VideoHelper.expectedDigest(for: "yt-dlp_macos_arm", inSums: sums))
        XCTAssertNil(VideoHelper.expectedDigest(for: "yt-dlp_macos", inSums: ""))
        XCTAssertNil(VideoHelper.expectedDigest(for: "yt-dlp_macos", inSums: "<html>Not Found</html>"))
    }

    func testSHA256HexKnownVectors() throws {
        XCTAssertEqual(VideoHelper.sha256Hex(Data("abc".utf8)),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(VideoHelper.sha256Hex(Data()),
                       "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")

        let file = try makeTempDirectory().appendingPathComponent("blob")
        let blob = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        try blob.write(to: file)
        XCTAssertEqual(try VideoHelper.sha256Hex(ofFileAt: file), VideoHelper.sha256Hex(blob))
    }

    // MARK: Locating and running

    func testInstalledURLIsInsideApplicationSupport() {
        let path = VideoHelper.installedURL.path
        XCTAssertTrue(path.hasSuffix("/Library/Application Support/Spotter/bin/yt-dlp"), path)
        XCTAssertEqual(VideoHelper.candidateLocations().first, VideoHelper.installedURL)
        XCTAssertTrue(VideoHelper.candidateLocations().map(\.path).contains("/opt/homebrew/bin/yt-dlp"))
    }

    func testFirstExecutableSkipsMissingPlainAndDirectoryEntries() throws {
        let directory = try makeTempDirectory()
        let missing = directory.appendingPathComponent("missing")
        let plain = directory.appendingPathComponent("plain")
        let folder = directory.appendingPathComponent("folder", isDirectory: true)
        let tool = directory.appendingPathComponent("tool")
        try Data("x".utf8).write(to: plain)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: plain.path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)

        XCTAssertEqual(VideoHelper.firstExecutable(in: [missing, plain, folder, tool]), tool)
        XCTAssertNil(VideoHelper.firstExecutable(in: [missing, plain, folder]))
    }

    func testRunCollectsOutputAndStatus() async throws {
        let echoed = try await VideoHelper.run(URL(fileURLWithPath: "/bin/echo"), ["hello", "$HOME; ls"], timeout: 10)
        XCTAssertEqual(echoed.status, 0)
        XCTAssertEqual(String(decoding: echoed.stdout, as: UTF8.self), "hello $HOME; ls\n", "arguments are never shell-expanded")
        XCTAssertEqual(echoed.stderr, "")

        let failed = try await VideoHelper.run(URL(fileURLWithPath: "/bin/ls"), ["/definitely/not/here-\(UUID().uuidString)"], timeout: 10)
        XCTAssertNotEqual(failed.status, 0)
        XCTAssertFalse(failed.stderr.isEmpty)
    }

    func testRunHandlesOutputLargerThanAPipeBuffer() async throws {
        // 600 KB on stdout would deadlock a naive "wait, then read" implementation.
        let big = try await VideoHelper.run(URL(fileURLWithPath: "/usr/bin/head"), ["-c", "600000", "/dev/zero"], timeout: 20)
        XCTAssertEqual(big.status, 0)
        XCTAssertEqual(big.stdout.count, 600_000)
    }

    func testRunTimesOut() async {
        let started = Date()
        do {
            _ = try await VideoHelper.run(URL(fileURLWithPath: "/bin/sleep"), ["30"], timeout: 1)
            XCTFail("expected a timeout")
        } catch {
            XCTAssertTrue(error is VideoError, "\(error)")
        }
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
    }

    func testRunStopsWhenTheTaskIsCancelled() async {
        let started = Date()
        let task = Task { try await VideoHelper.run(URL(fileURLWithPath: "/bin/sleep"), ["30"], timeout: 60) }
        try? await Task.sleep(nanoseconds: 300_000_000)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("expected cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
    }

    func testRunReportsAHelperThatCannotStart() async {
        do {
            _ = try await VideoHelper.run(URL(fileURLWithPath: "/definitely/not/a/helper"), ["--version"], timeout: 5)
            XCTFail("expected a launch failure")
        } catch {
            XCTAssertTrue(error is VideoError, "\(error)")
        }
        let version = await VideoHelper.version(of: URL(fileURLWithPath: "/definitely/not/a/helper"))
        XCTAssertNil(version)
    }

    func testVersionReadsTheFirstLine() async {
        // /bin/echo prints its arguments, so it answers "--version" with "--version".
        let version = await VideoHelper.version(of: URL(fileURLWithPath: "/bin/echo"))
        XCTAssertEqual(version, "--version")
    }

    // MARK: describe

    func testDescribeBotCheck() {
        let stderr = "ERROR: [youtube] W6NZfCO5SIk: Sign in to confirm you’re not a bot. Use --cookies-from-browser or --cookies for the authentication. See https://github.com/yt-dlp/yt-dlp/wiki/FAQ"
        let error = VideoFinder.describe(stderr: stderr, status: 1)
        XCTAssertTrue(error.message.contains("limiting requests from this network"), error.message)
        XCTAssertFalse(error.message.contains("cookies"))
        XCTAssertEqual(error.errorDescription, error.message)
    }

    func testDescribeTooManyRequests() {
        let stderr = "ERROR: Unable to download video subtitles for 'en': HTTP Error 429: Too Many Requests"
        let error = VideoFinder.describe(stderr: stderr, status: 1)
        XCTAssertTrue(error.message.lowercased().contains("too many requests"), error.message)
        XCTAssertTrue(error.message.lowercased().contains("try again"), error.message)
    }

    func testDescribeNetworkAndGenericFailures() {
        let offline = "ERROR: [youtube:search] Unable to download API page: <urlopen error [Errno 8] nodename nor servname provided, or not known>"
        XCTAssertTrue(VideoFinder.describe(stderr: offline, status: 1).message.contains("internet connection"))

        let trace = """
        Traceback (most recent call last):
          File "yt_dlp/YoutubeDL.py", line 1234, in wrapper
        KeyError: 'secretInternalThing'
        """
        let generic = VideoFinder.describe(stderr: trace, status: 2)
        XCTAssertFalse(generic.message.contains("Traceback"))
        XCTAssertFalse(generic.message.contains("secretInternalThing"))
        XCTAssertTrue(generic.message.contains("2"))
        XCTAssertLessThan(generic.message.count, 160)
        XCTAssertEqual(VideoFinder.describe(stderr: "", status: 1), VideoFinder.describe(stderr: "", status: 1))
    }
}
