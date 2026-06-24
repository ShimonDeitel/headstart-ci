import Foundation

// MARK: - Configuration

/// DIRECT mode: the app talks to OpenRouter's chat-completions API itself (no Worker proxy). The key
/// is embedded in the app (owner-approved, free key). Only a compact, de-identified JSON snapshot of
/// the week is ever sent — never raw calendar contents beyond title/time. The model is instructed to
/// return ONLY a JSON object matching the existing decoder's shape.
enum AIConfig {
    /// OpenRouter chat-completions endpoint.
    static let endpoint = URL(string: "https://openrouter.ai/api/v1/chat/completions")!

    /// Embedded OpenRouter key (owner-approved, free key).
    static let apiKey = "__OPENROUTER_KEY__"

    /// Model used for synthesis and patterns.
    static let model = "openai/gpt-4o-mini"

    static let synthesizeMaxTokens = 1200
    static let patternsMaxTokens = 900
    static let temperature = 0.2

    /// The anchor "today" date the model reasons against, so "this week" is always correct even
    /// though the model has no real clock. Built in the app from the snapshot's generated date.
    static let defaultToday = "2026-06-24"

    /// Network timeout so a stalled call can never hang the UI forever.
    static let timeout: TimeInterval = 30

    /// Per-user, app-side daily cap on AI calls. Successful calls count against it.
    static let dailyCallLimit = 25
}

// MARK: - Daily rate limit (per-user, app-side)

/// Simple UserDefaults daily cap on AI calls, keyed by yyyy-MM-dd. Successful calls increment it.
/// When the cap is exceeded the client throws `.rateLimited` before any network call is made.
enum AIRateLimiter {
    private static let countKey = "headstart.ai.daily.count"
    private static let dayKey = "headstart.ai.daily.day"

    private static var today: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    /// Reset the counter when the day rolls over.
    private static func rollIfNeeded(_ d: UserDefaults) {
        if d.string(forKey: dayKey) != today {
            d.set(today, forKey: dayKey)
            d.set(0, forKey: countKey)
        }
    }

    /// Current number of AI calls used today.
    static func usedToday(_ d: UserDefaults = .standard) -> Int {
        rollIfNeeded(d)
        return d.integer(forKey: countKey)
    }

    /// True if another AI call is allowed today.
    static func canCall(_ d: UserDefaults = .standard) -> Bool {
        usedToday(d) < AIConfig.dailyCallLimit
    }

    /// Record a successful AI call against today's quota.
    static func recordCall(_ d: UserDefaults = .standard) {
        rollIfNeeded(d)
        d.set(d.integer(forKey: countKey) + 1, forKey: countKey)
    }
}

// MARK: - Snapshot (what we SEND — kept minimal)

struct SnapshotEvent: Codable {
    var title: String
    var day: String          // ISO yyyy-MM-dd
    var start: String        // HH:mm
    var end: String          // HH:mm
    var durationMin: Int
}

struct SnapshotBill: Codable {
    var name: String
    var amount: Double
    var currency: String
    var due: String          // ISO yyyy-MM-dd
    var cadence: String
}

struct SnapshotDeadline: Codable {
    var title: String
    var due: String          // ISO yyyy-MM-dd
    var source: String
}

struct SnapshotPayday: Codable {
    var label: String
    var date: String         // ISO yyyy-MM-dd
}

/// The compact week snapshot sent to the foresight analyst.
struct WeekSnapshotPayload: Codable {
    var generatedAt: String
    var tone: String
    var events: [SnapshotEvent]
    var bills: [SnapshotBill]
    var deadlines: [SnapshotDeadline]
    var paydays: [SnapshotPayday]

    /// Stable-ish hash so we can tell whether the week materially changed.
    var hash: String {
        let data = (try? JSONEncoder().encode(self)) ?? Data()
        return String(data.hashValue, radix: 16)
    }
}

// MARK: - Wire types (what the Worker returns)

struct WireWarning: Codable {
    var category: String = ""
    var severity: String = ""
    var headline: String = ""
    var explanation: String = ""
    var suggestedFix: String = ""
    var relatedDates: [String] = []
    var sourceTag: String = ""

    enum CodingKeys: String, CodingKey {
        case category, severity, headline, explanation
        case suggestedFix, fix
        case relatedDates, dates
        case sourceTag, source
        case what, why, day
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        category = (try? c.decode(String.self, forKey: .category)) ?? ""
        severity = (try? c.decode(String.self, forKey: .severity)) ?? "medium"
        // Tolerate the spec's {day, what, why} shape as well as the richer one.
        headline = (try? c.decode(String.self, forKey: .headline))
            ?? (try? c.decode(String.self, forKey: .what)) ?? ""
        explanation = (try? c.decode(String.self, forKey: .explanation))
            ?? (try? c.decode(String.self, forKey: .why)) ?? ""
        suggestedFix = (try? c.decode(String.self, forKey: .suggestedFix))
            ?? (try? c.decode(String.self, forKey: .fix)) ?? ""
        relatedDates = (try? c.decode([String].self, forKey: .relatedDates))
            ?? (try? c.decode([String].self, forKey: .dates))
            ?? ((try? c.decode(String.self, forKey: .day)).map { [$0] } ?? [])
        sourceTag = (try? c.decode(String.self, forKey: .sourceTag))
            ?? (try? c.decode(String.self, forKey: .source)) ?? "cross"
    }

    init(category: String, severity: String, headline: String, explanation: String,
         suggestedFix: String, relatedDates: [String], sourceTag: String) {
        self.category = category; self.severity = severity; self.headline = headline
        self.explanation = explanation; self.suggestedFix = suggestedFix
        self.relatedDates = relatedDates; self.sourceTag = sourceTag
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(category, forKey: .category)
        try c.encode(severity, forKey: .severity)
        try c.encode(headline, forKey: .headline)
        try c.encode(explanation, forKey: .explanation)
        try c.encode(suggestedFix, forKey: .suggestedFix)
        try c.encode(relatedDates, forKey: .relatedDates)
        try c.encode(sourceTag, forKey: .sourceTag)
    }
}

struct SynthesisResult: Codable {
    var risks: [WireWarning] = []
    var suggestions: [String] = []

    enum CodingKeys: String, CodingKey { case risks, warnings, suggestions }

    init(risks: [WireWarning] = [], suggestions: [String] = []) {
        self.risks = risks; self.suggestions = suggestions
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        risks = (try? c.decode([WireWarning].self, forKey: .risks))
            ?? (try? c.decode([WireWarning].self, forKey: .warnings)) ?? []
        suggestions = (try? c.decode([String].self, forKey: .suggestions)) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(risks, forKey: .risks)
        try c.encode(suggestions, forKey: .suggestions)
    }
}

struct WirePattern: Codable {
    var title: String = ""
    var body: String = ""
}

struct PatternsResult: Codable {
    var patterns: [WirePattern] = []
}

// MARK: - Errors

enum AIError: Error, LocalizedError {
    case badResponse
    case http(Int)
    case decoding
    case rateLimited

    var errorDescription: String? {
        switch self {
        case .badResponse: return "No response from the foresight service."
        case .http(let code): return "Service returned \(code)."
        case .decoding: return "Couldn't read the foresight result."
        case .rateLimited: return "Daily AI limit reached — resets tomorrow."
        }
    }
}

// MARK: - OpenRouter wire envelope

private struct ChatMessage: Encodable {
    let role: String
    let content: String
}

private struct ChatRequest: Encodable {
    struct ResponseFormat: Encodable { let type: String }
    let model: String
    let messages: [ChatMessage]
    let response_format: ResponseFormat
    let max_tokens: Int
    let temperature: Double
}

private struct ChatResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable { let content: String? }
        let message: Message?
    }
    let choices: [Choice]
}

// MARK: - Client

/// Calls OpenRouter DIRECTLY with the embedded key, builds the prompt IN THE APP from the compact
/// week snapshot, and decodes the model's JSON into the existing wire types. Every failure path
/// throws a typed error so AppModel can fall back to the deterministic ForesightEngine and never go
/// blank.
final class AIClient {
    static let shared = AIClient()

    private let session: URLSession

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let cfg = URLSessionConfiguration.default
            cfg.timeoutIntervalForRequest = AIConfig.timeout
            cfg.timeoutIntervalForResource = AIConfig.timeout
            self.session = URLSession(configuration: cfg)
        }
    }

    /// The one daily SYNTHESIZE call: the compact week snapshot in → ranked {risks, suggestions} out.
    /// Builds the system + user prompt in the app, calls OpenRouter, decodes `choices[0].message.content`.
    func synthesize(_ snapshot: WeekSnapshotPayload) async throws -> SynthesisResult {
        guard AIRateLimiter.canCall() else { throw AIError.rateLimited }

        let today = Self.todayString(from: snapshot)
        let system = Self.synthesizeSystemPrompt(today: today, tone: snapshot.tone)
        let user = Self.synthesizeUserMessage(snapshot)

        let content = try await chat(system: system, user: user, maxTokens: AIConfig.synthesizeMaxTokens)
        let result: SynthesisResult = try decodeContent(content)
        AIRateLimiter.recordCall()
        return result
    }

    /// The weekly PATTERNS digest over a rolling 4–6 week history of snapshot JSON strings.
    func patterns(history: [String], tone: String) async throws -> PatternsResult {
        guard AIRateLimiter.canCall() else { throw AIError.rateLimited }

        let system = Self.patternsSystemPrompt(today: AIConfig.defaultToday, tone: tone)
        let user = Self.patternsUserMessage(history: history)

        let content = try await chat(system: system, user: user, maxTokens: AIConfig.patternsMaxTokens)
        let result: PatternsResult = try decodeContent(content)
        AIRateLimiter.recordCall()
        return result
    }

    // MARK: Prompts (built in the app)

    /// Resolve the anchor "today" from the snapshot's generatedAt (ISO8601), falling back to the
    /// configured default so "this week" is always correct.
    static func todayString(from snapshot: WeekSnapshotPayload) -> String {
        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: snapshot.generatedAt) {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            return f.string(from: d)
        }
        return AIConfig.defaultToday
    }

    static func synthesizeSystemPrompt(today: String, tone: String) -> String {
        let voice = (tone.lowercased() == "gentle")
            ? "Write warmly and supportively, but stay specific and concrete."
            : "Be blunt and direct. No fluff. Name the exact collision."
        return """
        You are Headstart, a foresight analyst that reads a person's next 7 days and warns them about
        the problems they can't yet see: schedule collisions, no-buffer back-to-backs, travel that
        won't make it, deadlines landing on already-packed days, and money that hits before payday.

        Today is \(today). Reason about "this week" relative to that exact date — dates are ISO yyyy-MM-dd.
        \(voice)

        You will be given a compact JSON snapshot of the week (events with start/end times, bills,
        deadlines, paydays). Find the REAL, specific risks a careful assistant would catch. Pay special
        attention to:
        - Two events whose times overlap (the person can't be in both).
        - Bills/charges that land ON or BEFORE the next payday (cash could be tight).
        - Deadlines due on a day that is already full of meetings.
        - Tight or zero gaps between events, especially with travel.

        Return ONLY a single JSON object — no markdown, no prose, no code fences — with EXACTLY this shape:
        {
          "risks": [
            {
              "day": string,         // the ISO yyyy-MM-dd date the risk is about
              "what": string,        // a short, specific headline (e.g. "9am dentist overlaps 9:30 client review")
              "why": string,         // one plain-language sentence explaining the collision and why it matters
              "severity": string,    // "high" | "medium" | "low"
              "category": string,    // "overbooked" | "money-collision" | "forgotten-deadline" | "no-buffer" | "travel-conflict"
              "fix": string          // one concrete suggested fix
            }
          ],
          "suggestions": [string]    // 0–3 short, optional proactive tips for the week
        }

        Rules:
        - Only flag things that are actually true given the snapshot. Do not invent events or amounts.
        - Always include EVERY genuine schedule overlap and EVERY bill that lands on/before payday.
        - "risks" must be non-empty whenever any real collision exists in the snapshot.
        - Output valid JSON only.
        """
    }

    static func synthesizeUserMessage(_ snapshot: WeekSnapshotPayload) -> String {
        let json = (try? JSONEncoder().encode(snapshot)).flatMap { String(data: $0, encoding: .utf8) }
            ?? "{}"
        return "WEEK SNAPSHOT (the next 7 days):\n\(json)"
    }

    static func patternsSystemPrompt(today: String, tone: String) -> String {
        let voice = (tone.lowercased() == "gentle")
            ? "Write warmly and supportively." : "Be blunt and direct."
        return """
        You are Headstart's pattern analyst. You are given a rolling history of weekly JSON snapshots.
        Name the RECURRING failure modes across weeks — the day that keeps getting overbooked, the
        renewals that always cluster, the deadlines that repeatedly land on busy days.

        Today is \(today). \(voice)

        Return ONLY a single JSON object — no markdown, no code fences — with EXACTLY this shape:
        {
          "patterns": [
            { "title": string, "body": string }   // title = the pattern, body = 1–2 sentences with the evidence + advice
          ]
        }

        Only name patterns the history actually supports. Output valid JSON only.
        """
    }

    static func patternsUserMessage(history: [String]) -> String {
        var ctx = "SNAPSHOT HISTORY (most recent first):\n"
        if history.isEmpty {
            ctx += "(none)\n"
        } else {
            for (i, snap) in history.enumerated() {
                ctx += "--- snapshot \(i + 1) ---\n\(snap)\n"
            }
        }
        return ctx
    }

    // MARK: Transport

    /// One chat-completions round-trip. Returns the model's `content` string (expected to be JSON).
    private func chat(system: String, user: String, maxTokens: Int) async throws -> String {
        var req = URLRequest(url: AIConfig.endpoint)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(AIConfig.apiKey)", forHTTPHeaderField: "Authorization")
        // OpenRouter likes attribution headers; harmless if ignored.
        req.setValue("https://github.com/shimondeitel/headstart", forHTTPHeaderField: "HTTP-Referer")
        req.setValue("Headstart", forHTTPHeaderField: "X-Title")

        let body = ChatRequest(
            model: AIConfig.model,
            messages: [ChatMessage(role: "system", content: system),
                       ChatMessage(role: "user", content: user)],
            response_format: .init(type: "json_object"),
            max_tokens: maxTokens,
            temperature: AIConfig.temperature)
        req.httpBody = try JSONEncoder().encode(body)

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw AIError.badResponse
        }
        guard let http = response as? HTTPURLResponse else { throw AIError.badResponse }
        guard (200..<300).contains(http.statusCode) else { throw AIError.http(http.statusCode) }

        let envelope: ChatResponse
        do {
            envelope = try JSONDecoder().decode(ChatResponse.self, from: data)
        } catch {
            throw AIError.decoding
        }
        guard let content = envelope.choices.first?.message?.content,
              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AIError.badResponse
        }
        return content
    }

    /// Tolerant decode of the model's JSON content into a target type. Strips an accidental code
    /// fence and falls back to the first {...} object if the model wrapped the JSON in prose.
    private func decodeContent<R: Decodable>(_ content: String) throws -> R {
        let candidates = Self.jsonCandidates(from: content)
        for candidate in candidates {
            if let data = candidate.data(using: .utf8),
               let decoded = try? JSONDecoder().decode(R.self, from: data) {
                return decoded
            }
        }
        throw AIError.decoding
    }

    /// Produce progressively-cleaned JSON candidates from a raw model string.
    private static func jsonCandidates(from content: String) -> [String] {
        var out: [String] = []
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        out.append(trimmed)

        // Strip ```json ... ``` fences if present.
        if trimmed.hasPrefix("```") {
            var s = trimmed
            if let firstNewline = s.firstIndex(of: "\n") { s = String(s[s.index(after: firstNewline)...]) }
            if let fence = s.range(of: "```", options: .backwards) { s = String(s[..<fence.lowerBound]) }
            out.append(s.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        // First balanced-ish {...} slice.
        if let open = trimmed.firstIndex(of: "{"), let close = trimmed.lastIndex(of: "}"), open < close {
            out.append(String(trimmed[open...close]))
        }
        return out
    }
}
