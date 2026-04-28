import SwiftUI

@main
struct LuminanceApp: App {
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                if AppConfig.shared.isConfigured {
                    PromptListView()
                } else {
                    MissingConfigView()
                }
            }
        }
    }
}

/// Surfaced when `Luminance-Secrets.xcconfig` wasn't filled in at build time.
/// Developer-facing — there's no end-user UI for fixing it because credentials
/// are build-time-only by design.
private struct MissingConfigView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "key.slash")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("Build-time config missing")
                .font(.headline)
            Text("Copy `Luminance-Secrets.xcconfig.example` to `Luminance-Secrets.xcconfig`, fill in the keys, and rebuild.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
