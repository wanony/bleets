# Bleets in Blood

Run `./desktop.sh` from the repository root on Apple silicon with macOS 15+, Xcode and Blood 0.0.24. This opens `build/BleetsBlood.app`. Use `./desktop.sh build` to compile and sign without launching. The separate SwiftUI fallback still uses `./build.sh`.

The live app shares the original Bleets login Keychain entry. On launch it tries the saved login once. Otherwise enter your HTTPS Navidrome address including any base path and your username. Choose **Enter password…** or switch to **API key**. Enter the secret in the native sheet. A successful application-level ping is required before saving. A failed attempt leaves the previous saved account in place. **Disconnect** and **Forget saved login** delete the shared entry.

Search filters albums. Click an album and a track or choose **Play album**. Space toggles playback, ⌘←/→ changes tracks, ⌥←/→ seeks five seconds and Escape returns to albums. Open Queue in the sidebar or the compact header. Below 720 points the sidebar collapses and ⌘↑/↓ adjusts volume. The transport uses native Blood seek and volume sliders. Vinyl sleeves are placeholders for missing artwork. Each track downloads in full before playback.

The palette follows the [Blood landing stylesheet](https://github.com/anomalyco/blood/blob/dev/site/vendor/landing-base/src/landing/landing.css), with #0a0a0a ground, #dc1f3a controls, #262626 rules and #f2f2f2 headings. Small red text uses the brighter #f4475f variant. Native proportional type keeps music metadata readable, with monospace reserved for small labels, track numbers and times.

## Host contract

The Blood package pins 11 packages at 41b020de0f8213cccfbd1d538d937ca0eb4b9c1a. It uses pkg/ui and ui.app.Runner. The runner dispatches one startup update and schedules follow-ups while the sheet, a request or playback is active. The [Swift host](../Host/Adapter.swift) owns Player, Account, URLSession, Keychain, the secure field and AVAudioPlayer. Passwords and keys never enter Blood form state. The executable and Subsonic client remain Bleets. The server request implementation and system trust settings are shared with the login branch.

The three synchronous C calls run on the main thread with borrowed buffers.

- `desktop_command(op, index, bytes, length)` starts restore (0), searches or returns to albums (2), opens an album (3), replaces the queue and plays (4), selects a queue index (5), toggles playback (6), advances (7), seeks by seconds (8), adjusts volume in tenths (9), logs out (10), reloads metadata (11), stages the HTTPS address (12) or presents the sheet for a username and mode (13). Commands 14 and 15 set seek and volume using a 0–10000 scale.
- `desktop_value(field)` returns the page, busy state, row and queue counts, current index, playing flag, position and duration in milliseconds, and volume (0–8). Fields 10–11 identify a saved login and API-key mode. Fields 100 + row identify the current song by record ID.
- `desktop_text(field, index, dst, capacity)` returns the UTF-8 byte count for row title, artist, queue title, album, active title, clock, volume, error or album artist (0–8). Fields 10–11 provide the restored URL and username. Fields 12–17 provide duration, active artist, track number, queue label, track count and queued artist. The UI uses 1024-byte buffers. Field 9 supplies screenshot data only in checks.

## Offline verification

`./desktop.sh check` builds and runs a separate BleetsBloodCheck bundle with a per-run Keychain service and an in-process URLProtocol serving fictional albums and quiet generated noise. The live host excludes both check sources and the CHECK flag. The pure grid test runs on the Blood VM. The interaction test drives the signed native app with AppKit events and inspects accessibility labels.

The fixture rejects restore and a manually submitted password with HTTP 200 and a failed Subsonic envelope. It checks the previous account before every ping and checks that corrected credentials are saved before the library loads. The test verifies three total pings, logout deletion, search, playback, pause, native seek and volume sliders, queue navigation and resize. It inspects API-key mode without submitting a real key. The check uses fixed window coordinates and requires a graphical session and audio output.

Captures in `build/desktop-check/` include [sign-in](../docs/desktop/connect.png), [API key](../docs/desktop/api.png), [empty native sheet](../docs/desktop/secure.png), [rejection](../docs/desktop/rejected.png), [library](../docs/desktop/grid.png), [search](../docs/desktop/search.png), [album](../docs/desktop/album.png), [playing](../docs/desktop/playing.png), [paused](../docs/desktop/paused.png), [queue](../docs/desktop/wide-queue.png), [compact player](../docs/desktop/compact.png) and [compact queue](../docs/desktop/queue.png). The check captures the sheet before entering any dummy value.

Live Navidrome sign-in, server compatibility, real audio and successful live restore remain unverified. No Windows or Linux host is included.
