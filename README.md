# Bleets

Bleets (Blood + beats) is a native macOS player for a personal Navidrome library. This early development build covers the path from connecting to a server to playing an album. It is not yet a verified replacement for an existing Navidrome client.

## What works locally

The app builds and opens on Apple silicon. A separate check app runs the same views and playback engine against in-process Subsonic replies and generated low-level noise. It exercises an offline retry, album search and detail, playback, pause, seek and queue changes. A disposable Keychain entry tests saving, reading and deleting an account.

**Live server verification is pending.** Artwork, library results, audio formats, reconnecting after relaunch and sustained use still need checking with a real account. There is no performance comparison with Psysonic yet.

## Screenshots

These are captures of the running check app. The album and both tracks are test data. The disc is a placeholder.

![Empty connection form](docs/connect.png)

[Album grid](docs/grid.png) · [Track list before playback](docs/album.png) · [Paused after seeking to seven seconds](docs/paused.png)

![Generated signal playing at one second](docs/playing.png)

## Build and run

Use an Apple silicon Mac with macOS 15 or later, Xcode with the macOS SDK, and [Blood](https://blood-lang.org) 0.0.24 in your PATH or ~/.blood/bin. The build was exercised on macOS 27.3 with Swift 6.4.

```sh
./build.sh
```

This runs the Blood checks, builds a locally signed app and opens it. Quit before rebuilding. To launch again, run `open build/Bleets.app`. To install locally, drag that bundle into Applications. It is ad hoc signed and has no distribution notarization. Rebuilding may cause Keychain to request access again.

1. Create a dedicated player key in Navidrome under **Players & API keys**.
2. Enter the HTTPS server address, including any deployment path, and paste the key into Bleets. Choose **Connect**.
3. Open a recent album or search by album name. Select a track or **Play album**. Use the bottom bar for transport, seeking and volume. Selecting a track replaces the queue with that album.

Only servers accepting OpenSubsonic API keys are supported. A successful ping is required before saving the account. There is no password fallback. The current view lists up to 100 recent albums or 100 search results. Artist browsing and pagination are pending.

## Tests

```sh
(cd core && blood check && blood test)
./build.sh check
```

The second command requires a graphical session and an audio output. It briefly plays quiet noise, writes window captures to `build/` and exits. It uses an isolated Keychain service and intercepts requests inside the check app. It drives the view model directly, so it does not verify every mouse and keyboard action.

## Privacy and audio

The server address and key share one login Keychain entry. **Disconnect** removes it and clears the session. Revoke the key separately in Navidrome. HTTPS uses system trust and redirects are refused. The protocol puts the key in the query string, so configure server and proxy logs to exclude query strings. Never share request URLs.

The client uses an ephemeral URL session and keeps metadata and artwork caches in memory. Artwork requests go to the configured server. Each track downloads in full before AVAudioPlayer starts. Startup delay and memory use therefore depend on file size. Playback depends on macOS decoder support or server-side transcoding. There is no offline library or gapless playback.

## Architecture and credits

- [Blood core](core/lib.blood) parses Subsonic response envelopes, extracts record arrays and decides cache expiry and queue transitions. The build generates a C header and links a static library.
- [Server](App/Server.swift) handles HTTPS, Keychain, record decoding and artwork caching. [Player](App/Player.swift) holds session state, metadata pages, the queue and AVFoundation playback. [Window](App/Window.swift) uses native SwiftUI on macOS.
- [Navidrome API](https://www.navidrome.org/docs/developers/subsonic-api/) and [OpenSubsonic API keys](https://opensubsonic.netlify.app/docs/extensions/apikeyauth/) define the protocol.
- [Bloodshot](https://github.com/anomalyco/bloodshot/blob/dev/ARCHITECTURE.md) and [Switchblade](https://github.com/anomalyco/switchblade/blob/dev/docs/ARCHITECTURE.md) informed the platform boundary. [Psysonic](https://github.com/Psysonic/psysonic) (GPLv3) informed the album and queue workflow. Bleets uses independent code and no Psysonic artwork.

## License

Source is published for inspection. No open-source or redistribution license has been selected yet.
