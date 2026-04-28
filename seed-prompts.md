# Seed prompts for Luminance

Author these in PromptFlow Web (or via the CLI) so Luminance has something to show on first launch. Each one needs the `image` tag (or any `image:*` sub-tag) to be picked up by the prompt list.

---

### `image:product-shot`

**Type:** text

**Body:**
```
A studio product photograph of {{subject}}, on a {{surface}} surface, lit with {{lighting}}. Sharp focus, shallow depth of field, photorealistic, commercial quality.
```

**Tags:** `image`

**Config:**
```json
{
  "defaults": {
    "subject": "a small ceramic mug",
    "surface": "polished oak",
    "lighting": "soft morning light from a window on the left"
  }
}
```

---

### `image:scene`

**Type:** text

**Body:**
```
{{subject}} in {{setting}}, {{mood}} mood, {{style}} style.
```

**Tags:** `image`

**Config:**
```json
{
  "defaults": {
    "subject": "a lone cyclist",
    "setting": "rain-soaked city streets at dusk",
    "mood": "atmospheric, contemplative",
    "style": "cinematic photography, anamorphic lens flare"
  }
}
```

---

### `image:icon`

**Type:** text

**Body:**
```
A flat vector app icon of {{subject}}, {{palette}} palette, simple geometric shapes, no text, centered on a transparent background.
```

**Tags:** `image`

**Config:**
```json
{
  "defaults": {
    "subject": "a glowing lightbulb",
    "palette": "warm yellow and deep navy"
  }
}
```
