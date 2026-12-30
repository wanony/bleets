# Bleets

Bleets (Blood + beats) is a native macOS player for a personal Navidrome library. This early development build covers the path from connecting to a server to playing an album. It is not yet a verified replacement for an existing Navidrome client.

## Blood desktop

Run `./desktop.sh` to build and launch the Blood UI on macOS, `./desktop.sh build` to compile only, or `./desktop.sh check` for the isolated offline test. The live app shares the existing Bleets Keychain entry and attempts to restore it on launch. See the [desktop guide and screenshots](Desktop/README.md). The SwiftUI fallback is documented below.

## What works locally

The app builds and opens on Apple silicon. A separate check app runs the same views and playback engine against in-process Subsonic replies and generated low-level noise. It exercises an offline retry, album search and detail, playback, pause, seek and queue changes. A disposable Keychain entry tests saving, reading and deleting an account.

**Live server verification is pending.** Artwork, library results, audio formats, reconnecting after relaunch and sustained use still need checking with a real account. There is no performance comparison with Psysonic yet.

## Screenshots

These are captures of the running check app. The album and both tracks are test data. The disc is a placeholder.

[Password sign-in](docs/connect.png) · [API key sign-in](docs/connect-key.png)

[Album grid](docs/grid.png) · [Track list before playback](docs/album.png) · [Paused after seeking to seven seconds](docs/paused.png)

![Generated signal playing at one second](docs/playing.png)

## Build and run

Use an Apple silicon Mac with macOS 15 or later, Xcode with the macOS SDK, and [Blood](https://blood-lang.org) 0.0.24 in your PATH or ~/.blood/bin. The build was exercised on macOS 27.3 with Swift 6.4.

```sh
./build.sh
```

This runs the Blood checks, builds a locally signed app and opens it. Quit before rebuilding. To launch again, run `open build/Bleets.app`. To install locally, drag that bundle into Applications. It is ad hoc signed and has no distribution notarization. Rebuilding may cause Keychain to request access again.

1. Enter the HTTPS server address, including any deployment path.
2. Enter your Navidrome username and password, or choose **API key** and paste a dedicated key from **Players & API keys**. Choose **Connect**.
3. Open a recent album or search by album name. Select a track or **Play album**. Use the bottom bar for transport, seeking and volume. Selecting a track replaces the queue with that album.

The server must accept form POST requests and the selected authentication method. Bleets saves the account only after a successful ping. Existing key-only accounts reconnect in API key mode. The current view lists up to 100 recent albums or 100 search results. Artist browsing and pagination are pending.

## Tests

```sh
(cd core && blood check && blood test)
./build.sh check
```

The second command requires a graphical session and an audio output. It briefly plays quiet noise, writes window captures to `build/` and exits. It uses an isolated Keychain service and intercepts requests inside the check app. It drives the view model directly, so it does not verify every mouse and keyboard action.

## Privacy and audio

The address and selected credentials share one login Keychain entry. Password mode stores the password there to generate a new salted token for every request. CryptoKit MD5 is used only for Subsonic protocol compatibility. API keys can be revoked separately in Navidrome. **Disconnect** deletes the entry and clears the session. If reconnect fails, choose **Forget saved account** to remove it.

HTTPS uses system trust and redirects are refused. All requests, including artwork and audio, send authentication in form POST bodies. Keep request bodies out of server and proxy logs.

The client uses an ephemeral URL session and keeps metadata and artwork caches in memory. Artwork requests go to the configured server. Each track downloads in full before AVAudioPlayer starts. Startup delay and memory use therefore depend on file size. Playback depends on macOS decoder support or server-side transcoding. There is no offline library or gapless playback.

## Architecture and credits

- [Blood core](core/lib.blood) parses Subsonic response envelopes, extracts record arrays and decides cache expiry and queue transitions. The build generates a C header and links a static library.
- [Server](App/Server.swift) handles HTTPS, Keychain, record decoding and artwork caching. [Player](App/Player.swift) holds session state, metadata pages, the queue and AVFoundation playback. [Window](App/Window.swift) uses native SwiftUI on macOS.
- [Navidrome API](https://www.navidrome.org/docs/developers/subsonic-api/) and [OpenSubsonic API keys](https://opensubsonic.netlify.app/docs/extensions/apikeyauth/) define the protocol.
- [Bloodshot](https://github.com/anomalyco/bloodshot/blob/dev/ARCHITECTURE.md) and [Switchblade](https://github.com/anomalyco/switchblade/blob/dev/docs/ARCHITECTURE.md) informed the platform boundary. [Psysonic](https://github.com/Psysonic/psysonic) (GPLv3) informed the album and queue workflow. Bleets uses independent code and no Psysonic artwork.

## License

Source is published for inspection. No open-source or redistribution license has been selected yet.
