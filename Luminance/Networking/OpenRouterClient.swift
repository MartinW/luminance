import Foundation

/// OpenRouter client for `google/gemini-2.5-flash-image`.
///
/// One non-streaming call to `/chat/completions` with `modalities:["image","text"]`.
/// The response carries the generated image at
/// `choices[0].message.images[0].image_url.url` as a `data:image/png;base64,...`
/// string. `message.content` is `null` for image-only outputs.
///
/// Multi-turn editing works by replaying the prior assistant turn (with its
/// `images` array intact) and appending a new user message describing the
/// desired edit. The model treats the prior image as the canvas to edit.
actor OpenRouterImageClient {
    private let apiKey: String
    private let urlSession: URLSession

    init(apiKey: String) {
        self.apiKey = apiKey
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = true
        // Image generations take 5–15s typical, occasionally longer.
        config.timeoutIntervalForRequest = 90
        self.urlSession = URLSession(configuration: config)
    }

    /// Run one generation or edit. Returns the conversation turn produced by
    /// the model, ready to be appended to the conversation history before the
    /// next user edit instruction.
    ///
    /// Observability fields (`sessionId`, `userId`, `traceName`) are forwarded
    /// to Langfuse via OpenRouter's Broadcast feature. Pass the same
    /// `sessionId` for the create call and every subsequent edit so they
    /// group into one Langfuse session.
    func generate(model: String = "google/gemini-2.5-flash-image",
                  conversation: [ImageTurn],
                  sessionId: String,
                  userId: String,
                  traceName: String) async throws -> ImageAssistantTurn {
        let body = ChatRequest(
            model: model,
            messages: conversation.map(\.wire),
            modalities: ["image", "text"],
            user: userId,
            session_id: sessionId,
            trace: TraceMetadata(
                trace_name: traceName,
                app: "luminance"
            )
        )

        let url = URL(string: "https://openrouter.ai/api/v1/chat/completions")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("https://github.com/MartinW/luminance", forHTTPHeaderField: "HTTP-Referer")
        request.setValue("Luminance", forHTTPHeaderField: "X-Title")
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw OpenRouterError.malformedResponse("non-HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let snippet = String(data: data, encoding: .utf8) ?? "(no body)"
            throw OpenRouterError.upstream(status: http.statusCode, body: snippet)
        }

        let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
        guard let message = decoded.choices.first?.message else {
            throw OpenRouterError.malformedResponse("no choices")
        }
        let dataURLs = (message.images ?? []).map { $0.image_url.url }
        guard !dataURLs.isEmpty else {
            throw OpenRouterError.malformedResponse(
                "model returned no image (content: \(message.content ?? "nil"))"
            )
        }
        return ImageAssistantTurn(
            text: message.content ?? "",
            imageDataURLs: dataURLs
        )
    }
}

/// One turn in an image conversation. Keeps the prior assistant image data
/// URLs verbatim so they round-trip back to the model unchanged.
enum ImageTurn: Sendable {
    case user(String)
    case assistant(ImageAssistantTurn)

    var wire: WireMessage {
        switch self {
        case .user(let text):
            return WireMessage(role: "user", content: text, images: nil)
        case .assistant(let turn):
            return WireMessage(
                role: "assistant",
                content: turn.text,
                images: turn.imageDataURLs.map { WireImage(image_url: WireImageURL(url: $0)) }
            )
        }
    }
}

/// Generated assistant turn — paired with any text the model returned plus
/// the data-URL-encoded image(s). Persist these as-is into conversation
/// history for follow-up edits.
struct ImageAssistantTurn: Sendable, Hashable {
    let text: String
    let imageDataURLs: [String]

    /// Decode the first image into raw bytes, stripping the `data:image/...;base64,`
    /// prefix. Returns `nil` if the URL isn't well-formed base64.
    var firstImageData: Data? {
        guard let first = imageDataURLs.first else { return nil }
        guard let comma = first.firstIndex(of: ",") else { return nil }
        let base64 = String(first[first.index(after: comma)...])
        return Data(base64Encoded: base64)
    }
}

// MARK: - Wire types

private struct ChatRequest: Encodable, Sendable {
    let model: String
    let messages: [WireMessage]
    let modalities: [String]
    let user: String
    let session_id: String
    let trace: TraceMetadata
}

private struct TraceMetadata: Encodable, Sendable {
    let trace_name: String
    let app: String
}

struct WireMessage: Encodable, Sendable {
    let role: String
    let content: String
    let images: [WireImage]?
}

struct WireImage: Encodable, Sendable {
    let type: String = "image_url"
    let image_url: WireImageURL
}

struct WireImageURL: Encodable, Sendable {
    let url: String
}

private struct ChatResponse: Decodable, Sendable {
    struct Choice: Decodable, Sendable {
        struct Message: Decodable, Sendable {
            let content: String?
            let images: [ResponseImage]?
        }
        struct ResponseImage: Decodable, Sendable {
            let image_url: ResponseImageURL
        }
        struct ResponseImageURL: Decodable, Sendable {
            let url: String
        }
        let message: Message
    }
    let choices: [Choice]
}

enum OpenRouterError: LocalizedError {
    case malformedResponse(String)
    case upstream(status: Int, body: String)

    var errorDescription: String? {
        switch self {
        case .malformedResponse(let detail):
            return "OpenRouter returned a malformed response: \(detail)"
        case .upstream(let status, let body):
            let trimmed = body.prefix(300)
            return "OpenRouter \(status) — \(trimmed)"
        }
    }
}
