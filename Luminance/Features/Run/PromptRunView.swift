import SwiftUI
import UIKit

@MainActor
@Observable
final class PromptRunViewModel {
    enum Stage: Equatable {
        case loadingPrompt
        case ready
        case generating
        case done
        case failed(String)
    }

    var stage: Stage = .loadingPrompt
    var variableValues: [String: String] = [:]
    /// Edit instruction the user is composing for the next turn.
    var pendingEdit: String = ""
    /// Conversation, rebuilt from scratch on each generation. Persisted across
    /// edits so the assistant turn (with its image data URLs) round-trips back
    /// to the model for the next edit.
    private(set) var conversation: [ImageTurn] = []
    private(set) var prompt: Prompt?
    /// Session ID forwarded to Langfuse via OpenRouter Broadcast. Minted on
    /// each fresh generation and reused across edits so the create and all
    /// follow-up edits cluster into one Langfuse session.
    private(set) var sessionId: String?

    let promptName: String

    init(promptName: String) {
        self.promptName = promptName
    }

    /// Most recent assistant turn, if any. Used to drive image display.
    var latestAssistantTurn: ImageAssistantTurn? {
        for turn in conversation.reversed() {
            if case .assistant(let t) = turn { return t }
        }
        return nil
    }

    /// True after at least one successful generation.
    var hasImage: Bool { latestAssistantTurn != nil }

    func loadPrompt(client: LangfuseClient) async {
        do {
            let p = try await client.getPrompt(name: promptName)
            self.prompt = p
            var values: [String: String] = [:]
            for v in p.body.variables {
                values[v] = p.defaults[v] ?? ""
            }
            self.variableValues = values
            self.stage = .ready
        } catch {
            self.stage = .failed(error.localizedDescription)
        }
    }

    /// First generation — render the template with the current variable values
    /// and send as the opening user turn.
    func generate(openRouter: OpenRouterImageClient) async {
        guard let prompt else { return }
        stage = .generating
        let opening = renderToUserTurn(prompt: prompt, variables: variableValues)
        // Reset the conversation each time the user hits Generate so previous
        // edit chains don't bleed into a fresh run.
        conversation = [opening]
        sessionId = UUID().uuidString
        await runOnce(openRouter: openRouter, traceName: "create-image")
    }

    /// Follow-up edit — append the user's edit instruction and re-run.
    func sendEdit(openRouter: OpenRouterImageClient) async {
        let trimmed = pendingEdit.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, hasImage else { return }
        stage = .generating
        conversation.append(.user(trimmed))
        pendingEdit = ""
        await runOnce(openRouter: openRouter, traceName: "edit-image")
    }

    private func runOnce(openRouter: OpenRouterImageClient, traceName: String) async {
        // sessionId is set by generate() before the first call and reused
        // across edits. Fall back to a fresh UUID just in case sendEdit
        // somehow runs first — keeps the trace shape valid.
        let session = sessionId ?? UUID().uuidString
        do {
            let assistant = try await openRouter.generate(
                conversation: conversation,
                sessionId: session,
                userId: AppConfig.userId,
                traceName: traceName
            )
            conversation.append(.assistant(assistant))
            stage = .done
        } catch {
            // Roll back the user turn we tentatively appended so the user can
            // retry the same edit (or amend it) without it lingering in history.
            if case .user = conversation.last { conversation.removeLast() }
            stage = .failed(error.localizedDescription)
        }
    }

    /// Build the opening user turn from the prompt body. Chat-typed prompts
    /// concatenate their messages — gemini-2.5-flash-image takes a flat user
    /// instruction, so we collapse multi-message templates rather than
    /// trying to roleplay a system/user/assistant prelude through it.
    private func renderToUserTurn(
        prompt: Prompt,
        variables: [String: String]
    ) -> ImageTurn {
        switch prompt.body {
        case .text(let body):
            return .user(TemplateRenderer.render(body, variables: variables))
        case .chat(let messages):
            let collapsed = messages
                .map { TemplateRenderer.render($0.content, variables: variables) }
                .joined(separator: "\n\n")
            return .user(collapsed)
        }
    }
}

struct PromptRunView: View {
    let meta: PromptMeta

    @State private var viewModel: PromptRunViewModel

    init(meta: PromptMeta) {
        self.meta = meta
        _viewModel = State(initialValue: PromptRunViewModel(promptName: meta.name))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if case .failed(let message) = viewModel.stage {
                    errorBanner(message)
                }
                if let prompt = viewModel.prompt {
                    if !viewModel.hasImage {
                        if !prompt.body.variables.isEmpty {
                            variablesSection
                        }
                        generateButton
                    } else {
                        imageSection
                        editComposer
                    }
                }
            }
            .padding()
        }
        .navigationTitle(displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let config = AppConfig.shared
            let client = LangfuseClient(
                publicKey: config.langfusePublicKey,
                secretKey: config.langfuseSecretKey,
                host: config.langfuseHost
            )
            await viewModel.loadPrompt(client: client)
        }
    }

    private var displayTitle: String {
        let parts = meta.name.split(separator: ":", maxSplits: 1)
        let trailing = parts.count == 2 ? String(parts[1]) : meta.name
        return trailing.replacingOccurrences(of: "-", with: " ").capitalized
    }

    private var variablesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Variables")
                .font(.caption)
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
            ForEach(viewModel.prompt?.body.variables ?? [], id: \.self) { name in
                VariableField(
                    name: name,
                    value: Binding(
                        get: { viewModel.variableValues[name] ?? "" },
                        set: { viewModel.variableValues[name] = $0 }
                    )
                )
            }
        }
    }

    private var generateButton: some View {
        Button {
            Task { await runGenerate() }
        } label: {
            HStack(spacing: 8) {
                if viewModel.stage == .generating {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.white)
                } else {
                    Image(systemName: "sparkles")
                }
                Text(viewModel.stage == .generating ? "Generating…" : "Generate")
                    .bold()
            }
            .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(viewModel.stage == .generating || viewModel.stage == .loadingPrompt)
    }

    @ViewBuilder
    private var imageSection: some View {
        if let data = viewModel.latestAssistantTurn?.firstImageData,
           let uiImage = UIImage(data: data) {
            VStack(alignment: .leading, spacing: 8) {
                Image(uiImage: uiImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(Color(.separator), lineWidth: 0.5)
                    )
                if let text = viewModel.latestAssistantTurn?.text, !text.isEmpty {
                    Text(text)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var editComposer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Refine")
                .font(.caption)
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
            HStack(alignment: .bottom, spacing: 8) {
                TextField(
                    "e.g. make the mug bright red",
                    text: Binding(
                        get: { viewModel.pendingEdit },
                        set: { viewModel.pendingEdit = $0 }
                    ),
                    axis: .vertical
                )
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.send)
                .disabled(viewModel.stage == .generating)
                Button {
                    Task { await runEdit() }
                } label: {
                    if viewModel.stage == .generating {
                        ProgressView()
                            .progressViewStyle(.circular)
                    } else {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title)
                    }
                }
                .disabled(
                    viewModel.stage == .generating ||
                    viewModel.pendingEdit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
            }
            Button("Start over", systemImage: "arrow.uturn.backward") {
                viewModel.stage = .ready
                viewModel.pendingEdit = ""
                // Reset the in-memory conversation so the variable form returns.
                Task { @MainActor in
                    viewModel.resetConversation()
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private func errorBanner(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Run failed", systemImage: "exclamationmark.triangle")
                .font(.headline)
                .foregroundStyle(.red)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.red.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func runGenerate() async {
        let openRouter = OpenRouterImageClient(apiKey: AppConfig.shared.openrouterApiKey)
        await viewModel.generate(openRouter: openRouter)
    }

    private func runEdit() async {
        let openRouter = OpenRouterImageClient(apiKey: AppConfig.shared.openrouterApiKey)
        await viewModel.sendEdit(openRouter: openRouter)
    }
}

extension PromptRunViewModel {
    /// Drop the conversation so the variables form re-appears for a fresh run.
    func resetConversation() {
        conversation = []
        sessionId = nil
        stage = .ready
    }
}

private struct VariableField: View {
    let name: String
    @Binding var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("{{\(name)}}")
                .font(.caption)
                .monospaced()
                .foregroundStyle(.secondary)
            TextField(name, text: $value, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled(false)
                .textInputAutocapitalization(.sentences)
        }
    }
}
