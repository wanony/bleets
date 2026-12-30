# Bleets

A native macOS player for your [Navidrome](https://www.navidrome.org/) library, built with [Blood](https://blood-lang.org/). Browse recent additions, search by album title and keep playback controls in reach as you browse.

**Project page:** [wanony.github.io/bleets](https://wanony.github.io/bleets/)

![Bleets playing the first track of Afterglow, with album search, queue navigation and playback controls](docs/desktop/playing.png)

<p>
  <a href="docs/desktop/grid.png"><img src="docs/desktop/grid.png" width="57%" alt="Recently added albums in the Blood desktop library"></a>
  <a href="docs/desktop/compact.png"><img src="docs/desktop/compact.png" width="40%" alt="Compact player with the second track selected"></a>
</p>

*Captured in the running offline check app with fictional albums, placeholder vinyl sleeves and a generated test signal.* [Sign-in](docs/desktop/connect.png) · [Queue](docs/desktop/wide-queue.png)

**Early build.** Tested on Apple silicon macOS with local fixtures. Live Navidrome sign-in and playback remain unverified. Each track buffers in full before playback, so larger files take longer to start and use more memory.

## Build and run

Use macOS 15 or later on Apple silicon, Xcode with the macOS SDK and Blood 0.0.24 in your PATH or `~/.blood/bin`.

```sh
git clone https://github.com/wanony/bleets.git
cd bleets
./desktop.sh
```

The script builds, signs and opens `build/BleetsBlood.app`. To install locally, drag the bundle into Applications. It is ad hoc signed and has no distribution notarization. Use `./desktop.sh build` to build without launching.

Enter your HTTPS server address, including any base path. Sign in with your username and password or a dedicated API key. The server must accept form POST requests. Open an album and choose **Play album** or a track to replace the queue. **Space** toggles playback, **⌘←/→** changes tracks and **⌥←/→** seeks five seconds.

## Privacy

The native secure sheet keeps secrets out of Blood form state. Bleets saves the account in macOS Keychain after a successful server ping and attempts to restore it on launch. Password mode stores the password there and uses CryptoKit MD5 for Subsonic’s salted token protocol. HTTPS uses system trust and refuses redirects. Keep authentication POST bodies out of server and proxy logs.

**Disconnect** or **Forget saved login** removes the shared Keychain entry. Revoke API keys separately in Navidrome.

## Development

Run `./desktop.sh check` with a graphical session and audio output. The separate check app uses an isolated Keychain entry, intercepts requests locally, briefly plays quiet noise and writes captures to `build/desktop-check/`.

[Blood UI](Desktop/views.blood) handles layout and interaction. The [Blood core](core/lib.blood) parses Subsonic responses and manages cache and queue rules. A [Swift adapter](Host/Adapter.swift) connects them to [URLSession and Keychain](App/Server.swift) and [AVFoundation playback](App/Player.swift). The UI could be shared across platforms. Windows and Linux hosts have not been built or tested.

[Desktop guide](Desktop/README.md) · [SwiftUI fallback](App/Window.swift) via `./build.sh` · Fallback checks via `./build.sh check`

[Bloodshot](https://github.com/anomalyco/bloodshot) and [Switchblade](https://github.com/anomalyco/switchblade) informed the platform boundary. [Psysonic](https://github.com/Psysonic/psysonic) inspired the album and queue workflow.

## License

Source is published for inspection. No open-source or redistribution license has been selected.
