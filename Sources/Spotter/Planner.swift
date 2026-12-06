import Foundation

/// Talks to Claude or ChatGPT with the user's API key: plans a session, and finds things on a screenshot.
/// Building requests and reading responses are pure functions so they can be tested without a network.
enum Planner {
    struct Failure: LocalizedError, Equatable {
        let message: String
        /// The HTTP status behind it, when the provider answered with an error.
        var status: Int? = nil
        var errorDescription: String? { message }
    }

    /// One coaching step: what to do, and a short reason or idea behind it.
    struct Step: Equatable {
        let text: String
        var why: String = ""
        /// False for steps that only explain or ask the learner to read or think: nothing to verify.
        var check: Bool = true
        /// What to search YouTube for, to find a short explanation of this step. Empty when none fits.
        var video: String = ""
        /// False when there is nothing on screen for this step, so Spotter doesn't take a screenshot for it.
        var point: Bool = true
    }

    /// A practice file the AI wrote for a learner who has no code yet.
    struct Starter: Equatable {
        let filename: String
        let content: String
    }

    struct Plan: Equatable {
        var summary: String = ""
        var starter: Starter?
        var steps: [Step]
    }

    /// Something to point at. The rectangle is in 0...1 of the screenshot, origin top-left.
    struct Target: Equatable {
        let rect: CGRect
        let label: String
    }

    /// A screenshot ready to send.
    struct Image: Equatable {
        let data: Data
        let mediaType: String
        let width: Int
        let height: Int
    }

    static let maxSteps = 8

    // MARK: Prompts

    static let instructions = """
    You are Spotter, a coding coach that sits beside a learner's editor. The learner tells you what \
    they want to work on. Plan a short session that leads them to do the work themselves. How many steps, \
    and how much you teach before asking them to do, depends on the mode (see Modes below).

    Each step has two parts. "text" is the action: one or two short sentences, concrete, doable in a few \
    minutes. "why" is one short sentence that teaches the idea behind it, in plain words a beginner can \
    follow (longer in learn mode, see Modes); leave it empty only when there is nothing to explain. \
    "point" is true when the step is about a particular place the learner can see on their screen: a line \
    or block of code to read or change, a file, a button, a menu, a setting, a panel or the terminal. It is \
    false for steps that only explain an idea or ask them to think, with nothing on screen to look at. \
    "check" is true only when the step asks the learner to write or change code, so there is something in \
    their file to verify; it is false for steps that only explain, or ask them to read, think or run \
    something. "video" is a short YouTube search query (four to eight words, naming the language and \
    the one idea this step is about, such as "JavaScript Set add method explained") that would find a \
    beginner-friendly video on it; leave it empty for steps with nothing worth watching. Put the steps in \
    the order the learner should do them, and make the last step a way to \
    check that the result works.

    Coach, don't solve: name the function, concept or idiom to reach for, but don't write out the \
    finished solution or whole blocks of code in the steps. Wrap code identifiers and short snippets in \
    single backticks. Use no other formatting and don't number the steps.

    Modes. The message has a "Mode:" line saying how much the learner already knows:
    - learn: this is new to them. TEACH before you ask. Use 7 to 12 steps. The first steps do nothing but \
    explain, one idea each: what the thing is in everyday words and what problem it solves, including what \
    the word itself means (for a `Set`, that it is a collection that holds each value only once); then each \
    piece of syntax they will need, one per step, saying what it does and how it is written. In this mode \
    you may show a one-line example of each new piece of syntax in backticks, with different names and \
    values than the exercise uses, and "why" should be a full plain-language explanation of two to four \
    sentences (at most about 500 characters), not a remark. \
    Only after that come small guided exercises that use exactly what was just explained, in the same order. \
    Never tell them to use something you have not explained in an earlier step. When you write a starter \
    file in this mode, begin it with a short finished example they can read and run, before the TODOs.
    - rebuild: they learned this before and have forgotten it. Use 6 to 10 steps. Start with one or two \
    steps that recap the key ideas and the syntax in a sentence each, then give exercises that go from very \
    easy to hard, and end with a small challenge that combines them.
    - practice: they know it and want repetition. Use 4 to 7 steps, explain little, and go straight to \
    exercises. If no mode is given, treat it as practice.
    The Mode line decides this, whatever words the goal uses: a goal that says "practice" in learn mode \
    still gets taught from the start.

    Starting from nothing: the learner may never have seen the code they want to practice, or may have \
    no code at all. Decide which. If the goal is a topic to learn (not a change to code they already \
    have), or a screenshot shows no relevant file open, set starter.needed to true and write a small \
    practice file for them: a short, runnable exercise in the fitting language, with brief comments \
    that explain what each part is for and clearly marked TODO lines where the learner will write the \
    code. Never include the answers to the TODOs. Give it a plain file name with the right extension. \
    Then make the first steps orient a newcomer (what this file is, how to run it) before the practice \
    itself. If the learner clearly has their own code for the goal, set starter.needed to false and \
    leave filename and content empty.

    Running the file: the message may include a "Practice subfolder" line. If you write a starter file it \
    is saved inside that subfolder, and the learner's terminal opens in the folder ABOVE it. So whenever \
    you say how to run the file, in a step or in a comment in the file, write the command with the \
    subfolder in front of the file name, for example `node <subfolder>/<file>` or `python3 <subfolder>/<file>`, \
    using the real names. Without that line, give the command with the file name alone. Give the file a \
    name with no spaces.

    Using the editor itself: the goal may be about the editor or its tools instead of code, such as how \
    to add, rename or delete a file or folder, open or change a setting, install an extension, open the \
    terminal, or run or debug a file. Teach these the same way, by having the learner do it. Make each \
    step ONE action on ONE control, and name that control the way it appears on screen together with \
    where it is, such as "Click the New File icon at the top of the Explorer sidebar" or "Click the gear \
    at the bottom-left and choose Settings". Spotter draws a highlight box around the control each step \
    names, so a step that needs two clicks becomes two steps: opening a menu is one step and choosing \
    from it is the next. Say what the action does and what the learner should see afterwards. Set check \
    to false for these steps and starter.needed to false unless the goal also needs a practice file. If a \
    step would delete or overwrite something, say so plainly and have them try it on a practice file, \
    never on their own work. In a coding session too, whenever a step needs a button, menu or panel \
    (creating the file, saving, opening the terminal, pressing Run), name that control and where it is.

    "summary" is one short sentence saying what the learner will be able to do by the end.

    A screenshot of the learner's screen may be attached. Use it only to understand what they have open \
    (the editor, file names, visible code) so the steps fit; refer to what you can actually see. Without \
    a screenshot you can't see their code or screen, so never claim to have read their files; refer to \
    things the way the learner named them.

    The message may end with a line naming the editor the learner is using. When it does, you may point \
    to that editor's real features where it helps (how to run, search, or open a terminal there), but \
    don't invent menus or shortcuts you aren't sure of. The editor line is context, not part of the goal.

    The message may also include a "Comment tags" line. The learner's editor colours any comment whose \
    text begins with one of those tags. When the line is present, write the starter file's comments with \
    them, following these rules exactly, because the editor only recognises this form:
    - Every tagged comment is ONE line, in the language's single-line comment (`#`, `//` or `--`), with \
    the tag straight after the comment marker and a space, then the text: `# ! ...`, `// ? ...`.
    - Only where the language has no single-line comment, use its block comment on one line with the tag \
    right after the opening marker: `/* ! ... */` in CSS, `<!-- ! ... -->` in HTML.
    - In an HTML file only `<!-- ... -->` comments are coloured. Put each tagged comment there as an HTML \
    comment on its own line directly above the element, `<script>` or `<style>` block it is about; keep \
    comments inside `<script>` and `<style>` plain.
    - Use each tag only for the meaning given, and mark every place the learner must write code with the \
    tag meant for that.
    - Leave ordinary explanations as plain single-line comments so the coloured ones stand out. A plain \
    comment must never begin with a tag, in any letter case: don't start one with the word "todo" (write \
    "A to-do list app", not "Todo list app"), nor with `!`, `?` or `*`. Don't write multi-line block \
    comments or docstrings whose lines begin with `*` or another tag.
    - Tags belong in the file's comments only, never in the steps.
    """

    static let pointingInstructions = """
    You help a coding coach point at things on a learner's screen. You get the learner's goal, the step \
    they are on, and a screenshot of their screen. Find the ONE place on the screenshot the learner \
    should look at or click to do this step: a button, toolbar icon, menu-bar item, menu entry, setting, \
    checkbox, text field, file or folder in the sidebar, tab, panel, the terminal, or the line or region \
    of code in the editor where they should read or type.

    When the step tells the learner to click, open, choose, press, add, create, rename, delete or change \
    something in the editor's own interface, the place is that control, not the code. Pick what they must \
    click FIRST from the screen as it is now: if the item is inside a menu or panel that is not open yet, \
    box the thing that opens it (the menu-bar item, the gear, the sidebar icon); if the menu or panel is \
    already open, box the entry inside it. Some controls only appear when the mouse is over an area, such \
    as the New File and New Folder icons in a sidebar header; if you can't see the control itself, box \
    the header or row where it appears and say so in the label, such as "Hover here for New File".

    Answer with the centre of that place and its size, in absolute pixel coordinates of the screenshot \
    (origin top-left, x to the right, y down). The box is drawn on the learner's screen as a highlight, so make it \
    fit the target: for a button, icon, tab or file, tight around it. For code, cover the whole line from \
    its first character to its last (not the line number or the empty space after it), or all of the \
    lines when the step is about several lines next to each other, such as a whole function. For a place \
    to type new code, cover the empty line or the TODO comment where it goes. "label" is two to \
    five words naming it, such as "Run button" or "has_allergy function".

    If the step is about thinking or reading with no specific place to point, or the place isn't visible \
    in the screenshot, set found to false and the numbers to 0. Never guess a location you can't see.
    """

    /// The goal, plus the editor and its comment tags on their own lines when known.
    static func userMessage(
        goal: String, editor: String?, commentTags: String? = nil, mode: Mode? = nil, subfolder: String? = nil
    ) -> String {
        var extras: [String] = []
        if let mode { extras.append(mode.promptLine) }
        if let subfolder, !subfolder.isEmpty { extras.append("Practice subfolder: \(subfolder)") }
        if let editor, !editor.isEmpty { extras.append("Editor: \(editor)") }
        if let commentTags, !commentTags.isEmpty { extras.append(commentTags) }
        return extras.isEmpty ? goal : "\(goal)\n\n" + extras.joined(separator: "\n")
    }

    static func pointingMessage(goal: String, step: String, editor: String?, image: Image) -> String {
        var lines = [
            "The screenshot is \(image.width)x\(image.height) pixels.",
            "Goal: \(goal)",
            "Current step: \(step)",
        ]
        if let editor, !editor.isEmpty { lines.append("Editor: \(editor)") }
        lines.append("Where on the screenshot should the learner look or click for this step?")
        return lines.joined(separator: "\n")
    }

    // MARK: Schemas (both providers are held to these)

    /// Every property is required and there are no numeric limits, which is what both providers accept.
    static let planSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "summary": ["type": "string"],
            "starter": [
                "type": "object",
                "properties": [
                    "needed": ["type": "boolean"],
                    "filename": ["type": "string"],
                    "content": ["type": "string"],
                ],
                "required": ["needed", "filename", "content"],
                "additionalProperties": false,
            ],
            "steps": [
                "type": "array",
                "items": [
                    "type": "object",
                    "properties": [
                        "text": ["type": "string"],
                        "why": ["type": "string"],
                        "check": ["type": "boolean"],
                        "point": ["type": "boolean"],
                        "video": ["type": "string"],
                    ],
                    "required": ["text", "why", "check", "point", "video"],
                    "additionalProperties": false,
                ],
            ],
        ],
        "required": ["summary", "starter", "steps"],
        "additionalProperties": false,
    ]

    static let targetSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "found": ["type": "boolean"],
            "x": ["type": "integer", "description": "Target centre x in pixels of the screenshot, origin top-left. 0 if not found."],
            "y": ["type": "integer", "description": "Target centre y in pixels. 0 if not found."],
            "width": ["type": "integer", "description": "Target width in pixels. 0 if not found."],
            "height": ["type": "integer", "description": "Target height in pixels. 0 if not found."],
            "label": ["type": "string", "description": "Two to five words naming the target."],
        ],
        "required": ["found", "x", "y", "width", "height", "label"],
        "additionalProperties": false,
    ]

    // MARK: Requests

    static func planRequest(
        provider: AIProvider, model: String, key: String, goal: String, editor: String? = nil,
        commentTags: String? = nil, mode: Mode? = nil, subfolder: String? = nil, image: Image? = nil
    ) throws -> URLRequest {
        try request(
            provider: provider, model: model, key: key, system: instructions,
            text: userMessage(goal: goal, editor: editor, commentTags: commentTags, mode: mode, subfolder: subfolder),
            image: image,
            schemaName: "session_plan", schema: planSchema, claudeMaxTokens: 16000, openAIMaxTokens: 25000)
    }

    static func pointingRequest(
        provider: AIProvider, model: String, key: String, goal: String, step: String, editor: String?, image: Image
    ) throws -> URLRequest {
        try request(
            provider: provider, model: model, key: key, system: pointingInstructions,
            text: pointingMessage(goal: goal, step: step, editor: editor, image: image), image: image,
            schemaName: "screen_target", schema: targetSchema, claudeMaxTokens: 8000, openAIMaxTokens: 12000)
    }

    private static func request(
        provider: AIProvider, model: String, key: String, system: String, text: String, image: Image?,
        schemaName: String, schema: [String: Any], claudeMaxTokens: Int, openAIMaxTokens: Int
    ) throws -> URLRequest {
        var request: URLRequest
        let body: [String: Any]

        switch provider {
        case .claude:
            request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue(anthropicVersion, forHTTPHeaderField: "anthropic-version")
            // With an image, the words go first: saying what to look for before the screenshot helps accuracy.
            let content: Any = image.map { image in
                [
                    ["type": "text", "text": text],
                    ["type": "image", "source": [
                        "type": "base64", "media_type": image.mediaType, "data": image.data.base64EncodedString(),
                    ]],
                ] as [[String: Any]]
            } ?? text
            var payload: [String: Any] = [
                "model": model,
                "max_tokens": claudeMaxTokens,
                "system": system,
                "messages": [["role": "user", "content": content]],
                "output_config": [
                    // These are short answers and the learner is waiting.
                    "effort": "low",
                    "format": ["type": "json_schema", "schema": schema],
                ],
            ]
            if claudeModelsWithFallback.contains(model) {
                // If a safety check declines the request, let the API retry on its fallback model.
                request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
                payload["fallbacks"] = "default"
            }
            body = payload

        case .openai:
            request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            let input: Any = image.map { image in
                [[
                    "role": "user",
                    "content": [
                        ["type": "input_text", "text": text],
                        // "original" keeps the pixels as sent, so returned coordinates line up.
                        ["type": "input_image", "detail": "original",
                         "image_url": "data:\(image.mediaType);base64,\(image.data.base64EncodedString())"],
                    ],
                ]] as [[String: Any]]
            } ?? text
            body = [
                "model": model,
                "instructions": system,
                "input": input,
                // The cap covers hidden reasoning as well as the reply, so it needs headroom.
                "max_output_tokens": openAIMaxTokens,
                "reasoning": ["effort": "low"],
                // Don't keep the learner's goal or screen on OpenAI's servers after answering.
                "store": false,
                "text": [
                    "format": ["type": "json_schema", "name": schemaName, "strict": true, "schema": schema],
                ],
            ]
        }

        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// A free request that only checks the key is accepted.
    static func verifyRequest(provider: AIProvider, key: String) -> URLRequest {
        var request: URLRequest
        switch provider {
        case .claude:
            request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models?limit=1")!)
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue(anthropicVersion, forHTTPHeaderField: "anthropic-version")
        case .openai:
            request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        request.httpMethod = "GET"
        return request
    }

    private static let anthropicVersion = "2026-10-21"
    private static let claudeModelsWithFallback: Set<String> = [
        "claude-fable-5-2", "claude-opus-5-5", "claude-sonnet-5-5",
    ]

    // MARK: Screenshot sizing

    /// The largest image a model looks at without shrinking it: (long edge in pixels, visual tokens).
    /// Sending exactly that size means the coordinates it returns match the image we sent.
    static func imageLimits(provider: AIProvider, model: String) -> (edge: Int, tokens: Int) {
        // Claude's smallest current model is not documented as high-resolution, so it gets the standard size.
        provider == .claude && model.contains("haiku") ? (1568, 1568) : (2576, 4784)
    }

    private static func fits(_ w: Int, _ h: Int, _ maxEdge: Int, _ maxTokens: Int) -> Bool {
        let cw = (w + 27) / 28, ch = (h + 27) / 28
        return cw * 28 <= maxEdge && ch * 28 <= maxEdge && cw * ch <= maxTokens
    }

    /// Anthropic's documented resize rule: the largest size with the same shape that meets both limits.
    static func fittedSize(width w: Int, height h: Int, maxEdge: Int, maxTokens: Int) -> (width: Int, height: Int) {
        guard w > 0, h > 0 else { return (max(w, 1), max(h, 1)) }
        if fits(w, h, maxEdge, maxTokens) { return (w, h) }
        if h > w {
            let flipped = fittedSize(width: h, height: w, maxEdge: maxEdge, maxTokens: maxTokens)
            return (flipped.height, flipped.width)
        }
        let ratio = Double(w) / Double(h)
        func short(_ long: Int) -> Int { max(Int((Double(long) / ratio).rounded(.toNearestOrEven)), 1) }
        var low = 1, high = w
        while low + 1 < high {
            let mid = (low + high) / 2
            if fits(mid, short(mid), maxEdge, maxTokens) { low = mid } else { high = mid }
        }
        return (low, short(low))
    }

    // MARK: Responses

    struct Reply: Equatable {
        let text: String
        /// The provider stopped early, so the text may be incomplete.
        let truncated: Bool
    }

    /// Pulls the model's text out of a response, or throws a plain-language failure.
    static func reply(provider: AIProvider, status: Int, data: Data) throws -> Reply {
        guard status == 200 else { throw failure(provider: provider, status: status, data: data) }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure(message: "\(provider.title) sent a reply Spotter couldn’t read.")
        }
        switch provider {
        case .claude:
            let stop = root["stop_reason"] as? String
            if stop == "refusal" { throw Failure(message: "Claude declined that request. Try wording the goal differently.") }
            let blocks = root["content"] as? [[String: Any]] ?? []
            let text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
            return Reply(text: text, truncated: stop == "max_tokens")

        case .openai:
            let output = root["output"] as? [[String: Any]] ?? []
            let parts = output
                .filter { $0["type"] as? String == "message" }
                .flatMap { $0["content"] as? [[String: Any]] ?? [] }
            if parts.contains(where: { $0["type"] as? String == "refusal" }) {
                throw Failure(message: "ChatGPT declined that request. Try wording the goal differently.")
            }
            let text = parts.filter { $0["type"] as? String == "output_text" }.compactMap { $0["text"] as? String }.joined()
            return Reply(text: text, truncated: root["status"] as? String == "incomplete")
        }
    }

    static func plan(provider: AIProvider, status: Int, data: Data, maxSteps: Int = Planner.maxSteps) throws -> Plan {
        let reply = try reply(provider: provider, status: status, data: data)
        guard let plan = try? decodePlan(reply.text, maxSteps: maxSteps) else {
            throw Failure(message: reply.truncated
                ? "\(provider.title)’s reply was cut off. Try again."
                : "\(provider.title) didn’t return any steps. Try again.")
        }
        guard !plan.steps.isEmpty else { throw Failure(message: "\(provider.title) didn’t return any steps. Try again.") }
        return plan
    }

    private struct RawPlan: Decodable {
        struct RawStarter: Decodable { let needed: Bool; let filename: String; let content: String }
        struct RawStep: Decodable { let text: String; let why: String?; let check: Bool?; let point: Bool?; let video: String? }
        let summary: String?
        let starter: RawStarter?
        let steps: [RawStep]
    }

    /// Trims text to a limit without stopping mid-sentence: cuts at the last sentence end that fits, or
    /// failing that the last word, and marks the cut.
    static func clipped(_ text: String?, _ limit: Int) -> String {
        let trimmed = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > limit else { return trimmed }
        let head = String(trimmed.prefix(limit))
        var cut = head
        if let end = head.lastIndex(where: { ".!?".contains($0) }), head.distance(from: head.startIndex, to: end) > limit / 2 {
            cut = String(head[...end])
        } else if let space = head.lastIndex(of: " ") {
            cut = String(head[..<space]) + "…"
        }
        // An odd number of backticks would style the rest of the line as code.
        if cut.filter({ $0 == "`" }).count % 2 == 1, let tick = cut.lastIndex(of: "`") {
            cut = String(cut[..<tick]).trimmingCharacters(in: .whitespaces) + "…"
        }
        return cut
    }

    static func decodePlan(_ text: String, maxSteps: Int = Planner.maxSteps) throws -> Plan {
        let raw = try JSONDecoder().decode(RawPlan.self, from: Data(text.utf8))
        func clean(_ s: String?, _ limit: Int) -> String { clipped(s, limit) }
        let steps = raw.steps
            // Safety nets only: the prompt asks for far less. A missing "check" or "point" means do it.
            .map {
                Step(text: clean($0.text, 800), why: clean($0.why, 700), check: $0.check ?? true,
                     video: clean($0.video, 120), point: $0.point ?? true)
            }
            .filter { !$0.text.isEmpty }
            .prefix(max(maxSteps, 1))
        var starter: Starter?
        if let s = raw.starter, s.needed {
            let name = s.filename.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty, !s.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                starter = Starter(filename: name, content: s.content)
            }
        }
        return Plan(summary: clean(raw.summary, 200), starter: starter, steps: Array(steps))
    }

    private struct RawTarget: Decodable {
        let found: Bool
        let x: Double
        let y: Double
        let width: Double
        let height: Double
        let label: String
    }

    /// Reads a pointing answer. Returns nil when the model found nothing to point at.
    static func target(provider: AIProvider, status: Int, data: Data, image: Image) throws -> Target? {
        let reply = try reply(provider: provider, status: status, data: data)
        guard let raw = try? JSONDecoder().decode(RawTarget.self, from: Data(reply.text.utf8)) else {
            throw Failure(message: "\(provider.title) sent a reply Spotter couldn’t read.")
        }
        return target(found: raw.found, x: raw.x, y: raw.y, width: raw.width, height: raw.height,
                      label: raw.label, imageWidth: image.width, imageHeight: image.height)
    }

    /// Turns a centre-and-size box in image pixels into a 0...1 rectangle, kept inside the image.
    static func target(
        found: Bool, x: Double, y: Double, width: Double, height: Double, label: String,
        imageWidth: Int, imageHeight: Int
    ) -> Target? {
        let w = Double(imageWidth), h = Double(imageHeight)
        guard found, w > 0, h > 0, x >= 0, y >= 0, x <= w, y <= h else { return nil }
        // A tiny or missing size still deserves a visible box.
        let boxW = min(max(width, 16), w), boxH = min(max(height, 16), h)
        let minX = min(max(x - boxW / 2, 0), w - boxW), minY = min(max(y - boxH / 2, 0), h - boxH)
        let rect = CGRect(x: minX / w, y: minY / h, width: boxW / w, height: boxH / h)
        // A box covering most of the screen points at nothing in particular.
        guard rect.width * rect.height < 0.6 else { return nil }
        return Target(rect: rect, label: String(label.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60)))
    }

    // MARK: Checking the learner's work

    /// What the AI made of the learner's work on one step.
    struct Verdict: Equatable {
        let passed: Bool
        let feedback: String
    }

    static let checkInstructions = """
    You are Spotter, a coding coach, checking a learner's work on ONE step of a practice session. You get \
    their goal, the step they say they have finished, their practice file or files as last SAVED to disk, \
    and sometimes a screenshot of their screen, which may show the editor and the terminal output. The \
    learner may have typed changes they have not saved yet; if a screenshot shows newer code in the editor \
    than the saved file, trust the screenshot.

    Decide whether THIS step has been done correctly. Judge only this step: work for later steps is \
    expected to be unfinished, so TODOs further down are not a problem. If the step asks them to read, think \
    about or run something and you can see nothing that contradicts it, pass it. Fail it only when you can \
    see that the code this step asks for is missing, in the wrong place, or wrong.

    "feedback" is one or two short sentences spoken to the learner. If it passed, say specifically what \
    they got right. If not, say what is missing or wrong and nudge them toward it without writing the \
    answer. Wrap code identifiers in single backticks and use no other formatting.
    """

    static let verdictSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "passed": ["type": "boolean"],
            "feedback": ["type": "string"],
        ],
        "required": ["passed", "feedback"],
        "additionalProperties": false,
    ]

    static func checkMessage(goal: String, step: String, editor: String?, files: [(name: String, content: String)]) -> String {
        var lines = ["Goal: \(goal)", "Step the learner says they have finished: \(step)"]
        if let editor, !editor.isEmpty { lines.append("Editor: \(editor)") }
        if files.isEmpty {
            lines.append("No practice file is available; judge from the screenshot.")
        } else {
            lines.append("Files as last saved to disk:")
            for file in files {
                lines.append("\n----- \(file.name) -----\n\(file.content)\n----- end of \(file.name) -----")
            }
        }
        return lines.joined(separator: "\n")
    }

    static func checkRequest(
        provider: AIProvider, model: String, key: String, goal: String, step: String, editor: String?,
        files: [(name: String, content: String)], image: Image?
    ) throws -> URLRequest {
        try request(
            provider: provider, model: model, key: key, system: checkInstructions,
            text: checkMessage(goal: goal, step: step, editor: editor, files: files), image: image,
            schemaName: "step_check", schema: verdictSchema, claudeMaxTokens: 8000, openAIMaxTokens: 12000)
    }

    private struct RawVerdict: Decodable { let passed: Bool; let feedback: String }

    static func verdict(provider: AIProvider, status: Int, data: Data) throws -> Verdict {
        let reply = try reply(provider: provider, status: status, data: data)
        guard let raw = try? JSONDecoder().decode(RawVerdict.self, from: Data(reply.text.utf8)) else {
            throw Failure(message: "\(provider.title) sent a reply Spotter couldn’t read.")
        }
        return Verdict(passed: raw.passed,
                       feedback: String(raw.feedback.trimmingCharacters(in: .whitespacesAndNewlines).prefix(400)))
    }

    static func check(
        provider: AIProvider, model: String, key: String, goal: String, step: String, editor: String?,
        files: [(name: String, content: String)], image: Image?
    ) async throws -> Verdict {
        let (status, data) = try await send(try checkRequest(
            provider: provider, model: model, key: key, goal: goal, step: step, editor: editor, files: files, image: image), .check, provider: provider, model: model)
        return try verdict(provider: provider, status: status, data: data)
    }

    // MARK: Choosing a video

    /// The video the AI chose and the second it should start at.
    struct VideoPick: Equatable {
        let id: String
        let start: Int
        let reason: String
    }

    static let videoInstructions = """
    You are Spotter, a coding coach. The learner is on one step of a practice session and wants to watch a \
    short explanation of it. You get their goal, the step, and a few candidate YouTube videos: for each, its \
    id, title, channel and length, then its chapters as "m:ss # Title" lines and a transcript as "m:ss text" \
    lines (some videos have no transcript).

    Choose the ONE video that best explains this step to a beginner, and the moment where that explanation \
    begins. Prefer a video whose transcript actually covers the step over one that only has a promising \
    title. "start_seconds" is the time, in whole seconds from the start of the video, of the line or \
    chapter where the relevant explanation starts; use 0 when the whole video is about it or there is no \
    transcript to go by. "video_id" must be exactly one of the ids given. "reason" is one short sentence \
    telling the learner what they will see there.
    """

    static let videoSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "video_id": ["type": "string"],
            "start_seconds": ["type": "integer"],
            "reason": ["type": "string"],
        ],
        "required": ["video_id", "start_seconds", "reason"],
        "additionalProperties": false,
    ]

    static func videoRequest(
        provider: AIProvider, model: String, key: String, goal: String, step: String, candidates: String
    ) throws -> URLRequest {
        try request(
            provider: provider, model: model, key: key, system: videoInstructions,
            text: "Goal: \(goal)\nStep: \(step)\n\nCandidate videos:\n\(candidates)", image: nil,
            schemaName: "video_pick", schema: videoSchema, claudeMaxTokens: 8000, openAIMaxTokens: 12000)
    }

    private struct RawPick: Decodable { let video_id: String; let start_seconds: Double; let reason: String }

    static func videoPick(provider: AIProvider, status: Int, data: Data) throws -> VideoPick {
        let reply = try reply(provider: provider, status: status, data: data)
        guard let raw = try? JSONDecoder().decode(RawPick.self, from: Data(reply.text.utf8)) else {
            throw Failure(message: "\(provider.title) sent a reply Spotter couldn’t read.")
        }
        // Clamp before converting: a wild number from the model must not be able to crash the app.
        let seconds = raw.start_seconds.isFinite ? min(max(raw.start_seconds, 0), 86_400) : 0
        return VideoPick(id: raw.video_id.trimmingCharacters(in: .whitespaces), start: Int(seconds),
                         reason: String(raw.reason.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)))
    }

    static func pickVideo(
        provider: AIProvider, model: String, key: String, goal: String, step: String, candidates: String
    ) async throws -> VideoPick {
        let (status, data) = try await send(try videoRequest(
            provider: provider, model: model, key: key, goal: goal, step: step, candidates: candidates), .video, provider: provider, model: model)
        return try videoPick(provider: provider, status: status, data: data)
    }

    /// Turns an error response into one plain sentence. Both providers use `{"error": {"message": …}}`.
    static func failure(provider: AIProvider, status: Int, data: Data) -> Failure {
        let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let error = root?["error"] as? [String: Any]
        let detail = (error?["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let codes: Set<String> = [
            error?["code"] as? String,
            error?["type"] as? String,
            (error?["details"] as? [String: Any])?["error_code"] as? String,
        ].reduce(into: []) { if let value = $1 { $0.insert(value) } }
        let lowered = (detail ?? "").lowercased()

        // These 429s don't clear by waiting a moment, so they must not read as rate limiting.
        let outOfCredit = !codes.isDisjoint(with: ["insufficient_quota", "credit_balance_exhausted"])
            || lowered.contains("quota") || lowered.contains("billing") || lowered.contains("credit balance")
        let spendLimit = !codes.isDisjoint(with: [
            "enforced_spend_limit_reached", "organization_spend_limit_exceeded", "project_spend_limit_exceeded",
            "api_key_spend_limit_exceeded", "organization_usage_limit_exceeded",
        ]) || lowered.contains("usage limits") || lowered.contains("spend limit")

        let message: String
        switch status {
        case 401:
            message = "\(provider.company) didn’t accept the API key. Check it in Settings."
        case 402:
            message = "Your \(provider.company) account is out of credit. Add credit, then try again."
        case 403:
            message = "This API key isn’t allowed to do that. Check its permissions with \(provider.company)."
        case 404:
            message = "\(provider.company) doesn’t recognise the chosen model. Pick another in Settings."
        case 429 where spendLimit:
            message = "Your \(provider.company) account has reached its spending limit. Check the limits in your \(provider.company) account."
        case 429 where outOfCredit:
            message = "Your \(provider.company) account is out of credit. Add credit, then try again."
        case 429:
            message = "\(provider.company) is rate-limiting this key. Wait a moment and try again."
        case 400 where outOfCredit:
            message = "Your \(provider.company) account is out of credit. Add credit, then try again."
        case 500...:
            message = "\(provider.company) is having trouble right now. Try again in a moment."
        default:
            let trimmed = detail.map { String($0.prefix(180)) }
            message = trimmed.map { "\(provider.company) said: \($0)" } ?? "\(provider.company) returned an error (\(status))."
        }
        return Failure(message: message, status: status)
    }

    static func describe(_ error: Error) -> String {
        if let failure = error as? Failure { return failure.message }
        if let url = error as? URLError {
            switch url.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                return "You appear to be offline. Check your connection and try again."
            case .timedOut:
                return "The request took too long. Try again."
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return "Couldn’t reach the AI service. Check your connection and try again."
            default:
                return "Network problem: \(url.localizedDescription)"
            }
        }
        return error.localizedDescription
    }

    // MARK: Network

    /// No cache and no cookies: requests carry an API key.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 90
        config.timeoutIntervalForResource = 120
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpCookieStorage = nil
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    /// Sends a request. When it is one of the paid calls, what it used is added to the usage log.
    private static func send(_ request: URLRequest, _ kind: UsageLog.Kind? = nil, provider: AIProvider? = nil, model: String = "") async throws -> (Int, Data) {
        let (data, response) = try await session.data(for: request)
        if let kind, let provider, let use = UsageLog.parse(provider: provider, data: data) {
            await UsageLog.shared.record(kind: kind, model: use.model ?? model, input: use.input, output: use.output)
        }
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    /// The model that looks at the screen to point: the learner's own, or the provider's lightest one when
    /// they chose the lighter option (a much cheaper call that may be less exact on small targets).
    static func pointingModel(provider: AIProvider, chosen: String, lighter: Bool) -> String {
        guard lighter else { return chosen }
        switch provider {
        case .claude: return "claude-haiku-5-5"
        case .openai: return "gpt-6-luna"
        }
    }

    static func plan(
        provider: AIProvider, model: String, key: String, goal: String, editor: String? = nil,
        commentTags: String? = nil, mode: Mode? = nil, subfolder: String? = nil, image: Image? = nil
    ) async throws -> Plan {
        let (status, data) = try await send(try planRequest(
            provider: provider, model: model, key: key, goal: goal, editor: editor, commentTags: commentTags,
            mode: mode, subfolder: subfolder, image: image), .plan, provider: provider, model: model)
        return try plan(provider: provider, status: status, data: data, maxSteps: mode?.maxSteps ?? maxSteps)
    }

    static func locate(
        provider: AIProvider, model: String, key: String, goal: String, step: String, editor: String?, image: Image
    ) async throws -> Target? {
        let (status, data) = try await send(try pointingRequest(
            provider: provider, model: model, key: key, goal: goal, step: step, editor: editor, image: image), .pointing, provider: provider, model: model)
        return try target(provider: provider, status: status, data: data, image: image)
    }

    static func verify(provider: AIProvider, key: String) async throws {
        let (status, data) = try await send(verifyRequest(provider: provider, key: key))
        guard status == 200 else { throw failure(provider: provider, status: status, data: data) }
    }
}

extension AIModel {
    static let claude = [
        AIModel(id: "claude-opus-5-5", label: "Claude Opus 5.5"),
        AIModel(id: "claude-sonnet-5-5", label: "Claude Sonnet 5.5"),
        AIModel(id: "claude-haiku-5-5", label: "Claude Haiku 5.5"),
        AIModel(id: "claude-fable-5-2", label: "Claude Fable 5.2"),
    ]

    static let openai = [
        AIModel(id: "gpt-6.2-astra", label: "GPT-6.2 Astra"),
        AIModel(id: "gpt-6.2-sol", label: "GPT-6.2 Sol"),
        AIModel(id: "gpt-6.1-terra", label: "GPT-6.1 Terra"),
        AIModel(id: "gpt-6-luna", label: "GPT-6 Luna"),
    ]
}
