import AppKit
import Darwin

@MainActor private final class WakePipe {
  let readFd: Int32
  private let writeFd: Int32
  private var pending = false

  init() {
    var fds: [Int32] = [-1, -1]
    guard pipe(&fds) == 0 else {
      readFd = -1
      writeFd = -1
      return
    }
    for fd in fds {
      _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
      let flags = fcntl(fd, F_GETFL)
      if flags >= 0 { _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK) }
    }
    readFd = fds[0]
    writeFd = fds[1]
  }

  func signal() {
    guard writeFd >= 0, !pending else { return }
    pending = true
    var byte: UInt8 = 1
    _ = write(writeFd, &byte, 1)
  }

  func drain() {
    guard readFd >= 0 else { return }
    var buf = [UInt8](repeating: 0, count: 64)
    while read(readFd, &buf, buf.count) > 0 {}
    pending = false
  }
}

@MainActor private let player = Player()
@MainActor private var artwork = Artwork()
@MainActor private let wakePipe = WakePipe()
@MainActor let menuBar = MenuBarController(player: player)
@MainActor @_cdecl("desktop_art")
public func image(_ slot: Int, _ row: Int, _ dst: UnsafeMutablePointer<UInt8>, _ capacity: Int)
  -> Int
{
  if slot == -1 {
    guard capacity == 192 * 192 * 4,
      let context = CGContext(data: dst, width: 192, height: 192, bitsPerComponent: 8,
        bytesPerRow: 192 * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return -1 }
    context.clear(CGRect(x: 0, y: 0, width: 192, height: 192))
    context.translateBy(x: 0, y: 192)
    context.scaleBy(x: 1, y: -1)
    drawFangMark(
      in: context, size: 192, color: CGColor(red: 0.93, green: 0.13, blue: 0.24, alpha: 1))
    return 1
  }
  let p = player
  let record =
    slot >= 10
    ? (p.songs.indices.contains(row) ? p.songs[row] : nil)
    : slot == 9
      ? p.active : slot == 8 ? p.album : p.albums.indices.contains(row) ? p.albums[row] : nil
  artwork.request(slot, record?.coverArt, server: p.server)
  return artwork.copy(slot, to: dst, capacity: capacity)
}

@MainActor private var prompting = false

@MainActor @_cdecl("desktop_command")
public func command(_ op: Int64, _ index: Int64, _ bytes: UnsafePointer<UInt8>?, _ length: Int) {
  let p = player
  let i = Int(index)
  let text = String(decoding: UnsafeBufferPointer(start: bytes, count: length), as: UTF8.self)
  switch op {
  case 0:
    menuBar.mainWindow = NSApp.windows.first { $0.canBecomeMain && $0.sheetParent == nil }
    menuBar.installAppMenuItems()
    player.onPlaybackStateChange = {
      menuBar.scheduleSync()
      wakePipe.signal()
    }
    menuBar.syncNow()
    #if CHECK
      try! Account(base: Fixture.base, username: "demo", password: "previous").save()
      Task { await checkUI(p) }
    #endif
    p.restore()
  case 26: wakePipe.drain()
  case 12: address = text.trimmingCharacters(in: .whitespacesAndNewlines)
  case 13: signIn(text, api: i == 1)
  case 30:
    p.search = ""
    p.shelf = Player.Shelf(rawValue: i) ?? .albums
    p.load()
  case 31: p.load()
  case 32:
    if i == -1, let album = p.album {
      p.toggleStar(album, album: true)
    } else if p.songs.indices.contains(i) {
      p.toggleStar(p.songs[i], album: false)
    }
  case 2:
    p.shelf = .albums
    p.search = text
    p.load()
  case 3 where p.albums.indices.contains(i):
    if p.shelf == .artists {
      p.artist = p.albums[i]
      p.shelf = .artist
      p.load()
    } else {
      p.load(p.albums[i])
    }
  case 4 where p.songs.indices.contains(i):
    p.queue = p.songs
    p.play(i)
  case 5: p.play(i)
  case 6: p.toggle()
  case 7: p.advance(index)
  case 8: p.seek(min(p.duration, max(0, p.position + Double(i))))
  case 9: p.volume = min(1, max(0, p.volume + Float(i) / 10))
  case 14: p.seek(p.duration * Double(min(10000, max(0, i))) / 10000)
  case 15: p.volume = Float(min(10000, max(0, i))) / 10000
  case 10:
    address = ""
    issue = ""
    p.logout()
    if p.server == nil { artwork = Artwork() }
  case 11: p.load(p.album, refresh: true)
  default: break
  }
}

@MainActor @_cdecl("desktop_value")
public func value(_ field: Int64) -> Int64 {
  let p = player
  switch field {
  case 0: return p.server == nil ? 0 : p.album == nil ? 1 : 2
  case 1: return prompting || p.busy || p.loading ? 1 : 0
  case 2: return Int64(p.album == nil ? p.albums.count : p.songs.count)
  case 3: return Int64(p.queue.count)
  case 4: return Int64(p.current)
  case 5: return p.playing ? 1 : 0
  case 6: return Int64(p.position * 1000)
  case 7: return Int64(p.duration * 1000)
  case 8: return Int64((p.volume * 10000).rounded())
  case 10: return p.hasSavedAccount ? 1 : 0
  case 11: return p.account.mode == .apiKey ? 1 : 0
  #if CHECK
    case 18: return Int64(artwork.decodedCount)
    case 19: return Int64(artwork.failedCount)
    case 9: return handle
    case 12: return 1
  #endif
  case 13: return Int64(p.shelf.rawValue)
  case 14: return p.album.map { p.starred($0, album: true) } == true ? 1 : 0
  case 15: return p.saving != nil ? 1 : 0
  case 16: return p.saveFailed ? 1 : 0
  case 20: return Int64(p.songs.count)
  case 21: return p.favouriteTracksFailed ? 1 : 0
  case 22: return p.favouriteAlbumsFailed ? 1 : 0
  case 23: return p.busy ? 1 : 0
  case 24: return Int64(wakePipe.readFd)
  case 17: return artwork.loading ? 1 : 0
  case ...(-1):
    let i = Int(-field - 1)
    return p.songs.indices.contains(i) && p.starred(p.songs[i], album: false) ? 1 : 0
  case 100... where p.songs.indices.contains(Int(field - 100)):
    return p.songs[Int(field - 100)].id == p.active?.id ? 1 : 0
  default: return 0
  }
}

@MainActor @_cdecl("desktop_text")
public func label(_ field: Int64, _ index: Int64, _ dst: UnsafeMutablePointer<UInt8>, _ cap: Int)
  -> Int
{
  let p = player
  let rows = field == 2 ? p.queue : p.album == nil ? p.albums : p.songs
  let row = rows.indices.contains(Int(index)) ? rows[Int(index)] : nil
  func clock(_ t: Double) -> String { String(format: "%d:%02d", Int(t) / 60, Int(t) % 60) }
  let s: String
  switch field {
  case 0, 2: s = row?.label ?? ""
  case 1: s = row?.artist ?? ""
  case 3: s = p.album?.label ?? p.artist?.label ?? ""
  case 4: s = p.active?.label ?? "Nothing playing"
  case 5: s = clock(p.position)
  case 12: s = clock(p.duration)
  case 13: s = p.active?.artist ?? ""
  case 14: s = String(format: "%02d", Int(index) + 1)
  case 15: s = "Queue   \(p.queue.count)"
  case 16: s = "\(p.songs.count) tracks"
  case 17: s = p.queue.indices.contains(Int(index)) ? p.queue[Int(index)].artist ?? "" : ""
  case 20, 21, 22:
    if p.songs.indices.contains(Int(index)) {
      let song = p.songs[Int(index)]
      if field == 20 {
        s = song.label
      } else if field == 21 {
        s = song.artist ?? ""
      } else if let t = song.duration, t > 0, t < 1e9 {
        s = clock(t)
      } else {
        s = "—"
      }
    } else {
      s = ""
    }
  case 6: s = "\(Int((p.volume * 100).rounded()))%"
  case 7:
    s = !issue.isEmpty ? issue : p.error?.rawValue ?? (p.audioError ? Failure.audio.rawValue : "")
  case 8: s = p.album?.artist ?? ""
  case 10: s = p.account.base
  case 11: s = p.account.username
  #if CHECK
    case 9: s = shot
  #endif
  default: s = ""
  }
  let data = Array(s.utf8.prefix(cap))
  dst.update(from: data, count: data.count)
  return data.count
}

@MainActor private var address = ""
@MainActor private var issue = ""
@MainActor private func signIn(_ username: String, api: Bool) {
  guard !player.busy, !prompting, player.server == nil,
    let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible && $0.canBecomeKey })
  else { return }
  guard !address.isEmpty, api || !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  else {
    issue = api ? "Enter an HTTPS address." : "Enter an HTTPS address and username."
    return
  }
  let base = address
  issue = ""
  prompting = true
  let prompt = NSAlert()
  prompt.messageText = api ? "Enter API key" : "Enter password"
  prompt.informativeText = "Bleets saves your login in Keychain after the server accepts it."
  let secret = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 28))
  secret.setAccessibilityLabel(api ? "API key" : "Password")
  prompt.accessoryView = secret
  prompt.window.initialFirstResponder = secret
  prompt.addButton(withTitle: "Connect")
  prompt.addButton(withTitle: "Cancel")
  prompt.beginSheetModal(for: window) { result in
    defer {
      secret.stringValue = ""
      prompting = false
    }
    guard result == .alertFirstButtonReturn else { return }
    guard !secret.stringValue.isEmpty else {
      issue = "Enter a value to connect."
      return
    }
    player.account =
      api
      ? Account(base: base, key: secret.stringValue)
      : Account(base: base, username: username, password: secret.stringValue)
    player.connect()
  }
}
