import SwiftUI

@MainActor
@Observable
final class PromptListViewModel {
    enum LoadState {
        case idle
        case loading
        case loaded([PromptMeta])
        case failed(String)
    }

    var state: LoadState = .idle

    /// List all prompts and keep just the ones in the `image:` namespace,
    /// sorted by name. Done client-side rather than server-side because
    /// Langfuse's `?tag=image` filter only matches prompts tagged exactly
    /// `image` and we want to surface every `image:*` sub-tag too.
    func load(client: LangfuseClient) async {
        state = .loading
        do {
            let all = try await client.listPrompts(limit: 100)
            let filtered = all
                .filter { $0.tags.anyIn(namespace: .image) }
                .sorted { $0.name < $1.name }
            state = .loaded(filtered)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}

struct PromptListView: View {
    @State private var viewModel = PromptListViewModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                content
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .navigationTitle("Luminance")
        .navigationBarTitleDisplayMode(.large)
        .navigationDestination(for: PromptMeta.self) { meta in
            PromptRunView(meta: meta)
        }
        .task { await reload() }
        .refreshable { await reload() }
        .background(Color(.systemGroupedBackground))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Image prompts")
                .font(.title2.weight(.semibold))
            Text("Prompts tagged `image:*` in PromptFlow. Pick one, fill in the variables, generate — then chat to refine.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle, .loading:
            ProgressView("Loading prompts…")
                .frame(maxWidth: .infinity, minHeight: 240)
        case .failed(let message):
            ErrorState(message: message) {
                Task { await reload() }
            }
        case .loaded(let prompts) where prompts.isEmpty:
            ContentUnavailableView(
                "No image prompts yet",
                systemImage: "photo.on.rectangle.angled",
                description: Text("Tag a prompt with `image` (or any `image:*` sub-tag) in PromptFlow to see it here.")
            )
            .frame(maxWidth: .infinity, minHeight: 280)
        case .loaded(let prompts):
            VStack(spacing: 12) {
                ForEach(prompts) { meta in
                    NavigationLink(value: meta) {
                        PromptCard(meta: meta)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func reload() async {
        guard AppConfig.shared.isConfigured else { return }
        let config = AppConfig.shared
        let client = LangfuseClient(
            publicKey: config.langfusePublicKey,
            secretKey: config.langfuseSecretKey,
            host: config.langfuseHost
        )
        await viewModel.load(client: client)
    }
}

private struct PromptCard: View {
    let meta: PromptMeta

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            iconBadge
            VStack(alignment: .leading, spacing: 4) {
                Text(displayTitle)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                Text("v\(meta.latestVersion) · \(meta.name)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .foregroundStyle(.tertiary)
                .font(.footnote.weight(.semibold))
                .padding(.top, 6)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var iconBadge: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.accentColor.opacity(0.18))
            Image(systemName: "photo.on.rectangle")
                .font(.callout.weight(.semibold))
                .foregroundStyle(Color.accentColor)
        }
        .frame(width: 40, height: 40)
    }

    /// Strip the `image:` prefix when present so the row shows just the
    /// scenario name (`product-shot` rather than `image:product-shot`).
    private var displayTitle: String {
        let parts = meta.name.split(separator: ":", maxSplits: 1)
        let trailing = parts.count == 2 ? String(parts[1]) : meta.name
        return trailing
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .capitalized
    }
}

private struct ErrorState: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.title2)
                .foregroundStyle(.orange)
            Text("Couldn't load prompts")
                .font(.headline)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            Button("Retry", action: retry)
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, minHeight: 240)
    }
}
