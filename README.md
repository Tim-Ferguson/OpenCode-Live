# OpenCode Live

A floating macOS panel for controlling desktop apps through OpenCode. Type a request or dictate it locally with Parakeet, review the text, and press Return to send. The desktop agent can inspect a window, click, type, and use keyboard shortcuts.

This is an independent prototype. It uses OpenCode's CLI and your configured model account. Inference can consume credits.

## Setup

You need an Apple Silicon Mac, macOS 14.2 or newer, Swift 6.2 or newer, and OpenCode v2. The prototype was developed against OpenCode 2.5.1. It expects the CLI at `/opt/homebrew/bin/opencode` and access to `opencode-go/deepseek-v4.1-flash-fast`. Change those values in Panel.swift before building if needed. Choose a model with image and tool support.

1. Sign into OpenCode and check your available models with `opencode models`.
2. Review `live.ts`, `desktop.md`, and `install.sh`. The installer replaces the three files listed under Removal.
3. From this directory, run the following commands.

```sh
./build.sh
./install.sh
opencode reload
open "build/OpenCode Live.app"
```

The build downloads FluidAudio through Swift Package Manager and signs the app locally. To install it permanently, copy the app to your Applications folder before granting permissions. Rebuilding may reset macOS approvals.

The helper needs Accessibility for input and Screen Recording for screenshots. Grant permissions only to the relevant host shown by macOS. The panel needs its own Screen Recording permission for display sharing and Microphone permission for voice.

## Try it

Start with “Open Calculator and list its buttons.” Check the destination before approving actions. The app must stay in front during input. Coordinate clicks use the foreground window image, with each axis scaled from 0 to 1000.

- **Microphone** — Hold for at least 0.3 seconds and release, or click once to start and again to stop. Local transcription starts after recording stops. The speech helper expects Parakeet TDT 0.6B v3 in `~/Library/Application Support/FluidAudio/Models/parakeet-tdt-0.6b-v3`. Model weights are excluded. FluidAudio may download missing assets. Typed commands work independently.
- **Send display** — Off by default. When enabled, each request includes a screenshot of the display under the pointer, including its menu bar. Check for sensitive content first.
- **Preview window** — Shows a local preview. Window only next substitutes one window image for the next command.
- **Stop** — Requests cancellation. It cannot undo actions or guarantee that an in-flight tool stops. The plus button starts a new conversation. Close the panel with ×.

## Privacy and limitations

Submitted text and local time go to the configured provider through OpenCode. Screenshots and accessible labels may expose private data. The plugin asks before reads of window content, clicks, typing, and key presses. Session approval for labels covers other windows of the same app process. Launching supported apps and opening HTTPS links in Safari can run without an extra dialog. The model can request window screenshots separately from automatic display sharing.

Archived OpenCode sessions can retain text and images. Temporary recording files are removed after normal processing. Avoid sensitive workflows, verify results, and supervise the agent. Screen content can contain misleading instructions.

## Removal

Quit the panel, remove the app, and remove these files if they still belong to this installation. Then run `opencode reload`.

- `~/.config/opencode/plugins/live.ts`
- `~/.config/opencode/agents/desktop.md`
- `~/.config/opencode/live/mac-live`

Leave shared FluidAudio models in place if another app uses them. [FluidAudio](https://github.com/FluidInference/FluidAudio) is a third-party dependency with its own [license](FluidAudio-LICENSE.txt).
