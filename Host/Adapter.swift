import AppKit

@MainActor private var player = Player()
@MainActor func verify(_ p: Player) async { preconditionFailure("No restore in preview") }

@MainActor @_cdecl("desktop_command")
public func command(_ op: Int64, _ index: Int64, _ bytes: UnsafePointer<UInt8>?, _ length: Int) {
  let p = player
  let i = Int(index)
  let text = String(decoding: UnsafeBufferPointer(start: bytes, count: length), as: UTF8.self)
  switch op {
  case 0: if CommandLine.arguments.contains("--check") { Task { await checkUI(p) } }
  case 12: address = text
  case 13: signIn(text, api: i == 1)
  case 1:
    issue = ""
    p.server = Server(Account(base: "https://fixture.invalid/music", key: "local"))
    p.load()
  case 2:
    p.search = text
    p.load()
  case 3 where p.albums.indices.contains(i): p.load(p.albums[i])
  case 4 where p.songs.indices.contains(i):
    p.queue = p.songs
    p.play(i)
  case 5: p.play(i)
  case 6: p.toggle()
  case 7: p.advance(index)
  case 8: p.seek(min(p.duration, max(0, p.position + Double(i))))
  case 9: p.volume = min(1, max(0, p.volume + Float(i) / 10))
  case 10:
    address = ""
    issue = ""
    p.fetch?.cancel()
    p.stop()
    player = Player()
  case 11: p.load(p.album, refresh: true)
  default: break
  }
}

@MainActor @_cdecl("desktop_value")
public func value(_ field: Int64) -> Int64 {
  let p = player
  switch field {
  case 0: return p.server == nil ? 0 : p.album == nil ? 1 : 2
  case 1: return p.busy || p.loading ? 1 : 0
  case 2: return Int64(p.album == nil ? p.albums.count : p.songs.count)
  case 3: return Int64(p.queue.count)
  case 4: return Int64(p.current)
  case 5: return p.playing ? 1 : 0
  case 6: return Int64(p.position * 1000)
  case 7: return Int64(p.duration * 1000)
  case 8: return Int64(p.album?.id ?? "") ?? 0
  case 9: return handle
  case 100... where p.albums.indices.contains(Int(field - 100)):
    return Int64(p.albums[Int(field - 100)].id) ?? 0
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
  case 3: s = p.album?.label ?? "Recently added"
  case 4: s = p.active?.label ?? "Nothing playing"
  case 5: s = "\(clock(p.position))   /   \(clock(p.duration))"
  case 6: s = "\(Int((p.volume * 100).rounded()))%"
  case 7:
    s = !issue.isEmpty ? issue : p.error?.rawValue ?? (p.audioError ? Failure.audio.rawValue : "")
  case 8: s = p.album?.artist ?? ""
  case 9: s = shot
  default: s = ""
  }
  let data = Array(s.utf8.prefix(cap))
  dst.update(from: data, count: data.count)
  return data.count
}

@MainActor private var address = ""
@MainActor private var issue = ""
@MainActor private func signIn(_ username: String, api: Bool) {
  guard address == "https://fixture.invalid/music", api || !username.isEmpty else {
    issue = "Use https://fixture.invalid/music and test details."
    return
  }
  let prompt = NSAlert()
  prompt.messageText = api ? "Test API key" : "Test password"
  prompt.informativeText = "Enter any fictional value. Offline preview only."
  let secret = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 28))
  prompt.accessoryView = secret
  prompt.window.initialFirstResponder = secret
  prompt.addButton(withTitle: "Connect")
  prompt.addButton(withTitle: "Cancel")
  defer { secret.stringValue = "" }
  guard prompt.runModal() == .alertFirstButtonReturn else { return }
  guard !secret.stringValue.isEmpty else {
    issue = "Enter a test value."
    return
  }
  command(1, 0, nil, 0)
}
