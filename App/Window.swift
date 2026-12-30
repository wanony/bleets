import SwiftUI

let accent = Color(red: 0.96, green: 0.30, blue: 0.35)
@main struct Bleets: App {
  @StateObject var p = Player()
  var body: some Scene {
    Window("Bleets", id: "player") {
      Group {
        if let server = p.server { Library(p: p, server: server) } else { Login(p: p) }
      }.frame(minWidth: 800, minHeight: 560).preferredColorScheme(.dark).tint(accent)
        .onAppear {
          NSApp.activate(ignoringOtherApps: true)
          p.restore()
        }
    }.windowStyle(.hiddenTitleBar).defaultSize(width: 960, height: 660)
  }
}
struct Login: View {
  @ObservedObject var p: Player
  var body: some View {
    ZStack {
      Color(white: 0.095)
      RadialGradient(
        colors: [accent.opacity(0.13), .clear], center: .top, startRadius: 0, endRadius: 420)
      VStack(alignment: .leading, spacing: 16) {
        HStack(spacing: 10) {
          Image(systemName: "waveform").font(.system(size: 25, weight: .bold)).foregroundStyle(
            accent)
          Text("Bleets").font(.system(size: 27, weight: .bold))
        }.padding(.bottom, 16)
        Text("Connect to Navidrome").font(.title2.bold())
        VStack(alignment: .leading, spacing: 7) {
          Text("Server address").foregroundStyle(.secondary)
          TextField("https://example.com/music", text: $p.account.base).textContentType(.URL)
          Picker("Sign in with", selection: $p.account.mode) {
            Text("Password").tag(Account.Mode.password)
            Text("API key").tag(Account.Mode.apiKey)
          }.pickerStyle(.segmented).labelsHidden().padding(.vertical, 5)
          if p.account.mode == .password {
            Text("Username").foregroundStyle(.secondary)
            TextField("Navidrome username", text: $p.account.username).textContentType(.username)
            Text("Password").foregroundStyle(.secondary).padding(.top, 6)
            SecureField("Navidrome password", text: $p.account.password).textContentType(.password)
          } else {
            Text("API key").foregroundStyle(.secondary).padding(.top, 6)
            SecureField("Paste your player key", text: $p.account.key)
            Text("Create a key in Navidrome under Players & API keys.").font(.callout)
              .foregroundStyle(.secondary)
          }
        }.textFieldStyle(.roundedBorder).controlSize(.large).disabled(p.busy)
        if let error = p.error {
          Text(error.rawValue).foregroundStyle(accent).fixedSize(horizontal: false, vertical: true)
        }
        Button(action: p.connect) {
          Text(p.busy ? "Connecting…" : "Connect").fontWeight(.semibold).frame(maxWidth: .infinity)
        }.buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
          .disabled(p.busy || !p.account.ready)
        if p.hasSavedAccount && !p.busy {
          Button("Forget saved account", action: p.logout).frame(maxWidth: .infinity)
        }
        Label("Saved in your Mac’s Keychain", systemImage: "lock").font(.caption).foregroundStyle(
          .secondary
        ).frame(maxWidth: .infinity)
      }.frame(width: 340)
    }.ignoresSafeArea()
  }
}
struct Cover: View {
  let server: Server
  let id: String?
  @State var image: NSImage?
  var body: some View {
    ZStack {
      Color.white.opacity(0.06)
      if let image {
        Image(nsImage: image).resizable().scaledToFill()
      } else {
        Image(systemName: "opticaldisc").font(.title).foregroundStyle(.secondary)
      }
    }.aspectRatio(1, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 8))
      .task(id: id) {
        image = nil
        if let id, let data = try? await server.data("getCoverArt", ["id": id, "size": "360"]),
          !Task.isCancelled
        {
          image = NSImage(data: data)
        }
      }
  }
}
struct Library: View {
  @ObservedObject var p: Player
  let server: Server
  @State var showingQueue = false
  @State var confirm = false
  func time(_ t: Double) -> String { String(format: "%d:%02d", Int(t) / 60, Int(t) % 60) }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 19) {
          Label("Bleets", systemImage: "waveform").font(.title2.bold()).foregroundStyle(accent)
          TextField("Search albums", text: $p.search).textFieldStyle(.roundedBorder)
            .onChange(of: p.search) { _, _ in
              showingQueue = false
              p.load()
            }
          Text("Library").font(.caption.bold()).foregroundStyle(.secondary)
          Button {
            showingQueue = false
            p.search = ""
            p.load()
          } label: {
            Label("Albums", systemImage: "square.grid.2x2")
          }
          .foregroundStyle(showingQueue ? Color.primary : accent)
          Button {
            showingQueue = true
          } label: {
            Label("Queue  ·  \(p.queue.count)", systemImage: "list.bullet")
          }
          .foregroundStyle(showingQueue ? accent : Color.primary)
          Spacer()
          Button {
            confirm = true
          } label: {
            Label("Disconnect", systemImage: "eject").foregroundStyle(.secondary)
          }
          .confirmationDialog(
            "Forget this server and remove its key from Keychain?", isPresented: $confirm
          ) { Button("Disconnect", role: .destructive) { p.logout() } }
        }.buttonStyle(.plain).padding(20).frame(width: 195).background(Color.white.opacity(0.035))
        Divider()
        VStack(alignment: .leading, spacing: 16) {
          #if CHECK
            Text("LOCAL AUDIO CHECK   /   SYNTHETIC SIGNAL").font(.caption.bold()).tracking(1.4)
              .foregroundStyle(accent)
          #endif
          HStack {
            if !showingQueue && p.album != nil {
              Button {
                p.load()
              } label: {
                Image(systemName: "chevron.left")
              }.accessibilityLabel("Back to albums")
            }
            Text(
              showingQueue
                ? "Queue"
                : p.album?.label ?? (p.search.isEmpty ? "Recently added" : "Search results")
            ).font(.largeTitle.bold()).lineLimit(1)
            Spacer()
            if !showingQueue {
              Button {
                p.load(p.album, refresh: true)
              } label: {
                Image(systemName: "arrow.clockwise")
              }.accessibilityLabel("Reload")
            }
          }
          if showingQueue {
            tracks(p.queue)
          } else if let error = p.error {
            Text(error.rawValue)
            Button("Retry") { p.load(p.album, refresh: true) }
          } else if p.busy {
            ProgressView().controlSize(.small)
          } else if let album = p.album {
            HStack(spacing: 18) {
              Cover(server: server, id: album.coverArt).frame(width: 118, height: 118)
              VStack(alignment: .leading, spacing: 10) {
                Text(album.artist ?? "Unknown artist").font(.title3)
                Text("\(p.songs.count) tracks").foregroundStyle(.secondary)
                Button {
                  p.queue = p.songs
                  p.play(0)
                } label: {
                  Label("Play album", systemImage: "play.fill")
                }.buttonStyle(.borderedProminent).disabled(p.songs.isEmpty)
              }
            }
            tracks(p.songs)
          } else if p.albums.isEmpty {
            Text("No albums found.").foregroundStyle(.secondary)
          } else {
            ScrollView {
              LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 18)], spacing: 22) {
                ForEach(p.albums) { album in
                  Button {
                    p.load(album)
                  } label: {
                    VStack(alignment: .leading, spacing: 5) {
                      Cover(server: server, id: album.coverArt)
                      Text(album.label).fontWeight(.semibold)
                      Text(album.artist ?? "Unknown artist").foregroundStyle(.secondary)
                    }.lineLimit(1)
                  }.buttonStyle(.plain)
                }
              }
            }
          }
          Spacer(minLength: 0)
        }.padding(28).frame(maxWidth: .infinity, alignment: .leading)
      }
      Divider()
      HStack(spacing: 18) {
        HStack {
          Cover(server: server, id: p.active?.coverArt).frame(width: 48, height: 48)
          VStack(alignment: .leading, spacing: 4) {
            Text(p.active?.label ?? "Nothing playing").fontWeight(.semibold)
            Text(
              p.audioError
                ? "Playback failed · retry" : p.loading ? "Loading track…" : p.active?.artist ?? ""
            ).foregroundStyle(.secondary)
          }.lineLimit(1)
        }.frame(width: 200, alignment: .leading)
        HStack(spacing: 16) {
          Button {
            p.advance(-1)
          } label: {
            Image(systemName: "backward.end.fill")
          }.accessibilityLabel("Previous")
          Button {
            p.toggle()
          } label: {
            Image(systemName: p.playing ? "pause.circle.fill" : "play.circle.fill").font(
              .system(size: 36))
          }.disabled(p.loading).accessibilityLabel(p.playing ? "Pause" : "Play").keyboardShortcut(
            .space, modifiers: [])
          Button {
            p.advance(1)
          } label: {
            Image(systemName: "forward.end.fill")
          }.accessibilityLabel("Next")
        }.buttonStyle(.plain).disabled(p.active == nil)
        HStack {
          Text(time(p.position))
          Slider(value: Binding(get: { p.position }, set: p.seek), in: 0...max(1, p.duration))
            .disabled(p.duration == 0).accessibilityLabel("Position")
          Text(time(p.duration))
        }.monospacedDigit().font(.callout)
        Image(systemName: "speaker.wave.2.fill")
        Slider(value: $p.volume).frame(width: 84).accessibilityLabel("Volume")
      }.padding(20).background(Color.white.opacity(0.045))
    }.background(Color(white: 0.095))
  }
  func tracks(_ rows: [Record]) -> some View {
    ScrollView {
      LazyVStack(spacing: 0) {
        if rows.isEmpty { Text("No tracks yet").foregroundStyle(.secondary) }
        ForEach(Array(rows.enumerated()), id: \.offset) { i, s in
          Button {
            p.queue = rows
            p.play(i)
          } label: {
            HStack(spacing: 14) {
              Text("\(i+1)").monospacedDigit().frame(width: 24)
              Text(s.label).fontWeight(.medium)
              Spacer()
              Text(s.artist ?? "").foregroundStyle(.secondary)
              Image(systemName: p.active?.id == s.id && p.playing ? "waveform" : "play.fill")
            }.lineLimit(1).padding(12).contentShape(Rectangle())
              .foregroundStyle(p.active?.id == s.id ? accent : Color.primary)
          }.buttonStyle(.plain)
          Divider()
        }
      }
    }
  }
}
