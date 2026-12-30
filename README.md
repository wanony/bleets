# Bleets

<img src="docs/bleets-icon.png" width="128" alt="Bleets vampire waveform app icon">

A native macOS player for your [Navidrome](https://www.navidrome.org/) library, built with [Blood](https://blood-lang.org/). Explore albums and artists, play server playlists and keep favourite albums and tracks in sync with Navidrome.

**Project page:** [wanony.github.io/bleets](https://wanony.github.io/bleets/)

![Album artwork, numbered tracks and playback controls in Bleets](docs/library/playing.png)

<p>
  <a href="docs/library/grid.png"><img src="docs/library/grid.png" width="57%" alt="Recently added albums in the Blood desktop library"></a>
  <a href="docs/library/compact.png"><img src="docs/library/compact.png" width="40%" alt="Compact player with playback controls"></a>
</p>

*The offline check app uses fictional albums, generated artwork and a test signal.* [Favourites](docs/library/favourites.png) · [Compact favourites](docs/library/favourites-compact.png) · [Playlist](docs/library/playlist.png) · [Sign-in](docs/desktop/connect.png)

<img src="docs/desktop/menubar-playing.png" height="28" alt="Compact Bleets macOS menu bar controls showing a fictional track title, muted artist, and previous, pause and next buttons">

*Optional macOS menu bar controls (offline fixture data):* [Playing](docs/desktop/menubar-playing.png) · [Paused](docs/desktop/menubar-paused.png) · [Long title](docs/desktop/menubar-long-title.png) · [Stopped](docs/desktop/menubar-stopped.png)

Bleets loads cover thumbnails directly from your server and shows a vinyl sleeve when artwork is unavailable. Browse eight albums at a time within the first 100 recent additions or search results. **Recently played** shows the server’s history. Bleets doesn’t submit listening history. Hearts update favourites on the server. Playlists are read-only.

**Playback limitation** — Each track downloads in full before playback, so larger files take longer to start and use more memory. Sign-in, saved login restoration and real album artwork have been verified with Navidrome on Apple silicon macOS. Playback and favourite changes have been tested with offline fixtures.

## Build and run

Use macOS 15 or later on Apple silicon, Xcode with the macOS SDK and Blood 0.0.24 in your PATH or `~/.blood/bin`.

```sh
git clone https://github.com/wanony/bleets.git
cd bleets
./desktop.sh
```

The script builds, signs and opens `build/Bleets.app`. To install locally, drag the bundle into Applications. It is ad hoc signed and has no distribution notarization. Use `./desktop.sh build` to build without launching. `./desktop.sh dev` opens the separate BleetsBlood development build with isolated login storage.

Enter your HTTPS server address, including any base path. Sign in with your username and password or a dedicated API key. The server must accept form POST requests. Open an album and choose **Play album** or a track to replace the queue. **Space** toggles playback, **⌘←/→** changes tracks and **⌥←/→** seeks five seconds. An optional macOS menu bar item shows the current track (with optional artist) and compact previous, play/pause and next controls without activating Bleets; clicking the track area brings the existing window to the front. Configure it from the **View** menu (**⌥⌘B**) or right-click menu. By default it hides while signed out or stopped.

## Privacy

The native secure sheet keeps secrets out of Blood form state. Bleets saves the account in macOS Keychain after a successful server ping and attempts to restore it on launch. Password mode stores the password there and uses CryptoKit MD5 for Subsonic’s salted token protocol. HTTPS uses system trust and refuses redirects. Keep authentication POST bodies out of server and proxy logs.

**Disconnect** or **Forget saved login** removes the shared Keychain entry. Revoke API keys separately in Navidrome.

## Development

Run `./desktop.sh check` with a graphical session and audio output. The separate check app uses an isolated Keychain entry, intercepts requests locally, briefly plays quiet noise and writes captures to `build/desktop-check/`.

[Blood UI](Desktop/views.blood) handles layout and interaction. The [Blood core](core/lib.blood) parses Subsonic responses and manages cache, queue and menu bar label rules. A [Swift adapter](Host/Adapter.swift) and optional [macOS menu bar adapter](Host/MenuBar.swift) connect them to [URLSession and Keychain](App/Server.swift) and [AVFoundation playback](App/Player.swift). The UI could be shared across platforms. Windows and Linux hosts have not been built or tested.

[Desktop guide](Desktop/README.md) · [SwiftUI fallback](App/Window.swift) via `./build.sh` (BleetsSwiftUI.app) · Fallback checks via `./build.sh check`

[Bloodshot](https://github.com/anomalyco/bloodshot) and [Switchblade](https://github.com/anomalyco/switchblade) informed the platform boundary. [Psysonic](https://github.com/Psysonic/psysonic) inspired the album and queue workflow.

## License

Source is published for inspection. No open-source or redistribution license has been selected.
