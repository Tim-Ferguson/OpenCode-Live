# OpenCode Live

A floating macOS panel for controlling desktop apps through OpenCode. Press **Option + Shift + Space**, speak, and pause to send a request. You can also click the waveform in the menu bar or the microphone in the pill. The desktop agent can inspect a window, click, type, and use keyboard shortcuts.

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
open build
```

Swift Package Manager downloads FluidAudio during the build. The build script signs the app on your Mac. Move **OpenCode Live.app** from the build folder into Applications or `~/Applications` and open it there. If you run the app from a repo on your Desktop, macOS may ask for Desktop folder access during a drag. You may need to renew permissions after rebuilding.

### Permissions on first use

Use the feature you want. If macOS blocks it, look for a small card beside the relevant System Settings pane. Drag the app shown on the card into the list and turn on its switch. If you prefer the + button, use **Show in Finder** to locate that copy.

- **Voice** uses the OpenCode Live microphone permission. Accept the first macOS prompt or turn on the existing switch in Microphone. You do not need to drag an app for this.
- **Preview window** and **Send display** use Screen Recording for OpenCode Live.
- **Desktop actions** use Accessibility for labels and input, or Screen Recording for screenshots. Grant these to the host running the OpenCode service, usually OpenCode. Follow the macOS prompt if it names a different host.

The card closes when macOS reports access. You can also dismiss it with ×. Restart the affected app if macOS requests it. Return to the target window and retry the action. OpenCode Live does not replay a blocked command after you switch to Settings.

## Try it

Press **⌥⇧Space** and say “What is 23 times 19?” You should see a live transcript, a countdown, and the answer 437. Expand the pill to compare the submitted text with the reply. If another app owns the shortcut, use the menu bar waveform.

- **Tap to talk.** Start one recording per request. Pause for 1.6 seconds after speaking to finish. You have two seconds to cancel with the shortcut, the menu bar button or Cancel. You can edit the draft after canceling. Click × during recording to discard the take.
- **Hold to talk.** Hold the pill microphone for at least 0.3 seconds and release to finish. Use this for longer pauses. You can also tap again to finish a recording.
- **Review before sending.** Turn off **Auto-send voice** in the expanded pill. The app remembers your choice. Existing drafts and image attachments require a manual send. Type or edit the request and click the arrow to send.
- **Timing.** If you stay quiet for 10 seconds after tapping, recording stops. At 60 seconds, review the transcript before sending. Background noise or a quiet microphone can affect pause detection.
- **Local speech.** Parakeet revises the transcript while you talk and processes the whole recording when you finish. FluidAudio may download missing assets to `~/Library/Application Support/FluidAudio/Models/parakeet-tdt-0.6b-v3`. You can type while the model loads.
- **Send display.** Turn this on to attach a screenshot of the display under the pointer, including its menu bar. Check for sensitive content first.
- **Preview window.** Bring the target app to the front, then click Preview window. Select Window only next to substitute that image for the next command.
- **Cancel and quit.** Click × to request cancellation during a run. You cannot undo actions or guarantee that a tool in progress will stop. Expand the idle pill and use the plus button for a new conversation or the power button to quit.

For a desktop test, ask “Open Calculator and list its buttons.” Check the destination before approving actions. Keep the target app in front during input.

## Local tests

Run `./Tests/run.sh` on macOS with the Samantha voice available. The tests build the app, synthesize speech and run Parakeet. They use a mock CLI for the send and cancellation checks. They also check permission routing and card dismissal with simulated grants. If you have Bun, the script tests the desktop plugin with a mock helper. The tests do not use your microphone or model account.

## Privacy and limitations

Submitted text and local time go to the configured provider through OpenCode. Screenshots and accessible labels may expose private data. The plugin asks before reads of window content, clicks, typing, and key presses. Session approval for labels covers other windows of the same app process. Launching supported apps and opening HTTPS links in Safari can run without an extra dialog. The model can request window screenshots separately from automatic display sharing.

Archived OpenCode sessions can retain text and images. Temporary recording files are removed after normal processing. Avoid sensitive workflows, verify results, and supervise the agent. Screen content can contain misleading instructions.

## Removal

Quit the panel, remove the app, and remove these files if they still belong to this installation. Then run `opencode reload`.

- `~/.config/opencode/plugins/live.ts`
- `~/.config/opencode/agents/desktop.md`
- `~/.config/opencode/live/mac-live`

Leave shared FluidAudio models in place if another app uses them. [FluidAudio](https://github.com/FluidInference/FluidAudio) is a third-party dependency with its own [license](FluidAudio-LICENSE.txt).
