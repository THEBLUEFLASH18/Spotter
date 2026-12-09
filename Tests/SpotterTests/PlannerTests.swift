import XCTest
@testable import Spotter

final class PlannerTests: XCTestCase {
    func json(_ request: URLRequest) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
    }

    private func data(_ object: Any) -> Data { try! JSONSerialization.data(withJSONObject: object) }

    // MARK: Requests

    func testClaudeRequest() throws {
        let request = try Planner.planRequest(provider: .claude, model: "claude-opus-5-5", key: "test-key", goal: "Learn closures")
        XCTAssertEqual(request.url?.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "test-key")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2026-10-21")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-beta"), "server-side-fallback-2026-07-01")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))

        let body = try json(request)
        XCTAssertEqual(body["model"] as? String, "claude-opus-5-5")
        XCTAssertEqual(body["fallbacks"] as? String, "default")
        XCTAssertNil(body["temperature"])
        XCTAssertNil(body["thinking"])
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages[0]["role"] as? String, "user")
        XCTAssertEqual(messages[0]["content"] as? String, "Learn closures")
        let config = try XCTUnwrap(body["output_config"] as? [String: Any])
        XCTAssertEqual(config["effort"] as? String, "low")
        let format = try XCTUnwrap(config["format"] as? [String: Any])
        XCTAssertEqual(format["type"] as? String, "json_schema")
        let schema = try XCTUnwrap(format["schema"] as? [String: Any])
        XCTAssertEqual(schema["additionalProperties"] as? Bool, false)
        XCTAssertEqual(Set(schema["required"] as? [String] ?? []), ["summary", "starter", "steps"])
    }

    func testClaudeModelWithoutFallbackOmitsIt() throws {
        let request = try Planner.planRequest(provider: .claude, model: "claude-haiku-5-5", key: "k", goal: "g")
        XCTAssertNil(request.value(forHTTPHeaderField: "anthropic-beta"))
        XCTAssertNil(try json(request)["fallbacks"])
    }

    func testOpenAIRequest() throws {
        let request = try Planner.planRequest(provider: .openai, model: "gpt-6.2-astra", key: "test-key", goal: "Learn closures")
        XCTAssertEqual(request.url?.absoluteString, "https://api.openai.com/v1/responses")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")
        XCTAssertNil(request.value(forHTTPHeaderField: "x-api-key"))

        let body = try json(request)
        XCTAssertEqual(body["model"] as? String, "gpt-6.2-astra")
        XCTAssertEqual(body["input"] as? String, "Learn closures")
        XCTAssertEqual(body["store"] as? Bool, false)
        XCTAssertNil(body["temperature"])
        XCTAssertNil(body["response_format"])
        let format = try XCTUnwrap((body["text"] as? [String: Any])?["format"] as? [String: Any])
        XCTAssertEqual(format["type"] as? String, "json_schema")
        XCTAssertEqual(format["strict"] as? Bool, true)
        XCTAssertNotNil(format["name"])
        XCTAssertNotNil(format["schema"])
    }

    func testEveryListedModelBuildsARequest() throws {
        for provider in AIProvider.allCases {
            XCTAssertFalse(provider.models.isEmpty)
            XCTAssertEqual(provider.defaultModel, provider.models[0].id)
            for model in provider.models {
                XCTAssertNoThrow(try Planner.planRequest(provider: provider, model: model.id, key: "k", goal: "g"))
            }
        }
    }

    func testKeyNeverAppearsInTheBodyOrURL() throws {
        for provider in AIProvider.allCases {
            let request = try Planner.planRequest(provider: provider, model: provider.defaultModel, key: "SECRET-KEY-123", goal: "g")
            XCTAssertFalse(String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self).contains("SECRET-KEY-123"))
            XCTAssertFalse(try XCTUnwrap(request.url).absoluteString.contains("SECRET-KEY-123"))
            let verify = Planner.verifyRequest(provider: provider, key: "SECRET-KEY-123")
            XCTAssertFalse(try XCTUnwrap(verify.url).absoluteString.contains("SECRET-KEY-123"))
            XCTAssertEqual(verify.httpMethod, "GET")
        }
    }

    // MARK: Responses

    func testClaudeSuccess() throws {
        let body = data([
            "stop_reason": "end_turn",
            "content": [
                ["type": "thinking", "thinking": ""],
                ["type": "text", "text": planJSON(["  Open the file. ", "", "Call `map`."])],
            ],
        ])
        XCTAssertEqual(try stepTexts(provider: .claude, status: 200, data: body), ["Open the file.", "Call `map`."])
    }

    func testClaudeRefusal() {
        let body = data(["stop_reason": "refusal", "content": []])
        XCTAssertThrowsError(try stepTexts(provider: .claude, status: 200, data: body)) {
            XCTAssertTrue(Planner.describe($0).contains("declined"))
        }
    }

    func testClaudeTruncated() {
        let body = data(["stop_reason": "max_tokens", "content": [["type": "text", "text": #"{"steps": ["Open"#]]])
        XCTAssertThrowsError(try stepTexts(provider: .claude, status: 200, data: body)) {
            XCTAssertTrue(Planner.describe($0).contains("cut off"))
        }
    }

    func testOpenAISuccessSkipsReasoningItems() throws {
        let body = data([
            "status": "completed",
            "output": [
                ["type": "reasoning", "summary": []],
                ["type": "message", "role": "assistant", "content": [
                    ["type": "output_text", "text": planJSON(["One", "Two"])],
                ]],
            ],
        ])
        XCTAssertEqual(try stepTexts(provider: .openai, status: 200, data: body), ["One", "Two"])
    }

    func testOpenAIRefusal() {
        let body = data(["status": "completed", "output": [
            ["type": "message", "content": [["type": "refusal", "refusal": "No."]]],
        ]])
        XCTAssertThrowsError(try stepTexts(provider: .openai, status: 200, data: body)) {
            XCTAssertTrue(Planner.describe($0).contains("declined"))
        }
    }

    func testOpenAIIncompleteWithNoText() {
        let body = data(["status": "incomplete", "incomplete_details": ["reason": "max_output_tokens"], "output": []])
        XCTAssertThrowsError(try stepTexts(provider: .openai, status: 200, data: body)) {
            XCTAssertTrue(Planner.describe($0).contains("cut off"))
        }
    }

    func testEmptyStepsIsAnError() {
        let body = data(["stop_reason": "end_turn", "content": [["type": "text", "text": planJSON([])]]])
        XCTAssertThrowsError(try stepTexts(provider: .claude, status: 200, data: body))
    }

    func testStepsAreCapped() throws {
        let many = (1...20).map { "Step \($0)" }
        XCTAssertEqual(try Planner.decodePlan(planJSON(many)).steps.count, Planner.maxSteps)
    }

    func testNotJSONIsAnError() {
        XCTAssertThrowsError(try stepTexts(provider: .openai, status: 200, data: Data("<html>".utf8)))
    }

    // MARK: Errors

    func testBadKey() {
        let claude = data(["type": "error", "error": ["type": "authentication_error", "message": "invalid x-api-key"]])
        XCTAssertTrue(Planner.failure(provider: .claude, status: 401, data: claude).message.contains("API key"))
        let openai = data(["error": ["message": "Incorrect API key provided: sk-abc", "type": "invalid_request_error", "param": NSNull(), "code": "invalid_api_key"], "status": 401])
        let message = Planner.failure(provider: .openai, status: 401, data: openai).message
        XCTAssertTrue(message.contains("API key"))
        XCTAssertFalse(message.contains("sk-abc"), "provider text that echoes part of a key must not be shown")
    }

    func testOutOfCreditAndRateLimit() {
        let quota = data(["error": ["message": "You exceeded your current quota", "type": "insufficient_quota", "code": "insufficient_quota"]])
        XCTAssertTrue(Planner.failure(provider: .openai, status: 429, data: quota).message.contains("out of credit"))
        let rate = data(["type": "error", "error": ["type": "rate_limit_error", "message": "Too many requests"]])
        XCTAssertTrue(Planner.failure(provider: .claude, status: 429, data: rate).message.contains("rate-limiting"))
        let credit = data(["type": "error", "error": ["type": "invalid_request_error", "message": "Your credit balance is too low to access the API."]])
        XCTAssertTrue(Planner.failure(provider: .claude, status: 400, data: credit).message.contains("out of credit"))
    }

    func testServerErrorAndUnknownBody() {
        XCTAssertTrue(Planner.failure(provider: .claude, status: 529, data: Data()).message.contains("trouble"))
        XCTAssertTrue(Planner.failure(provider: .openai, status: 418, data: Data("nope".utf8)).message.contains("418"))
    }

    func testOfflineDescription() {
        XCTAssertTrue(Planner.describe(URLError(.notConnectedToInternet)).contains("offline"))
    }
}

extension PlannerTests {
    func testSpendLimitsAreNotCalledRateLimits() {
        let anthropic = try! JSONSerialization.data(withJSONObject: ["type": "error", "error": [
            "type": "rate_limit_error",
            "message": "You have reached your API usage limits: your organization has crossed its monthly API usage threshold.",
            "details": ["error_code": "enforced_spend_limit_reached"],
        ]])
        let a = Planner.failure(provider: .claude, status: 429, data: anthropic).message
        XCTAssertTrue(a.contains("spending limit"), a)

        for code in ["organization_spend_limit_exceeded", "project_spend_limit_exceeded", "api_key_spend_limit_exceeded"] {
            let body = try! JSONSerialization.data(withJSONObject: ["error": ["message": "Limit reached", "type": "insufficient_quota", "code": code]])
            let m = Planner.failure(provider: .openai, status: 429, data: body).message
            XCTAssertTrue(m.contains("spending limit"), m)
        }
        let exhausted = try! JSONSerialization.data(withJSONObject: ["error": ["message": "No credit left", "type": "insufficient_quota", "code": "credit_balance_exhausted"]])
        XCTAssertTrue(Planner.failure(provider: .openai, status: 429, data: exhausted).message.contains("out of credit"))
    }
}

extension PlannerTests {
    func testEditorIsAddedToThePromptOnlyWhenKnown() throws {
        XCTAssertEqual(Planner.userMessage(goal: "Learn closures", editor: nil), "Learn closures")
        XCTAssertEqual(Planner.userMessage(goal: "Learn closures", editor: ""), "Learn closures")
        XCTAssertEqual(Planner.userMessage(goal: "Learn closures", editor: "Xcode"), "Learn closures\n\nEditor: Xcode")

        let claude = try Planner.planRequest(provider: .claude, model: "claude-opus-5-5", key: "k", goal: "g", editor: "VS Code")
        let messages = try XCTUnwrap(json(claude)["messages"] as? [[String: Any]])
        XCTAssertEqual(messages[0]["content"] as? String, "g\n\nEditor: VS Code")
        let openai = try Planner.planRequest(provider: .openai, model: "gpt-6.2-astra", key: "k", goal: "g", editor: "VS Code")
        XCTAssertEqual(try json(openai)["input"] as? String, "g\n\nEditor: VS Code")
    }

    func testEditorMatching() {
        XCTAssertEqual(Editor.detectable("com.microsoft.VSCode")?.id, "vscode")
        XCTAssertEqual(Editor.detectable("com.jetbrains.pycharm")?.id, "jetbrains")
        XCTAssertEqual(Editor.detectable("com.apple.dt.Xcode")?.id, "xcode")
        XCTAssertNil(Editor.detectable("com.apple.Terminal"), "terminals are a manual choice only")
        XCTAssertNil(Editor.detectable("com.apple.Safari"))
        XCTAssertNil(Editor.detectable(nil))
        XCTAssertEqual(Set(Editor.all.map(\.id)).count, Editor.all.count, "editor ids must be unique")
    }
}

extension PlannerTests {
    func testNonEditorsUnderAnEditorPrefixAreIgnored() {
        XCTAssertNil(Editor.detectable("com.jetbrains.toolbox"))
        XCTAssertNil(Editor.detectable("com.jetbrains.gateway"))
        XCTAssertEqual(Editor.detectable("com.jetbrains.intellij")?.id, "jetbrains")
        XCTAssertEqual(Editor.detectable("com.rstudio.desktop")?.id, "rstudio")
    }
}


// MARK: - Helpers

/// A plan reply in the shape both providers are asked for.
func planJSON(_ steps: [String], starter: (String, String)? = nil, summary: String = "") -> String {
    let object: [String: Any] = [
        "summary": summary,
        "starter": ["needed": starter != nil, "filename": starter?.0 ?? "", "content": starter?.1 ?? ""],
        "steps": steps.map { ["text": $0, "why": "", "check": true] },
    ]
    return String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
}

func stepTexts(provider: AIProvider, status: Int, data: Data) throws -> [String] {
    try Planner.plan(provider: provider, status: status, data: data).steps.map(\.text)
}

// MARK: - Starting from nothing, and pointing

final class TeachingTests: XCTestCase {
    private func body(_ request: URLRequest) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
    }
    private let image = Planner.Image(data: Data([1, 2, 3]), mediaType: "image/jpeg", width: 1512, height: 982)

    func testPlanCarriesWhyAndStarter() throws {
        let text = ##"{"summary":"Write a for loop.","starter":{"needed":true,"filename":"loops.py","content":"# TODO\n"},"steps":[{"text":"Open the file.","why":"So you know the layout."}]}"##
        let plan = try Planner.decodePlan(text)
        XCTAssertEqual(plan.summary, "Write a for loop.")
        XCTAssertEqual(plan.starter, Planner.Starter(filename: "loops.py", content: "# TODO\n"))
        XCTAssertEqual(plan.steps, [Planner.Step(text: "Open the file.", why: "So you know the layout.")])
    }

    func testStarterIgnoredWhenNotNeededOrEmpty() throws {
        XCTAssertNil(try Planner.decodePlan(planJSON(["One"])).starter)
        XCTAssertNil(try Planner.decodePlan(planJSON(["One"], starter: ("a.py", "   "))).starter)
        XCTAssertNil(try Planner.decodePlan(planJSON(["One"], starter: ("", "print(1)"))).starter)
        XCTAssertNotNil(try Planner.decodePlan(planJSON(["One"], starter: ("a.py", "print(1)"))).starter)
    }

    func testPlanSchemaIsStrictForBothProviders() {
        func check(_ schema: [String: Any], _ path: String) {
            guard schema["type"] as? String == "object" else {
                if let items = schema["items"] as? [String: Any] { check(items, path + "[]") }
                return
            }
            let properties = schema["properties"] as? [String: Any] ?? [:]
            XCTAssertEqual(schema["additionalProperties"] as? Bool, false, path)
            XCTAssertEqual(Set(schema["required"] as? [String] ?? []), Set(properties.keys), "every property must be required at \(path)")
            for (name, value) in properties {
                let child = value as? [String: Any] ?? [:]
                for banned in ["minimum", "maximum", "minLength", "maxLength", "minItems", "maxItems"] {
                    XCTAssertNil(child[banned], "\(banned) is not accepted by both providers at \(path).\(name)")
                }
                check(child, path + "." + name)
            }
        }
        check(Planner.planSchema, "plan")
        check(Planner.targetSchema, "target")
    }

    func testPlanRequestWithScreenshot() throws {
        let claude = try body(Planner.planRequest(provider: .claude, model: "claude-opus-5-5", key: "k", goal: "g", image: image))
        let content = try XCTUnwrap((claude["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]])
        XCTAssertEqual(content.map { $0["type"] as? String }, ["text", "image"])
        let source = try XCTUnwrap(content[1]["source"] as? [String: Any])
        XCTAssertEqual(source["type"] as? String, "base64")
        XCTAssertEqual(source["media_type"] as? String, "image/jpeg")
        XCTAssertEqual(source["data"] as? String, "AQID")

        let openai = try body(Planner.planRequest(provider: .openai, model: "gpt-6.2-astra", key: "k", goal: "g", image: image))
        let input = try XCTUnwrap((openai["input"] as? [[String: Any]])?.first)
        XCTAssertEqual(input["role"] as? String, "user")
        let parts = try XCTUnwrap(input["content"] as? [[String: Any]])
        XCTAssertEqual(parts.map { $0["type"] as? String }, ["input_text", "input_image"])
        XCTAssertEqual(parts[1]["image_url"] as? String, "data:image/jpeg;base64,AQID")
        XCTAssertEqual(parts[1]["detail"] as? String, "original")
    }

    func testPointingRequest() throws {
        for provider in AIProvider.allCases {
            let request = try Planner.pointingRequest(
                provider: provider, model: provider.defaultModel, key: "k", goal: "Learn loops",
                step: "Click Run", editor: "VS Code", image: image)
            let text = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
            XCTAssertTrue(text.contains("1512x982"), "the image size must be stated so pixel answers line up")
            XCTAssertTrue(text.contains("Click Run"))
            XCTAssertTrue(text.contains("screen_target") || provider == .claude)
        }
    }

    func testTargetIsNormalisedAndClamped() throws {
        let t = try XCTUnwrap(Planner.target(found: true, x: 756, y: 491, width: 100, height: 40, label: " Run button ", imageWidth: 1512, imageHeight: 982))
        XCTAssertEqual(t.label, "Run button")
        XCTAssertEqual(t.rect.midX, 0.5, accuracy: 0.001)
        XCTAssertEqual(t.rect.midY, 0.5, accuracy: 0.001)
        XCTAssertEqual(t.rect.width, 100.0 / 1512, accuracy: 0.0001)

        // Near the corner the box is pulled back inside the image.
        let corner = try XCTUnwrap(Planner.target(found: true, x: 1510, y: 2, width: 60, height: 60, label: "x", imageWidth: 1512, imageHeight: 982))
        XCTAssertLessThanOrEqual(corner.rect.maxX, 1.0001)
        XCTAssertGreaterThanOrEqual(corner.rect.minY, 0)

        XCTAssertNil(Planner.target(found: false, x: 10, y: 10, width: 10, height: 10, label: "", imageWidth: 100, imageHeight: 100))
        XCTAssertNil(Planner.target(found: true, x: 5000, y: 10, width: 10, height: 10, label: "", imageWidth: 100, imageHeight: 100), "outside the image")
        XCTAssertNil(Planner.target(found: true, x: 50, y: 50, width: 95, height: 95, label: "", imageWidth: 100, imageHeight: 100), "most of the screen is not a target")
        // A zero-size answer still gets a visible box.
        let dot = try XCTUnwrap(Planner.target(found: true, x: 50, y: 50, width: 0, height: 0, label: "", imageWidth: 1000, imageHeight: 1000))
        XCTAssertGreaterThan(dot.rect.width, 0)
    }

    func testTargetParsedFromBothProviders() throws {
        let answer = #"{"found":true,"x":100,"y":200,"width":40,"height":20,"label":"Explorer"}"#
        let claude = try JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "text", "text": answer]]])
        XCTAssertEqual(try Planner.target(provider: .claude, status: 200, data: claude, image: image)?.label, "Explorer")
        let openai = try JSONSerialization.data(withJSONObject: ["status": "completed", "output": [["type": "message", "content": [["type": "output_text", "text": answer]]]]])
        XCTAssertEqual(try Planner.target(provider: .openai, status: 200, data: openai, image: image)?.label, "Explorer")
        let none = try JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "text", "text": #"{"found":false,"x":0,"y":0,"width":0,"height":0,"label":""}"#]]])
        XCTAssertNil(try Planner.target(provider: .claude, status: 200, data: none, image: image))
    }

    func testFittedSizeMatchesDocumentedExamples() {
        // From Anthropic's vision docs: 1920x1080 is unchanged on the high-resolution tier and 1456x819 on standard.
        let high = Planner.fittedSize(width: 1920, height: 1080, maxEdge: 2576, maxTokens: 4784)
        XCTAssertEqual([high.width, high.height], [1920, 1080])
        let standard = Planner.fittedSize(width: 1920, height: 1080, maxEdge: 1568, maxTokens: 1568)
        XCTAssertEqual([standard.width, standard.height], [1456, 819])
        let big = Planner.fittedSize(width: 3840, height: 2160, maxEdge: 2576, maxTokens: 4784)
        XCTAssertEqual([big.width, big.height], [2576, 1449])
        // A MacBook screen in points fits as it is.
        let laptop = Planner.fittedSize(width: 1512, height: 982, maxEdge: 2576, maxTokens: 4784)
        XCTAssertEqual([laptop.width, laptop.height], [1512, 982])
        let tall = Planner.fittedSize(width: 1080, height: 1920, maxEdge: 1568, maxTokens: 1568)
        XCTAssertEqual([tall.width, tall.height], [819, 1456])
    }

    func testSafeFileNames() {
        XCTAssertEqual(PracticeFiles.safeName("loops.py"), "loops.py")
        XCTAssertEqual(PracticeFiles.safeName("../../.ssh/authorized_keys"), "authorized_keys.txt")
        XCTAssertEqual(PracticeFiles.safeName("/etc/passwd"), "passwd.txt")
        XCTAssertEqual(PracticeFiles.safeName(".zshrc"), "zshrc.txt")
        XCTAssertEqual(PracticeFiles.safeName("run.command"), "run_command.txt")
        XCTAssertEqual(PracticeFiles.safeName("evil.app"), "evil_app.txt")
        XCTAssertEqual(PracticeFiles.safeName(""), "practice.txt")
        XCTAssertEqual(PracticeFiles.safeName("a:b*c?.js"), "a_b_c.js")
        XCTAssertEqual(PracticeFiles.safeName("C:\\Users\\x\\main.swift"), "main.swift")
        XCTAssertLessThanOrEqual(PracticeFiles.safeName(String(repeating: "a", count: 300) + ".py").count, 64)
    }

    func testWritingAStarterNeverOverwritesOrEscapes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("spotter-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let starter = Planner.Starter(filename: "../../escape.py", content: "print('hi')\n")
        let first = try PracticeFiles.write(starter, goal: "Learn Python loops!", in: root)
        let second = try PracticeFiles.write(starter, goal: "Learn Python loops!", in: root)
        XCTAssertNotEqual(first.file, second.file)
        XCTAssertNotEqual(first.folder, second.folder, "each session gets its own folder")
        XCTAssertEqual(first.file.lastPathComponent, "escape.py")
        XCTAssertEqual(second.file.lastPathComponent, "escape.py", "the saved name is always the name shown")
        XCTAssertTrue(first.file.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path))
        XCTAssertTrue(first.folder.lastPathComponent.hasSuffix("-python-loops"), first.folder.lastPathComponent)
        XCTAssertEqual(try String(contentsOf: first.file, encoding: .utf8), "print('hi')\n")
        XCTAssertThrowsError(try PracticeFiles.write(Planner.Starter(filename: "big.py", content: String(repeating: "x", count: 300_000)), goal: "g", in: root))
    }

    func testArrowStaysOnScreen() {
        let bounds = CGSize(width: 1512, height: 982)
        for box in [CGRect(x: 0, y: 0, width: 40, height: 40), CGRect(x: 1470, y: 940, width: 40, height: 40),
                    CGRect(x: 736, y: 471, width: 40, height: 40), CGRect(x: 0, y: 470, width: 48, height: 48)] {
            let g = ArrowGeometry(box: box, bounds: bounds)
            XCTAssertTrue(CGRect(origin: .zero, size: bounds).contains(g.tail), "\(box)")
            XCTAssertFalse(box.contains(g.tip), "the tip stops short of the box, \(box)")
            XCTAssertFalse(g.direction.dx.isNaN || g.direction.dy.isNaN)
        }
    }
}

final class PracticeFolderTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("spotter folder \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func resolved(_ text: String) -> String? {
        if case .success(let url) = PracticeSettings.resolve(text) { return url.path }
        return nil
    }

    func testAcceptsThePathHoweverItWasCopied() {
        let path = folder.standardizedFileURL.path
        XCTAssertEqual(resolved(path), path)
        XCTAssertEqual(resolved("  \(path)\n"), path, "stray spaces and a newline")
        XCTAssertEqual(resolved("'\(path)'"), path, "quoted")
        XCTAssertEqual(resolved("\"\(path)\""), path)
        XCTAssertEqual(resolved(path.replacingOccurrences(of: " ", with: "\\ ")), path, "Terminal-style escaped spaces")
        XCTAssertEqual(resolved(folder.absoluteString), path, "a file:// link")
        XCTAssertEqual(resolved(path + "/"), path, "trailing slash")
    }

    func testExpandsTilde() {
        XCTAssertEqual(resolved("~"), FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path)
    }

    func testRejectsWhatIsNotAUsableFolder() throws {
        func message(_ text: String) -> String? {
            if case .failure(let failure) = PracticeSettings.resolve(text) { return failure.message }
            return nil
        }
        XCTAssertNotNil(message(""))
        XCTAssertNotNil(message("   "))
        XCTAssertTrue(try XCTUnwrap(message("practice")).contains("full folder path"))
        XCTAssertTrue(try XCTUnwrap(message(folder.path + "/missing")).contains("can’t find"))
        let file = folder.appendingPathComponent("note.txt")
        try Data("x".utf8).write(to: file)
        XCTAssertTrue(try XCTUnwrap(message(file.path)).contains("is a file"))
    }

    func testPracticeItemsBecomeSubfoldersOfTheChosenFolder() throws {
        let saved = try PracticeFiles.write(Planner.Starter(filename: "loops.py", content: "# TODO\n"), goal: "Teach me loops", in: folder)
        XCTAssertEqual(saved.folder.deletingLastPathComponent().standardizedFileURL.path, folder.standardizedFileURL.path)
        XCTAssertEqual(saved.file.deletingLastPathComponent().standardizedFileURL.path, saved.folder.standardizedFileURL.path)
    }
}

extension PracticeFolderTests {
    func testOddFolderNamesAndShellEscapes() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("spotter-odd-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        for name in ["Bob's Code", "My Practice (new)", "R&D", "ends with quote'", "'quoted name'"] {
            let dir = base.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let path = dir.standardizedFileURL.path
            guard case .success(let plain) = PracticeSettings.resolve(path) else { return XCTFail("plain: \(name)") }
            XCTAssertEqual(plain.path, path, name)
            // The way Terminal writes it when a folder is dragged in.
            var escaped = ""
            for c in path { if " '()&".contains(c) { escaped.append("\\") }; escaped.append(c) }
            guard case .success(let shell) = PracticeSettings.resolve(escaped + " ") else { return XCTFail("escaped: \(name)") }
            XCTAssertEqual(shell.path, path, name)
        }
    }
}

final class CommentStyleTests: XCTestCase {
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("spotter-home-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: home) }

    private func install(under relative: String = ".vscode/extensions", version: String = "3.2.0", package: String? = nil) throws {
        let folder = home.appendingPathComponent("\(relative)/aaron-bond.better-comments-\(version)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let package { try Data(package.utf8).write(to: folder.appendingPathComponent("package.json")) }
    }

    private func writeSettings(_ text: String, at relative: String = "Library/Application Support/Code/User/settings.json") throws {
        let url = home.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    func testNothingWithoutTheExtension() {
        XCTAssertEqual(CommentStyle.tags(editorID: "vscode", home: home), [])
        XCTAssertNil(CommentStyle.promptLine([]))
    }

    func testDefaultsWhenInstalledAndStrikethroughIsLeftOut() throws {
        try install()
        let tags = CommentStyle.tags(editorID: "vscode", home: home)
        XCTAssertEqual(tags.map(\.tag), ["!", "?", "todo", "*"])
        XCTAssertEqual(tags.first { $0.tag == "todo" }?.meaning, "code the learner must write here")
        let line = try XCTUnwrap(CommentStyle.promptLine(tags))
        XCTAssertTrue(line.hasPrefix("Comment tags: "))
        XCTAssertTrue(line.contains("\"!\" = a warning"))
    }

    func testOnlyForEditorsThatHaveIt() throws {
        try install()
        XCTAssertEqual(CommentStyle.tags(editorID: "xcode", home: home), [])
        XCTAssertEqual(CommentStyle.tags(editorID: "cursor", home: home), [], "installed for VS Code, not Cursor")
        XCTAssertEqual(CommentStyle.tags(editorID: nil, home: home), [])
        try install(under: ".cursor/extensions")
        XCTAssertFalse(CommentStyle.tags(editorID: "cursor", home: home).isEmpty)
    }

    func testPackagedDefaultsAreRead() throws {
        try install(package: #"{"contributes":{"configuration":{"properties":{"better-comments.tags":{"default":[{"tag":"!"},{"tag":"note"}]}}}}}"#)
        XCTAssertEqual(CommentStyle.tags(editorID: "vscode", home: home).map(\.tag), ["!", "note"])
    }

    func testTheLearnersOwnTagsWinAndSettingsMayHaveComments() throws {
        try install()
        try writeSettings("""
        {
            // my settings
            "editor.fontSize": 14, /* block */
            "url": "https://example.com/a//b",
            "better-comments.tags": [
                { "tag": "!!", "color": "#f00" },
                { "tag": "//", "strikethrough": true },
                { "tag": "TODO", "color": "#fa0" }, // trailing comma next
            ],
        }
        """)
        let tags = CommentStyle.tags(editorID: "vscode", home: home)
        XCTAssertEqual(tags.map(\.tag), ["!!", "TODO"])
        XCTAssertEqual(tags[0].meaning, "a highlight", "an unknown custom tag is a plain highlight")
        XCTAssertEqual(tags[1].meaning, "code the learner must write here")
    }

    func testJSONCommentStripping() throws {
        let cleaned = CommentStyle.strippingJSONComments(#"{"a": "x // not a comment", "b": [1, 2, ], /* c */ "d": "say \"hi\", ok",}"#)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(cleaned.utf8)) as? [String: Any])
        XCTAssertEqual(object["a"] as? String, "x // not a comment")
        XCTAssertEqual(object["d"] as? String, "say \"hi\", ok")
        XCTAssertEqual((object["b"] as? [Int]) ?? [], [1, 2])
    }

    func testTagsReachThePrompt() throws {
        let line = "Comment tags: \"!\" = a warning or a common mistake to avoid"
        XCTAssertEqual(Planner.userMessage(goal: "g", editor: "VS Code", commentTags: line), "g\n\nEditor: VS Code\n\(line)")
        XCTAssertEqual(Planner.userMessage(goal: "g", editor: nil, commentTags: nil), "g")
        let request = try Planner.planRequest(provider: .claude, model: "claude-opus-5-5", key: "k", goal: "g", editor: "VS Code", commentTags: line)
        XCTAssertTrue(String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self).contains("Comment tags:"))
    }
}

extension CommentStyleTests {
    func testWindowsLineEndingsInSettings() throws {
        try install()
        try writeSettings("{\r\n  // comment\r\n  \"better-comments.tags\": [ { \"tag\": \"note\" } ]\r\n}\r\n")
        XCTAssertEqual(CommentStyle.tags(editorID: "vscode", home: home).map(\.tag), ["note"])
    }

    func testTagsFromOneProductAreNotAppliedToAnother() throws {
        // Extension only in VS Code Insiders; custom tags only in stable VS Code's settings.
        try install(under: ".vscode-insiders/extensions")
        try writeSettings(#"{"better-comments.tags": [{"tag": "stable-only"}]}"#)
        XCTAssertEqual(CommentStyle.tags(editorID: "vscode", home: home).map(\.tag), ["!", "?", "todo", "*"])
    }

    func testNewestVersionIsChosenNumerically() throws {
        try install(version: "3.2.0", package: #"{"contributes":{"configuration":{"properties":{"better-comments.tags":{"default":[{"tag":"old"}]}}}}}"#)
        try install(version: "3.10.0", package: #"{"contributes":{"configuration":{"properties":{"better-comments.tags":{"default":[{"tag":"new"}]}}}}}"#)
        XCTAssertEqual(CommentStyle.tags(editorID: "vscode", home: home).map(\.tag), ["new"])
    }

    func testInstructionsCoverTheFormsTheEditorRecognises() {
        let text = Planner.instructions
        for needle in ["Comment tags", "single-line comment", "<!-- ! ... -->", "/* ! ... */", "never begin with a tag"] {
            XCTAssertTrue(text.contains(needle), needle)
        }
    }
}

final class ModeAndCheckTests: XCTestCase {
    func testEveryModeIsDescribedToTheModel() {
        for mode in Mode.allCases {
            XCTAssertTrue(Planner.instructions.contains("- \(mode.rawValue):"), "instructions must define \(mode.rawValue)")
            XCTAssertEqual(mode.promptLine, "Mode: \(mode.rawValue)")
        }
        XCTAssertGreaterThan(Mode.learn.maxSteps, Mode.practice.maxSteps, "teaching takes more steps than drilling")
        XCTAssertNotEqual(Mode.learn.accent, Mode.practice.accent)
        XCTAssertNotEqual(Mode.rebuild.accent, Mode.practice.accent)
    }

    func testModeReachesTheRequestAndRaisesTheStepLimit() throws {
        XCTAssertEqual(Planner.userMessage(goal: "Sets", editor: "VS Code", commentTags: nil, mode: .learn), "Sets\n\nMode: learn\nEditor: VS Code")
        XCTAssertEqual(Planner.userMessage(goal: "Sets", editor: nil), "Sets")
        let request = try Planner.planRequest(provider: .openai, model: "gpt-6.2-astra", key: "k", goal: "Sets", mode: .rebuild)
        XCTAssertTrue(String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self).contains("Mode: rebuild"))

        let many = planJSON((1...20).map { "Step \($0)" })
        XCTAssertEqual(try Planner.decodePlan(many).steps.count, 8)
        XCTAssertEqual(try Planner.decodePlan(many, maxSteps: Mode.learn.maxSteps).steps.count, 12)
    }

    func testCheckRequestCarriesTheStepAndTheFiles() throws {
        let files = [(name: "sets.js", content: "const fruits = new Set();\n")]
        for provider in AIProvider.allCases {
            let request = try Planner.checkRequest(
                provider: provider, model: provider.defaultModel, key: "SECRET", goal: "Learn sets",
                step: "Create an empty Set", editor: "VS Code", files: files, image: nil)
            let body = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
            XCTAssertTrue(body.contains("Create an empty Set"))
            XCTAssertTrue(body.contains("sets.js"))
            XCTAssertTrue(body.contains("new Set()"))
            XCTAssertFalse(body.contains("SECRET"))
        }
        XCTAssertTrue(Planner.checkMessage(goal: "g", step: "s", editor: nil, files: []).contains("judge from the screenshot"))
    }

    func testVerdictParsing() throws {
        func claude(_ text: String) -> Data {
            try! JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "text", "text": text]]])
        }
        let pass = try Planner.verdict(provider: .claude, status: 200, data: claude(#"{"passed":true,"feedback":" Nice: `fruits` is a Set. "}"#))
        XCTAssertEqual(pass, Planner.Verdict(passed: true, feedback: "Nice: `fruits` is a Set."))
        let fail = try Planner.verdict(provider: .claude, status: 200, data: claude(#"{"passed":false,"feedback":"`add` is missing."}"#))
        XCTAssertFalse(fail.passed)
        XCTAssertThrowsError(try Planner.verdict(provider: .claude, status: 200, data: claude("not json")))
        XCTAssertThrowsError(try Planner.verdict(provider: .claude, status: 401, data: Data()))
        let openai = try JSONSerialization.data(withJSONObject: ["status": "completed", "output": [["type": "message", "content": [["type": "output_text", "text": #"{"passed":true,"feedback":"ok"}"#]]]]])
        XCTAssertTrue(try Planner.verdict(provider: .openai, status: 200, data: openai).passed)
    }

    func testReadingASessionFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("spotter-read-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("sub"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("print(1)\n".utf8).write(to: folder.appendingPathComponent("a.py"))
        try Data("secret".utf8).write(to: folder.appendingPathComponent(".env"))
        try Data([0xFF, 0xFE, 0x00]).write(to: folder.appendingPathComponent("b.py"))        // not text
        try Data("x".utf8).write(to: folder.appendingPathComponent("tool.command"))          // not a source type
        try Data(String(repeating: "x", count: 30_000).utf8).write(to: folder.appendingPathComponent("big.js"))
        let files = PracticeFiles.readSession(folder: folder)
        XCTAssertEqual(files.map(\.name), ["a.py"])
        XCTAssertEqual(files.first?.content, "print(1)\n")
        XCTAssertTrue(PracticeFiles.readSession(folder: folder.appendingPathComponent("missing")).isEmpty)
    }

    func testVerdictSchemaIsStrict() {
        XCTAssertEqual(Planner.verdictSchema["additionalProperties"] as? Bool, false)
        XCTAssertEqual(Set(Planner.verdictSchema["required"] as? [String] ?? []), ["passed", "feedback"])
    }
}


extension ModeAndCheckTests {
    func testStepsSayWhetherThereIsAnythingToCheck() throws {
        let text = #"{"summary":"","starter":{"needed":false,"filename":"","content":""},"steps":[{"text":"A Set holds each value once.","why":"","check":false},{"text":"Create one.","why":"","check":true},{"text":"Old format."}]}"#
        let steps = try Planner.decodePlan(text).steps
        XCTAssertEqual(steps.map(\.check), [false, true, true], "a missing flag means check it")
    }

    func testLongExplanationsAreNotCutMidSentence() {
        let sentence = "A Set is a collection that holds each value only once. "
        let long = String(repeating: sentence, count: 20)
        let cut = Planner.clipped(long, 300)
        XCTAssertLessThanOrEqual(cut.count, 300)
        XCTAssertTrue(cut.hasSuffix("."), cut)
        XCTAssertEqual(Planner.clipped("short", 300), "short")
        let noStops = String(repeating: "word ", count: 100)
        XCTAssertTrue(Planner.clipped(noStops, 50).hasSuffix("…"))
        let ticks = "Use `add` and then `size` and then `has` and `delete` and `clear`"
        XCTAssertEqual(Planner.clipped(ticks, 40).filter { $0 == "`" }.count % 2, 0, "no dangling backtick")
        // A learn-mode explanation of about 500 characters survives whole.
        let explanation = String(repeating: sentence, count: 9)
        XCTAssertEqual(Planner.clipped(explanation, 700), explanation.trimmingCharacters(in: .whitespaces))
    }

    func testBroadFoldersAreNotOpenedWhole() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        XCTAssertTrue(PracticeFiles.isBroadFolder(home))
        XCTAssertTrue(PracticeFiles.isBroadFolder(home.appendingPathComponent("Desktop")))
        XCTAssertTrue(PracticeFiles.isBroadFolder(home.appendingPathComponent("Documents/")))
        XCTAssertTrue(PracticeFiles.isBroadFolder(URL(fileURLWithPath: "/")))
        XCTAssertTrue(PracticeFiles.isBroadFolder(URL(fileURLWithPath: "/Volumes/USB")))
        XCTAssertFalse(PracticeFiles.isBroadFolder(home.appendingPathComponent("Desktop/Practices")))
        XCTAssertFalse(PracticeFiles.isBroadFolder(URL(fileURLWithPath: "/Volumes/USB/Practice")))
    }

    func testCheckSaysTheFilesAreAsSaved() {
        XCTAssertTrue(Planner.checkInstructions.contains("as last SAVED to disk"))
        XCTAssertTrue(Planner.checkMessage(goal: "g", step: "s", editor: nil, files: [(name: "a.py", content: "x")]).contains("as last saved"))
        XCTAssertTrue(Planner.instructions.contains("The Mode line decides this"))
    }
}


final class RunnablePathTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_796_342_400) // a fixed date

    func testFolderNamesHaveNoSpacesAndNameTheTopic() {
        for goal in ["I want to learn about Sets", "i want to practice sets", "Teach me how Python for loops work",
                     "help me with SQL joins please", "Sets"] {
            let name = PracticeFiles.folderName(goal: goal, date: day)
            XCTAssertFalse(name.contains(" "), name)
            XCTAssertFalse(name.hasSuffix("-"), name)
        }
        XCTAssertTrue(PracticeFiles.folderName(goal: "I want to learn about Sets", date: day).hasSuffix("-sets"))
        XCTAssertTrue(PracticeFiles.folderName(goal: "Teach me how Python for loops work", date: day).hasSuffix("-python-loops"))
        // Nothing but filler: keep the words rather than end up with no name.
        XCTAssertTrue(PracticeFiles.folderName(goal: "I want to learn", date: day).hasSuffix("-i-want-to-learn"))
        // No usable characters at all: just the date.
        XCTAssertEqual(PracticeFiles.folderName(goal: "!!!", date: day).count, 10)
    }

    func testFileNamesHaveNoSpaces() {
        XCTAssertEqual(PracticeFiles.safeName("sets practice.js"), "sets-practice.js")
        XCTAssertEqual(PracticeFiles.safeName("  my file .py"), "my-file.py")
        XCTAssertFalse(PracticeFiles.safeName("a b c d.swift").contains(" "))
    }

    func testTheWholePathCanBePastedIntoATerminalUnquoted() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("spotter-run-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let starter = Planner.Starter(filename: "sets practice.js", content: "console.log(1)\n")
        let expected = PracticeFiles.nextFolderName(goal: "I want to learn about Sets", in: root)
        let first = try PracticeFiles.write(starter, goal: "I want to learn about Sets", in: root)
        XCTAssertEqual(first.folder.lastPathComponent, expected, "the name told to the AI is the name used")
        let relative = first.folder.lastPathComponent + "/" + first.file.lastPathComponent
        XCTAssertFalse(relative.contains(" "), relative)
        // A second session on the same day gets its own, still space-free, folder.
        let nextName = PracticeFiles.nextFolderName(goal: "I want to learn about Sets", in: root)
        XCTAssertNotEqual(nextName, expected)
        XCTAssertFalse(nextName.contains(" "))
        let second = try PracticeFiles.write(starter, goal: "I want to learn about Sets", in: root)
        XCTAssertEqual(second.folder.lastPathComponent, nextName)
    }

    func testSubfolderReachesThePrompt() throws {
        let message = Planner.userMessage(goal: "Sets", editor: "VS Code", mode: .learn, subfolder: "2026-12-04-sets")
        XCTAssertEqual(message, "Sets\n\nMode: learn\nPractice subfolder: 2026-12-04-sets\nEditor: VS Code")
        XCTAssertTrue(Planner.instructions.contains("Practice subfolder"))
        let request = try Planner.planRequest(provider: .claude, model: "claude-opus-5-5", key: "k", goal: "Sets", subfolder: "2026-12-04-sets")
        XCTAssertTrue(String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self).contains("Practice subfolder: 2026-12-04-sets"))
    }

    func testCorrectHasItsOwnGreen() {
        for mode in Mode.allCases { XCTAssertNotEqual(mode.accent, Accent.correct) }
    }
}

extension RunnablePathTests {
    func testThePromisedSubfolderIsUsedWhenStillFree() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("spotter-pref-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let starter = Planner.Starter(filename: "a.py", content: "print(1)\n")
        let kept = try PracticeFiles.write(starter, goal: "Sets", in: root, preferredFolder: "2026-01-01-sets")
        XCTAssertEqual(kept.folder.lastPathComponent, "2026-01-01-sets")
        // Taken now: falls back to a fresh name rather than writing into someone else's folder.
        let other = try PracticeFiles.write(starter, goal: "Sets", in: root, preferredFolder: "2026-01-01-sets")
        XCTAssertNotEqual(other.folder.lastPathComponent, "2026-01-01-sets")
        // A name that tries to leave the practice folder is ignored.
        let safe = try PracticeFiles.write(starter, goal: "Sets", in: root, preferredFolder: "../escape")
        XCTAssertEqual(safe.folder.deletingLastPathComponent().standardizedFileURL.path, root.standardizedFileURL.path)
    }
}

final class SpeechTextTests: XCTestCase {
    func testCodeIsReadAsWords() {
        XCTAssertEqual(SpeechText.spoken("Create one with `new Set()`."), "Create one with new Set.")
        XCTAssertEqual(SpeechText.spoken("Log `fruits.size` now."), "Log fruits dot size now.")
        XCTAssertEqual(SpeechText.spoken("Use `a === b`, not `a == b`."), "Use a triple equals b, not a double equals b.")
        XCTAssertEqual(SpeechText.spoken("Read `items[0]` first."), "Read items at 0 first.")
        XCTAssertEqual(SpeechText.spoken("Name it `my_set`."), "Name it my set.")
        XCTAssertEqual(SpeechText.spoken("✓ Nice work…"), "Nice work.")
        XCTAssertEqual(SpeechText.spoken("Line one.\nLine two."), "Line one. Line two.")
        // A sentence's own full stop and decimals are left alone.
        XCTAssertEqual(SpeechText.spoken("Version 3.5 works. Done."), "Version 3.5 works. Done.")
    }

    func testPartsAreJoinedAsSentences() {
        XCTAssertEqual(SpeechText.joined(["Good, that works", "Now add a value.", "It keeps one copy"]),
                       "Good, that works. Now add a value. It keeps one copy.")
        XCTAssertEqual(SpeechText.joined(["", "  ", "Only this"]), "Only this.")
        XCTAssertEqual(SpeechText.joined(["Is it right?"]), "Is it right?")
    }

    func testSplitsIntoSentences() {
        let text = "A Set keeps each value only once. Adding the same value twice changes nothing! Why does that matter here?"
        XCTAssertEqual(SpeechText.sentences(text).count, 3)
        XCTAssertEqual(SpeechText.sentences(""), [])
        XCTAssertEqual(SpeechText.sentences("   "), [])
        // Tiny fragments ride along with a neighbour instead of being spoken alone.
        XCTAssertEqual(SpeechText.sentences("Yes. Now create an empty Set called fruits in your file."), ["Yes. Now create an empty Set called fruits in your file."])
        // A decimal point does not end a sentence.
        XCTAssertEqual(SpeechText.sentences("Python 3.12 has a faster interpreter than before.").count, 1)
    }

    func testVeryLongSentencesBreakAtAComma() {
        let long = "When you add a value that the Set already holds, " + String(repeating: "which happens more often than you would think, ", count: 6) + "nothing changes at all."
        let parts = SpeechText.sentences(long, maxLength: 120)
        XCTAssertGreaterThan(parts.count, 1)
        XCTAssertTrue(parts.allSatisfy { $0.count <= 200 }, "\(parts.map(\.count))")
        // Nothing is lost in the splitting.
        XCTAssertEqual(parts.joined(separator: " ").replacingOccurrences(of: " ", with: ""), SpeechText.spoken(long).replacingOccurrences(of: " ", with: ""))
    }
}

extension SpeechTextTests {
    func testAbbreviationsAndOperatorsAreSpoken() {
        XCTAssertEqual(SpeechText.spoken("Use a loop, e.g. a for loop."), "Use a loop, for example, a for loop.")
        XCTAssertEqual(SpeechText.spoken("Keep one copy, i.e. no repeats."), "Keep one copy, that is, no repeats.")
        XCTAssertEqual(SpeechText.spoken("Check that `count > 3` and `i < items.length`."),
                       "Check that count is greater than 3 and i is less than items dot length.")
        XCTAssertEqual(SpeechText.spoken("Write `x = a * b`."), "Write x = a times b.")
        XCTAssertEqual(SpeechText.spoken("Tabs vs spaces."), "Tabs versus spaces.")
        // An abbreviation in the middle does not end the sentence.
        XCTAssertEqual(SpeechText.sentences("Use a collection, e.g. a Set, when you only need each value once.").count, 1)
        // Single-letter member access is still read as "dot".
        XCTAssertEqual(SpeechText.spoken("Read `s.size`."), "Read s dot size.")
    }
}

@MainActor
final class ResumeTests: XCTestCase {
    private var url: URL!

    override func setUp() async throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("spotter-session-\(UUID().uuidString)/session.json")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    private func sample(index: Int = 2, savedAt: Date = Date(), starter: SavedSession.Starter? = nil) -> SavedSession {
        SavedSession(
            goal: "Learn about Sets", mode: "learn",
            steps: (1...5).map { SavedSession.Step(text: "Step \($0)", why: "Why \($0)", check: $0 > 2, video: "") },
            index: index, summary: "Use a Set.", starter: starter, sessionFolder: nil, starterFile: nil,
            plannedSubfolder: "2026-12-04-sets", provider: nil, model: nil, savedAt: savedAt)
    }

    func testSaveLoadRoundTrip() throws {
        let saved = sample()
        SessionStore.save(saved, to: url)
        let loaded = try XCTUnwrap(SessionStore.load(from: url))
        XCTAssertEqual(loaded.goal, saved.goal)
        XCTAssertEqual(loaded.steps, saved.steps)
        XCTAssertEqual(loaded.index, 2)
        XCTAssertEqual(loaded.mode, "learn")
        SessionStore.clear(at: url)
        XCTAssertNil(SessionStore.load(from: url))
    }

    func testUnusableFilesAreIgnored() throws {
        XCTAssertNil(SessionStore.load(from: url), "no file")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        XCTAssertNil(SessionStore.load(from: url), "garbage")
        SessionStore.save(sample(savedAt: Date().addingTimeInterval(-40 * 24 * 3600)), to: url)
        XCTAssertNil(SessionStore.load(from: url), "too old")
        // An index beyond the steps is pulled back into range rather than crashing later.
        SessionStore.save(sample(index: 99), to: url)
        XCTAssertEqual(SessionStore.load(from: url)?.index, 4)
        // A session with no steps is never written.
        var empty = sample(); empty.steps = []
        SessionStore.clear(at: url)
        SessionStore.save(empty, to: url)
        XCTAssertNil(SessionStore.load(from: url))
    }

    func testAgeWording() {
        let now = Date()
        XCTAssertEqual(SessionStore.age(of: sample(savedAt: now.addingTimeInterval(-20)), now: now), "just now")
        XCTAssertEqual(SessionStore.age(of: sample(savedAt: now.addingTimeInterval(-25 * 60)), now: now), "25 minutes ago")
        XCTAssertEqual(SessionStore.age(of: sample(savedAt: now.addingTimeInterval(-5 * 3600)), now: now), "5 hours ago")
        XCTAssertEqual(SessionStore.age(of: sample(savedAt: now.addingTimeInterval(-30 * 3600)), now: now), "yesterday")
        XCTAssertEqual(SessionStore.age(of: sample(savedAt: now.addingTimeInterval(-4 * 86_400)), now: now), "4 days ago")
    }

    func testASessionOffersAndResumesWhatWasSaved() throws {
        SessionStore.save(sample(), to: url)
        let session = Session(storeURL: url)
        XCTAssertEqual(session.resumable?.goal, "Learn about Sets")
        XCTAssertEqual(session.phase, .idle)

        session.resume()
        XCTAssertEqual(session.phase, .step(2))
        XCTAssertEqual(session.steps.count, 5)
        XCTAssertEqual(session.steps[2].text, "Step 3")
        XCTAssertEqual(session.goal, "Learn about Sets")
        XCTAssertEqual(session.mode, .learn)
        XCTAssertNil(session.resumable, "the offer goes away once taken")

        // Moving on is saved straight away, so a crash now would come back on step 4.
        session.next() // step 3 asks for a check, but with no AI in this test it simply moves on
        XCTAssertEqual(session.phase, .step(3))
        XCTAssertEqual(SessionStore.load(from: url)?.index, 3)
    }

    func testLeavingPartWayKeepsItAndFinishingClearsIt() throws {
        SessionStore.save(sample(index: 3), to: url)
        let session = Session(storeURL: url)
        session.resume()
        session.escape() // leave on step 4 of 5
        XCTAssertEqual(session.phase, .idle)
        XCTAssertEqual(session.resumable?.index, 3, "an unfinished session is offered again")

        session.resume()
        session.next() // to the last step
        session.next() // finish
        XCTAssertEqual(session.phase, .idle)
        XCTAssertNil(session.resumable)
        XCTAssertNil(SessionStore.load(from: url), "a finished session is not offered again")
    }

    func testStartFreshForgetsIt() {
        SessionStore.save(sample(), to: url)
        let session = Session(storeURL: url)
        session.discardSaved()
        XCTAssertNil(session.resumable)
        XCTAssertNil(SessionStore.load(from: url))
    }

    func testAPendingPracticeFileOfferComesBack() throws {
        SessionStore.save(sample(index: 0, starter: SavedSession.Starter(filename: "sets.js", content: "// TODO\n")), to: url)
        let session = Session(storeURL: url)
        session.resume()
        XCTAssertEqual(session.phase, .starter)
        XCTAssertEqual(session.starter?.filename, "sets.js")
    }

    func testReturnOnAnEmptyFieldResumes() {
        SessionStore.save(sample(), to: url)
        let session = Session(storeURL: url)
        session.start()
        XCTAssertEqual(session.phase, .step(2))
    }

    func testThrowawaySessionsNeverTouchTheDisk() {
        let session = Session()
        XCTAssertNil(session.resumable)
        session.discardSaved() // must not delete the real saved session
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}

final class HighlightBoxTests: XCTestCase {
    private let screen = CGSize(width: 1440, height: 900)

    func testBoxCoversTheTargetWithRoomAround() {
        let box = HighlightBox.frame(for: CGRect(x: 0.25, y: 0.5, width: 0.5, height: 0.02), in: screen)
        XCTAssertEqual(box, CGRect(x: 355, y: 445, width: 730, height: 28))
    }

    func testTinyTargetStillGetsAVisibleBox() {
        let box = HighlightBox.frame(for: CGRect(x: 0.5, y: 0.5, width: 0, height: 0), in: screen)
        XCTAssertGreaterThanOrEqual(box.width, 22)
        XCTAssertGreaterThanOrEqual(box.height, 22)
        XCTAssertEqual(box.midX, 720, accuracy: 0.01)
    }

    func testBoxStaysOnScreen() {
        let box = HighlightBox.frame(for: CGRect(x: 0.9, y: 0.95, width: 0.3, height: 0.2), in: screen)
        XCTAssertLessThanOrEqual(box.maxX, screen.width)
        XCTAssertLessThanOrEqual(box.maxY, screen.height)
    }

    func testBoxAtAnEdgeKeepsItsSmallestSizeAndStaysOnScreen() {
        let whole = CGRect(origin: .zero, size: screen)
        for rect in [CGRect(x: 0, y: 0, width: 0, height: 0), CGRect(x: 1, y: 1, width: 0, height: 0),
                     CGRect(x: 0, y: 0, width: 16.0 / 1440, height: 16.0 / 900),
                     CGRect(x: 1.2, y: 0.5, width: 0.05, height: 0.05)] {
            let box = HighlightBox.frame(for: rect, in: screen)
            XCTAssertGreaterThanOrEqual(box.width, 22, "\(rect)")
            XCTAssertGreaterThanOrEqual(box.height, 22, "\(rect)")
            XCTAssertTrue(whole.contains(box), "\(rect)")
        }
    }

    func testOverhangingBoxIsClippedNotMoved() {
        let box = HighlightBox.frame(for: CGRect(x: 0.9, y: 0.95, width: 0.3, height: 0.2), in: screen)
        XCTAssertEqual(box.minX, 0.9 * 1440 - 5, accuracy: 0.01)
    }

    func testTagSitsAboveTheBox() {
        let origin = HighlightBox.tagOrigin(box: CGRect(x: 300, y: 400, width: 500, height: 28),
                                            tag: CGSize(width: 120, height: 26), bounds: screen)
        XCTAssertEqual(origin, CGPoint(x: 300, y: 368))
    }

    func testTagGoesBelowWhenThereIsNoRoomAbove() {
        let origin = HighlightBox.tagOrigin(box: CGRect(x: 300, y: 10, width: 500, height: 28),
                                            tag: CGSize(width: 120, height: 26), bounds: screen)
        XCTAssertEqual(origin.y, 44)
    }

    func testTagIsPulledBackFromTheRightEdge() {
        let origin = HighlightBox.tagOrigin(box: CGRect(x: 1400, y: 400, width: 36, height: 28),
                                            tag: CGSize(width: 120, height: 26), bounds: screen)
        XCTAssertEqual(origin.x, 1314)
    }
}

final class OverlayBelongsTests: XCTestCase {
    private func belongs(_ front: String?, spotter: Bool = false, bar: Bool = false, only: Bool = true, known: Bool = true) -> Bool {
        Editor.overlayBelongs(onlyOverEditor: only, editorKnown: known, frontBundleID: front, spotterIsFront: spotter, barHasFocus: bar)
    }

    func testStaysOnEverywhereWhenTheEditorIsUnknown() {
        XCTAssertTrue(belongs("org.gnu.Emacs", known: false))
        XCTAssertTrue(belongs("com.brave.Browser", known: false))
        XCTAssertFalse(belongs("org.gnu.Emacs", known: true))
    }

    func testShowsOverEditorsAndTerminals() {
        XCTAssertTrue(belongs("com.microsoft.VSCode"))
        XCTAssertTrue(belongs("com.jetbrains.pycharm"))
        XCTAssertTrue(belongs("com.apple.Terminal"))
    }

    func testHidesOverOtherApps() {
        XCTAssertFalse(belongs("com.brave.Browser"))
        XCTAssertFalse(belongs("com.apple.finder"))
        XCTAssertFalse(belongs("com.jetbrains.toolbox"))
        XCTAssertFalse(belongs(nil))
    }

    func testShowsWhileInSpotter() {
        XCTAssertTrue(belongs("com.brave.Browser", spotter: true))
        XCTAssertTrue(belongs("com.brave.Browser", bar: true))
    }

    func testSettingOffShowsEverywhere() {
        XCTAssertTrue(belongs("com.brave.Browser", only: false))
    }
}

final class TokenSavingTests: XCTestCase {
    func testPlanReadsThePointFlagAndDefaultsToPointing() throws {
        let plan = try Planner.decodePlan(##"{"summary":"s","starter":{"needed":false,"filename":"","content":""},"steps":[{"text":"A Set holds each value once.","why":"","check":false,"point":false,"video":""},{"text":"Find line 3.","why":"","check":true,"video":""}]}"##)
        XCTAssertEqual(plan.steps.map(\.point), [false, true])
    }

    func testPlanSchemaAsksForPoint() {
        let steps = (Planner.planSchema["properties"] as? [String: Any])?["steps"] as? [String: Any]
        let item = steps?["items"] as? [String: Any]
        XCTAssertEqual(item?["required"] as? [String], ["text", "why", "check", "point", "video"])
        XCTAssertNotNil((item?["properties"] as? [String: Any])?["point"])
    }

    func testOldSavedStepsStillLoad() throws {
        let old = try JSONDecoder().decode(SavedSession.Step.self, from: Data(##"{"text":"t","why":"w","check":true,"video":""}"##.utf8))
        XCTAssertNil(old.point)
    }

    func testPointingModel() {
        XCTAssertEqual(Planner.pointingModel(provider: .claude, chosen: "claude-opus-5-5", lighter: false), "claude-opus-5-5")
        XCTAssertEqual(Planner.pointingModel(provider: .claude, chosen: "claude-opus-5-5", lighter: true), "claude-haiku-5-5")
        XCTAssertTrue(AIProvider.openai.models.contains { $0.id == Planner.pointingModel(provider: .openai, chosen: "x", lighter: true) })
        XCTAssertTrue(AIProvider.claude.models.contains { $0.id == Planner.pointingModel(provider: .claude, chosen: "x", lighter: true) })
    }

    func testUsageIsReadFromBothProviders() {
        let claude = UsageLog.parse(provider: .claude, data: Data(##"{"usage":{"input_tokens":100,"cache_read_input_tokens":20,"cache_creation_input_tokens":5,"output_tokens":40}}"##.utf8))
        XCTAssertEqual(claude?.input, 125)
        XCTAssertEqual(claude?.output, 40)
        let openai = UsageLog.parse(provider: .openai, data: Data(##"{"usage":{"input_tokens":300,"output_tokens":60,"output_tokens_details":{"reasoning_tokens":50}}}"##.utf8))
        XCTAssertEqual(openai?.input, 300)
        XCTAssertEqual(openai?.output, 60)
        XCTAssertNil(UsageLog.parse(provider: .claude, data: Data(##"{"error":{"message":"no"}}"##.utf8)))
    }

    @MainActor func testUsageLogAddsUpAndWritesLines() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("spotter-usage-\(UUID().uuidString).csv")
        defer { try? FileManager.default.removeItem(at: url) }
        let log = UsageLog(fileURL: url)
        log.record(kind: .pointing, model: "m", input: 2000, output: 50)
        log.record(kind: .pointing, model: "m", input: 1000, output: 25)
        log.record(kind: .plan, model: "m", input: 4000, output: 900)
        XCTAssertEqual(log.totals[.pointing], TokenUse(input: 3000, output: 75, calls: 2))
        XCTAssertEqual(log.total, TokenUse(input: 7000, output: 975, calls: 3))
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(lines.count, 4)
        XCTAssertTrue(lines[1].hasSuffix(",pointing,m,2000,50"))
    }
}

final class MascotClipTests: XCTestCase {
    func testALoopWrapsRound() {
        XCTAssertEqual(MascotAssets.frame(elapsed: 0, fps: 12, count: 30, loops: true), 0)
        XCTAssertEqual(MascotAssets.frame(elapsed: 1, fps: 12, count: 30, loops: true), 12)
        XCTAssertEqual(MascotAssets.frame(elapsed: 2.5, fps: 12, count: 30, loops: true), 0)
    }

    func testAPlayOnceClipStopsOnItsLastFrame() {
        XCTAssertEqual(MascotAssets.frame(elapsed: 1, fps: 12, count: 30, loops: false), 12)
        XCTAssertEqual(MascotAssets.frame(elapsed: 2.5, fps: 12, count: 30, loops: false), 29)
        XCTAssertEqual(MascotAssets.frame(elapsed: 600, fps: 12, count: 30, loops: false), 29)
        XCTAssertEqual(MascotAssets.frame(elapsed: -1, fps: 12, count: 30, loops: false), 0)
        XCTAssertEqual(MascotAssets.frame(elapsed: 1, fps: 12, count: 0, loops: false), 0)
    }

    /// The artwork in assets/Mascot is what the app ships: every clip the app plays must be there, whole.
    func testTheShippedArtworkIsComplete() throws {
        let assets = MascotAssets.shared
        try XCTSkipUnless(assets.isAvailable, "assets/Mascot is not next to the sources")
        for name in ["idle", "curl", "complete"] {
            XCTAssertFalse(assets.animations[name, default: []].isEmpty, name)
        }
        XCTAssertFalse(assets.playsOnce.contains("idle"))
        XCTAssertFalse(assets.playsOnce.contains("curl"))
        XCTAssertTrue(assets.playsOnce.contains("complete"))
        for still in ["rest", "hurray", "complete"] { XCTAssertNotNil(assets.stills[still], still) }
        let folder = try XCTUnwrap(MascotAssets.folder)
        let manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("manifest.json"))) as? [String: Any])
        for (name, entry) in try XCTUnwrap(manifest["animations"] as? [String: [String: Any]]) {
            XCTAssertEqual(assets.animations[name]?.count, entry["frames"] as? Int, "\(name): a frame is missing or unreadable")
        }
        // The victory clip is short enough that the mascot is not left standing about.
        XCTAssertLessThan(try XCTUnwrap(assets.duration(of: "complete")), 8)
        // A thumbs-up, once there is one, must finish inside the three seconds a right answer is celebrated.
        if let thumbsUp = assets.duration(of: "correct") {
            XCTAssertTrue(assets.playsOnce.contains("correct"))
            XCTAssertLessThan(thumbsUp + 0.35, 3)
        }
    }
}

final class MascotMoodTests: XCTestCase {
    private func mood(finished: Bool = false, celebrating: Bool = false, done: Bool = false, busy: Bool = false, inSession: Bool = false) -> MascotMood {
        MascotMood.current(finished: finished, celebrating: celebrating, thumbsUpDone: done, busy: busy, inSession: inSession)
    }

    func testEachStateGetsItsClip() {
        XCTAssertEqual(mood(), .resting)
        XCTAssertEqual(mood(inSession: true), .ready)
        XCTAssertEqual(mood(busy: true, inSession: true), .lifting)
        XCTAssertEqual(mood(busy: true), .lifting)
        XCTAssertEqual(mood(celebrating: true, inSession: true), .hurray)
    }

    func testAFinishedSessionWinsOverARightAnswer() {
        XCTAssertEqual(mood(finished: true, celebrating: true, busy: true, inSession: true), .dancing)
    }

    func testAfterTheThumbsUpTheMascotFollowsTheApp() {
        XCTAssertEqual(mood(celebrating: true, done: true, inSession: true), .ready)
        XCTAssertEqual(mood(celebrating: true, done: true, busy: true, inSession: true), .lifting)
    }
}
