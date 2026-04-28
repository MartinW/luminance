# Luminance

A SwiftUI iOS app that turns your prompts into images.

Luminance is a consumer of [PromptFlow](https://github.com/MartinW/promptflow) / Langfuse-managed prompts. The app's behaviour is controlled remotely — edit an `image:*` tagged prompt in PromptFlow, reopen Luminance, the generated image changes. No App Store resubmission required.

Sister app to [Cadence](https://github.com/MartinW/cadence) (the voice consumer). Same plumbing, different output modality.

## Status

Working end-to-end on the iOS Simulator: foundation, image-namespaced prompt list, generate flow, multi-turn chat-to-edit refinement. TestFlight build is the next step.

## Requirements

- Xcode 26+, iOS 18+
- A Langfuse project with at least one prompt tagged `image` or `image:*`
- An OpenRouter API key (gives access to `google/gemini-2.5-flash-image`)

## Setup

```bash
git clone https://github.com/MartinW/luminance.git
cd luminance

# Fill in the build-time secrets file (gitignored).
cp Luminance/Luminance-Secrets.xcconfig.example Luminance/Luminance-Secrets.xcconfig
$EDITOR Luminance/Luminance-Secrets.xcconfig

# Generate the Xcode project.
xcodegen generate
open Luminance.xcodeproj
```

Bundle id: `com.eva.luminance` (set in `project.yml`; change for your own builds).

## How secrets work

Luminance is a personal-use TestFlight-style app, not a multi-user product. Credentials live in `Luminance/Luminance-Secrets.xcconfig` (gitignored), flow into `Info.plist` via `$(VAR)` substitution at build time, and are read at runtime via `AppConfig.shared`. There is no in-app onboarding or Keychain — keys are baked into the build, and the xcconfig keeps them out of source control.

If the build is missing the secrets file, the app shows a "Build-time config missing" screen at launch with instructions for the developer.

## Image run flow

When you tap an `image:*` prompt:

1. Luminance fetches the prompt from Langfuse and auto-builds a form from `{{vars}}` in the template (pre-filled from `config.defaults`).
2. **Generate** renders the template, sends it as a single user message to **`google/gemini-2.5-flash-image`** via OpenRouter with `modalities: ["image", "text"]`.
3. The model returns an image at `choices[0].message.images[0].image_url.url` as a `data:image/png;base64,...` URL. Luminance decodes and displays it.
4. A chat composer appears below the image. Type an edit instruction ("make the mug bright red") and the prior assistant turn — image and all — is replayed back to the model with your new instruction. The model edits the existing image rather than starting from scratch.
5. **Start over** clears the conversation and brings the variable form back.

Cost: ~$0.039 per generation or edit (Apr 2026 pricing).

## Architecture

| Layer | Files |
|---|---|
| App entry | `Luminance/LuminanceApp.swift` |
| Build-time config | `Luminance/AppConfig.swift`, `Luminance-Secrets.xcconfig`, `Info.plist` |
| PromptFlowKit (Swift port of `@promptflow/core`) | `PromptFlowKit/LangfuseClient.swift`, `PromptShape.swift`, `TagNamespace.swift`, `TemplateRenderer.swift` |
| Networking | `Networking/OpenRouterClient.swift` |
| Features | `Features/PromptList/`, `Features/Run/` |

## Roadmap

- [x] Project scaffold + Swift 6 strict concurrency build
- [x] Build-time secrets via xcconfig + Info.plist
- [x] Langfuse REST client (read-only)
- [x] Image-namespaced prompt list with refresh + empty/error states
- [x] PromptRunView — variable form auto-generated from `{{vars}}`, with `config.defaults` pre-fill
- [x] Single-shot image generation through OpenRouter
- [x] Multi-turn chat-to-edit refinement
- [ ] SwiftData history — list of past generations, tap to revisit / fork
- [ ] Save to Photos / share sheet
- [ ] App icon
- [ ] TestFlight build

## License

MIT.
