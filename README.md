# PadPilot

**Your MacBook trackpad, with Grok built in.**
Tap a corner, slide along an edge, or draw a letter with one finger. The trackpad closes windows, changes the volume, opens apps, or asks Grok about whatever is selected on screen.

<p align="center"><img src="docs/grok.gif" width="640" alt="Select text, hold ⌥ and draw “?”: Grok explains it in a panel next to the cursor"></p>

PadPilot is a native macOS menu-bar app (Swift, SwiftUI). It reads raw touches from the built-in trackpad, recognizes one-finger gestures in the corners, along the edges and as drawn shapes, and runs the action you assigned. Two or more fingers always go to macOS untouched, so the system gestures keep working.

The interface is in English and Russian (it follows the system language, or pick one in Settings → General).

## Grok gestures

Select text in any app, hold **⌥ Option** and draw a shape:

| Draw | Grok does |
|---|---|
| **?** | Explains the selection in a floating panel next to the cursor (streams the answer, follow-up questions work) |
| **T** | Translates it between your two languages |
| **✓** | Fixes spelling and grammar, **replacing the text in place** |
| **O** around something | Captures that region of the screen and explains what is in it (charts, errors, UI) |
| **G** (or hold the top-left corner) | Opens a quick “Ask Grok” box |
| your own prompt | “Make it more polite”, “3 bullet points”: put any prompt on any gesture, with or without in-place replace |

**Configure it in plain words.** Write *“right edge: brightness; hold bottom-left corner: open Telegram”*. Grok returns a structured list of changes (JSON schema, strict mode) and you approve it with one click. App names are matched against the apps actually installed.

<p align="center">
  <img src="docs/grok-panel.png" width="400" alt="Grok answer panel">
  <img src="docs/settings-grok.png" width="400" alt="Grok settings">
</p>

## Trackpad gestures

<p align="center"><img src="docs/gestures.gif" width="640" alt="Volume on the right edge, brightness on the left edge, tabs on the top edge, drawing S opens Safari"></p>

| Gesture | Default action |
|---|---|
| Tap the top-right corner | Close window (⌘W) |
| **Hold** the top-right corner | Quit the app (⌘Q) |
| Top-left corner | Mission Control · hold: Ask Grok |
| Bottom-left / bottom-right corner | Show desktop / screenshot |
| Slide along the right edge | Volume, works like a slider: top = 100 %, bottom = 0 % |
| Slide along the left edge | Display brightness, same slider behavior |
| Slide along the top edge | Switch tabs |
| ⌥ + draw **C / S / N / M** | Open Claude / Safari / Notes / Music |

Everything can be changed in Settings. Each corner (tap and hold), each edge and each drawn shape can do one of the following:
- open an app, a System Settings pane, a URL or a Shortcut;
- send a key combination or run a shell command;
- run a Grok action.

You can also teach PadPilot your own shapes by drawing 2–3 samples on the trackpad.

<p align="center">
  <img src="docs/settings-corners.png" width="400" alt="Corner settings">
  <img src="docs/settings-drawing.png" width="400" alt="Drawn gestures">
</p>

## How Grok is used

- **xAI Responses API** (`POST /v1/responses`), streamed over SSE, with `store: false`.
- **Two models**: a fast non-reasoning model for explain, translate and fix (first token in about 0.5 s), and the flagship model (`grok-4.7` by default) for questions, screenshots and plain-words configuration. Both can be picked from your account's model list.
- **Vision**: the region you circle is captured with ScreenCaptureKit, excluding PadPilot's own windows, and sent as an image.
- **Structured outputs**: plain-words configuration uses a strict JSON schema, so the reply always maps to valid settings.
- **Privacy**: nothing is sent until you make a Grok gesture. The API key is stored in the macOS Keychain, and the selected text is read through Accessibility (the clipboard is restored afterwards).

Run `PadPilot --grok-selftest` to check the key, streaming, image input and structured outputs from the terminal. The key is never printed.

## Install

Requirements: macOS 14+, a MacBook trackpad or Magic Trackpad, Xcode or the Command Line Tools (Swift 5.10+).

```bash
git clone <this repo> && cd PadPilot
./build.sh --install     # builds and copies PadPilot.app to /Applications
```

On first launch:
1. Allow PadPilot in **System Settings → Privacy & Security → Accessibility**. This is needed to send keys and to swallow the stray tap-to-click after a corner gesture.
2. For the **O** gesture, also allow **Screen Recording**.
3. Add an xAI API key in **Settings → Grok**. Keys come from [console.x.ai](https://console.x.ai) and are pay-as-you-go: no Grok subscription is needed.

## How it works

| File | What it does |
|---|---|
| `Multitouch.swift` | Raw touches from the private `MultitouchSupport.framework` (the same source tools like BetterTouchTool use), haptic ticks through the actuator |
| `GestureEngine.swift` | Corners (tap / hold), edges (relative steps or absolute slider), drawing; one finger only |
| `EventSuppressor.swift` | A `CGEventTap` that freezes the pointer during edge slides and drops the tap-to-click after a gesture |
| `Recognizer.swift` | Shape recognizer ($1 Unistroke without rotation invariance) and the built-in letter library |
| `Actions.swift` | Key events, media keys, CoreAudio volume, DisplayServices brightness |
| `Grok/` | xAI client (streaming, vision, JSON schema), text capture and in-place replace, answer panel, plain-words configuration |
| `Demo/DemoOverlay.swift` | “Demo mode” for screen recordings: shows the fingers, active zone and recognized gesture in a corner |
| `UI/` | SwiftUI settings window |

Settings are stored in `~/Library/Application Support/PadPilot/settings.json`.

## Demo video tooling

- Menu bar → **Demo mode for video recording** turns on the trackpad visualizer.
- `Scripts/record.sh` records the screen.
- `swift Scripts/make_video.swift Demo/edit.json` cuts the recording into a captioned MP4 with an intro, zooms and a GIF, using AVFoundation only (no ffmpeg needed).

## Limitations

- It relies on private frameworks (MultitouchSupport, DisplayServices), so it cannot be sandboxed or shipped on the Mac App Store.
- Builds are not notarized yet, so build it from source.
- Grok answers in the language set in Settings → Grok (any language Grok speaks).

## License

MIT
