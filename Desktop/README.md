# Bleets desktop preview

Run `./desktop.sh` from the repository root on Apple silicon with Xcode, macOS 15+ and Blood 0.0.24. The first build fetches the 11 locked Blood packages at 41b020de0f8213cccfbd1d538d937ca0eb4b9c1a. The script opens a separate ad hoc signed `build/BleetsPreview.app`. The regular SwiftUI build remains available via `./build.sh`.

Choose **Open demo library** or press ⌘D. Alternatively leave the fixture URL in place, use a fictional username and enter a dummy password, or choose **API key** and enter a dummy key. The secure prompt checks only for a nonempty value and discards it. This build cannot sign into a real server. It never restores or saves an account. All artwork is generated placeholder geometry. Tracks contain 12 seconds of quiet deterministic noise.

Search filters album titles. Click a record, then a track or **Play album**. Space toggles playback, ⌘←/→ changes tracks, ⌥←/→ seeks five seconds and Escape returns from an album. Below 925 points the queue switches to a separate view. Below 636 points use keyboard seeking and widen the window for volume controls.

## Verification

Run `./desktop.sh check` in a graphical session with audio output. It builds the same executable and passes `--check`. The pure column-count test uses the Blood VM because the native test runner loads its runtime from a cache directory without the app's sibling library. The native release app itself runs the interaction check. AppKit posts events to this window, inspects accessibility titles and labels, and supplies a dummy value to the secure field. The capture helper uses the pinned macOS window delegate's shellHandle and Blood's Metal screenshot function. Coordinates and timing depend on the fixture and the pinned toolkit. No screen recording permission is needed.

Captures go to `build/desktop-check/`. Tracked examples show [password](../docs/desktop/connect.png), [API key](../docs/desktop/api.png), [albums](../docs/desktop/grid.png), [search](../docs/desktop/search.png), [tracks](../docs/desktop/album.png), [playback](../docs/desktop/playing.png), [paused after seeking](../docs/desktop/paused.png), [compact detail](../docs/desktop/compact.png) and [compact queue](../docs/desktop/queue.png).

## Host contract

The Blood app owns layout, interaction, search input and presentation state. Like [Switchblade](https://github.com/anomalyco/switchblade/blob/2c2b99507e9f2e746a9eefec31c98e16cee9368f/docs/ARCHITECTURE.md), it separates the view from native services. It uses Blood's pinned pkg/ui directly. No Switchblade source is vendored.

The three C symbols in [Adapter.swift](../Host/Adapter.swift) run synchronously on the main thread. Buffers are borrowed only for each call. The adapter owns the existing Player and Server, which use URLSession, the linked Blood parser and queue rules, and AVAudioPlayer. The UI checks for async updates after 60 ms while loading and 250 ms during playback. No polling is scheduled at rest.

- `desktop_command(i64 op, i64 index, bytes, size)` takes UTF-8. Codes 0–5 start the check if requested, open the fixture, search or return to albums, open album, replace queue and play track, and play queue index. Codes 6–11 toggle, advance by signed direction, seek by seconds, adjust volume by tenths, disconnect, and retry. Codes 12 and 13 supply the URL then username and mode (0 password, 1 key). Secret input stays in NSSecureTextField.
- `desktop_value(i64 field) -> i64` returns page (0 connect, 1 library, 2 album), busy/loading, row count, queue count, current index, playing, elapsed ms, duration ms, album art index and check window handle for fields 0–9. Fields 100 + row select fixture art.
- `desktop_text(i64 field, i64 index, dst, capacity) -> size` copies up to 1024 UTF-8 bytes with no terminator. Fields 0–9 return row title, artist, queue title, album, active track, formatted time, volume, error, album artist and check capture path.

## Integration

The preview compiles with CHECK so Server uses the local URLProtocol. It supports both the original query and login branch POST form fixtures. It attaches a fixture Server to Player directly. The login branch saves accounts during Player.connect even in CHECK builds, so keep that method out of the preview.

For live integration provide a separate host build without the fixture or check hooks. In signIn, construct the login branch's Account(base:username:password:) or Account(base:key:) in Swift, call Player.connect and use its restore/logout lifecycle. Keep trusted HTTPS and Keychain there. Add native media-session commands and wake the Blood window on external state changes before supporting system playback controls. The current Player has no OS media-session integration. Linux and Windows still need native host implementations, build wiring and verification. This preview has only been exercised on macOS.

## Local results

On an M1 Pro running macOS 27.3, the two core tests, one desktop VM test and native interaction check passed. A separate local copy of the app linked against the unchanged Server and Player from login commit e844a1e also passed the fixture check. No branches were merged. The check exercised the secure API key prompt and inspected the default password form. It did not submit the password form, run VoiceOver or authenticate to a server.

One release run under `/usr/bin/time -l build/BleetsPreview.app/Contents/MacOS/BleetsPreview --check` took 13.21 s including scheduled waits and nine Metal captures, with 0.58 s user CPU, 0.22 s system CPU, 121,307,136 bytes maximum RSS and 69,387,224 bytes peak footprint. These figures describe this scripted fixture run only.
