import Cocoa

final class Fixture: URLProtocol {
  static var offline = true
  static var searches = 0
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}
  override func startLoading() {
    let url = request.url!
    precondition(url.path.hasPrefix("/music/rest/") && url.host == "fixture.invalid")
    let query = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
    precondition(
      query.contains(URLQueryItem(name: "apiKey", value: "check+only"))
        && !query.contains { $0.name == "u" })
    if Self.offline {
      client!.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
      return
    }
    let albums = #"{"album":[{"id":"a","name":"Audio check","artist":"Local test signal"}]}"#
    var body = ""
    switch url.lastPathComponent {
    case "ping.view": break
    case "getAlbumList2.view": body = ",\"albumList2\":" + albums
    case "search3.view":
      Self.searches += 1
      precondition(query.contains(URLQueryItem(name: "query", value: "audio")))
      body = ",\"searchResult3\":" + albums
    case "getAlbum.view":
      body =
        #","album":{"song":[{"id":"1","title":"Channel check 01","artist":"Local test signal"},{"id":"2","title":"Channel check 02","artist":"Local test signal"}]}"#
    case "stream.view": break
    default: fatalError()
    }
    let data =
      url.lastPathComponent == "stream.view"
      ? Self.noise() : Data("{\"subsonic-response\":{\"status\":\"ok\"\(body)}}".utf8)
    client!.urlProtocol(
      self,
      didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
      cacheStoragePolicy: .notAllowed)
    client!.urlProtocol(self, didLoad: data)
    client!.urlProtocolDidFinishLoading(self)
  }
  static func noise() -> Data {
    var data = Data("RIFF".utf8)
    func put<T: FixedWidthInteger>(_ x: T) {
      withUnsafeBytes(of: x.littleEndian) { data.append(contentsOf: $0) }
    }
    let n: UInt32 = 16000 * 12
    put(n + 36)
    data.append(contentsOf: "WAVEfmt ".utf8)
    put(UInt32(16))
    put(UInt16(1))
    put(UInt16(1))
    put(UInt32(8000))
    put(UInt32(16000))
    put(UInt16(2))
    put(UInt16(16))
    data.append(contentsOf: "data".utf8)
    put(n)
    var state: UInt32 = 9
    for _ in 0..<n / 2 {
      state = state &* 1_664_525 &+ 1_013_904_223
      put(Int16(state >> 24) - 128)
    }
    return data
  }
}
@MainActor func verify(_ p: Player) async {
  func wait(_ ms: Int) async { try! await Task.sleep(for: .milliseconds(ms)) }
  func capture(_ name: String) {
    let v = NSApp.windows.first { $0.isVisible && $0.frame.width >= 800 }!.contentView!
    let bitmap = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: bitmap)
    try! bitmap.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: "build/" + name + ".png"))
  }
  await wait(650)
  capture("connect")
  p.account = Account(base: "https://fixture.invalid/music", key: "check+only")
  try! p.account.save()
  let restored = try! Account.read()
  try! Account.forget()
  let removed = try! Account.read()
  precondition(restored?.key == p.account.key && restored?.base == p.account.base && removed == nil)
  p.connect()
  await p.fetch?.value
  precondition(p.error == .network && p.server == nil)
  Fixture.offline = false
  p.connect()
  await p.fetch?.value
  await p.fetch?.value
  precondition(p.albums.count == 1)
  await wait(400)
  capture("grid")
  p.search = "a"
  p.load()
  p.search = "audio"
  p.load()
  await p.fetch?.value
  p.load()
  await p.fetch?.value
  precondition(Fixture.searches == 1)
  p.load(p.albums[0])
  await p.fetch?.value
  precondition(p.songs.count == 2)
  await wait(500)
  capture("album")
  p.queue = p.songs
  p.play(0)
  await p.playTask?.value
  await wait(1700)
  precondition(p.playing && p.position > 1)
  capture("playing")
  p.toggle()
  let paused = p.audio!.currentTime
  await wait(500)
  precondition(!p.playing && abs(p.audio!.currentTime - paused) < 0.05)
  p.seek(7)
  await wait(400)
  capture("paused")
  p.toggle()
  await wait(700)
  precondition(p.position > 7.2)
  p.seek(11.7)
  await wait(1200)
  precondition(p.current == 1 && p.playing)
  p.advance(-1)
  await p.playTask?.value
  precondition(p.current == 0 && p.playing)
  p.advance(1)
  await p.playTask?.value
  precondition(p.current == 1)
  p.advance(1)
  precondition(!p.playing && p.current == -1)
  print(
    "PASS: isolated Keychain, reconnect, search cancellation/cache, album, playback clock, pause, seek, resume, queue"
  )
  NSApp.terminate(nil)
}
