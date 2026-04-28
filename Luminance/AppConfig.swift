import Foundation

/// Build-time configuration, populated from `Luminance-Secrets.xcconfig`
/// (gitignored) → Info.plist substitutions → `Bundle.main`.
///
/// There is no in-app onboarding for credentials; this is a personal-use /
/// TestFlight app where keys are baked into the build. The xcconfig file
/// stays out of source control, so secrets never land on GitHub.
struct AppConfig {
    let langfusePublicKey: String
    let langfuseSecretKey: String
    let langfuseHost: String
    let openrouterApiKey: String

    /// True when every required key resolved to a non-empty, non-placeholder
    /// value. If false, the app shows a "missing config" screen at launch.
    var isConfigured: Bool {
        ![
            langfusePublicKey,
            langfuseSecretKey,
            openrouterApiKey,
        ].contains(where: { $0.isEmpty || $0.contains("...") })
    }

    static let shared: AppConfig = {
        let info = Bundle.main.infoDictionary ?? [:]
        return AppConfig(
            langfusePublicKey: read(info, "LuminanceLangfusePublicKey"),
            langfuseSecretKey: read(info, "LuminanceLangfuseSecretKey"),
            langfuseHost: {
                let raw = read(info, "LuminanceLangfuseHost")
                return raw.isEmpty ? "https://cloud.langfuse.com" : raw
            }(),
            openrouterApiKey: read(info, "LuminanceOpenRouterApiKey")
        )
    }()

    private static func read(_ info: [String: Any], _ key: String) -> String {
        (info[key] as? String) ?? ""
    }
}
