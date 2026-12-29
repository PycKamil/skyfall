# Skyfall for Windows • 0.1.0 preview

A native C17 adaptation of the uploaded Skyfall project for Windows 10 version 1607 or later and Windows 11, x64. The floating command bar and approval card use Direct3D 11, Direct2D and DirectWrite. Win32 handles input, window selection, settings and the notification area.

## First run

1. Extract the complete ZIP. Run `smoke.bat` from Command Prompt to check the graphics path. It creates a hidden window, draws text and a blue background, reads pixels back from the D3D11 surface and checks the two dialog resources. It sends no desktop input.
2. Run `build\Skyfall.exe`. The included binary is unsigned. Click the blue star for the menu. Drag an empty part of the panel to move it. Choose **Reset position** to recenter.
3. Try `open notepad`. Inspect the proposed step and choose **Allow once**. If the modern Notepad app is unavailable, open an editor manually.
4. Click in a blank document and press **Ctrl+Space**. Check the target button, then enter `type Hello from Skyfall`. Click **Review full text**, close the details dialog and choose **Allow once**. Inspect the result. To avoid any changes use **Just show me** instead.
5. For a permanent preview-only mode, open **Settings** and check **Just show me**. To exit the process choose **Quit Skyfall** from the star or tray menu. Escape hides the idle bar.

| Shortcut | Action |
| --- | --- |
| Ctrl+Space | Cancel the current request and focus the text box |
| Ctrl+Alt+V | Listen for one request, with a 20-second timeout |
| Ctrl+Alt+Esc | Stop the current request |
| Esc | Dismiss the card or hide the idle bar |

If another application owns a shortcut, use the bar and tray menu. The target picker pins an open window until you choose **Follow active window**. A minimized or inaccessible window may need to be restored first.

## Local commands

The following examples require no AI service.

- `open notepad`, `open calculator`, `open explorer`, `open paint`
- `type Hello`, `press enter`, `press tab`, `press escape`
- `copy`, `paste`, `select all`, `find`, `save`, `undo`, `new tab`, `address bar`
- `scroll up`, `scroll down`, `click Save` (unique accessible name)

The full shortcut list is in `src/core.c`. Key combinations depend on the target app. An unmatched request may use Ollama. A requested click may move the real mouse. The blue ring marks the proposed point. Move the bar if it covers the target.

## AI and speech

Start your local Ollama installation. Run `ollama list` and enter an installed model name in Settings. The initial name is `gemma4:e4b`. Model weights, Ollama and speech packs are separate. Skyfall does not auto-download them. Try “What controls are visible in this window?” or “Find the Save button.” For visual grounding, use an image-capable model and opt in to screenshots in Settings.

The planner uses WinHTTP to contact only `127.0.0.1:11434` at `/api/show` and `/api/chat`. Proxies and redirects are disabled. Cloud names and recognized remote-model metadata are rejected. Use a trusted local server and local weights. Skyfall cannot control forwarding or logging by a separate server. Requests include the window title, accessible names and recent steps. The optional JPEG is produced with PrintWindow, capped at 1280 pixels on its longest edge. Some apps return a blank image. Password elements are skipped in the UI Automation walk, but images and other labels can still contain secrets.

Voice uses the installed Windows desktop SAPI recognizer and default audio input. Recognition availability and language depend on installed desktop speech engines. Dictation is one utterance per activation. The optional spoken response uses the system SAPI voice. Speech alone cannot approve actions.

## Action limits

- Each action requires a physical approval. The model may suggest a click, a single line of text, a listed key, a scroll or a reply. Only the explicit offline open command launches one of the four listed apps.
- A plan is limited to six approved steps in one target window. Each model step rereads the window. Repeated consecutive identical model actions other than scrolling stop the plan. The card can show the full text through **Details**.
- Skyfall checks window identity, process, title and foreground before input. Keyboard actions check focus. Clicks check bounds, window coverage and sampled pixels. Changing interfaces and focus races can still cause mistakes. Do not approve sensitive actions or commands that you do not understand.
- **Stop** discards outstanding results. It cannot retract input already sent or immediately interrupt a blocked Windows provider or an Ollama request. The app allows two outstanding workers.
- Settings live under `HKCU\Software\SkyfallWindows`. The app does not write conversation history or screenshots to disk. Windows and installed services have their own storage policies.

## Build from C

Use Visual Studio 2022 or newer with the Desktop development with C++ workload, MSVC x64 tools and Windows SDK. The project compiles as C with /TC. In Command Prompt run

```bat
build.bat
build.bat test
smoke.bat
build\Skyfall.exe
```

`build.bat clean` removes local build products including the bundled EXE. The next build regenerates it. The optional Linux cross-build script `check.sh` uses Python's ziglang 0.13.0 package as a C compiler and resource compiler. No Python or Zig installation is required to run the Windows app.

## Validation and port scope

The included x64 GUI executable was cross-compiled with Zig 0.13.0 targeting Windows GNU, with warnings treated as errors. PE architecture, GUI subsystem, resources and imports were inspected. The 70 native command and policy checks passed under GCC with AddressSanitizer and UndefinedBehaviorSanitizer. Leak detection was disabled because the sandbox prevents it. Wine failed during setup in the sandbox. The Windows application, MSVC/NMAKE build, graphics smoke test, microphone, live Ollama calls and end-to-end automation have not been run on Windows. The application is a preview.

The macOS Swift UI, Core AI model and Apple speech stack have been replaced. The Windows preview has a single floating window and a manual model choice. It omits the original setup wizard, model downloader, always-on wake word, persistent app permissions, timeline history, updater, custom cursor themes, multi-agent features and automatic cross-window workflows. Voice and AI behavior depend on your local models. Original macOS benchmarks do not apply.

## Credits

The Skyfall project and application icon are by Kamil Pyć, distributed under the included MIT license. The converted multi-size Windows icon comes from the supplied source archive. The included cJSON 1.7.19 parser carries its MIT notice in both vendor files. The archive also contains a development command transcript. It records build and verification work, not user activity.
