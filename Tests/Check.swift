import Cocoa
import CryptoKit

final class Fixture: URLProtocol {
  static var offline = true
  static var status = 200
  static var reply: String?
  static var salts = Set<String>()
  static var requests = 0
  static var searches = 0
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}
  override func startLoading() {
    let url = request.url!
    precondition(url.path.hasPrefix("/music/rest/") && url.host == "fixture.invalid")
    Self.requests += 1
    precondition(request.httpMethod == "POST" && url.query == nil)
    precondition(
      request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
    var bytes = request.httpBody ?? Data()
    if let input = request.httpBodyStream {
      input.open()
      defer { input.close() }
      var buffer = [UInt8](repeating: 0, count: 4096)
      while true {
        let count = input.read(&buffer, maxLength: buffer.count)
        if count <= 0 { break }
        bytes.append(contentsOf: buffer.prefix(count))
      }
    }
    let encoded = String(decoding: bytes, as: UTF8.self)
    precondition(!encoded.contains("+"))
    var form = URLComponents()
    form.percentEncodedQuery = encoded
    let query = form.queryItems!
    let fields = Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value!) })
    precondition(fields["p"] == nil)
    if let salt = fields["s"] {
      precondition(salt.count >= 6 && Self.salts.insert(salt).inserted)
      precondition(fields["u"] == "test+&=é" && fields["apiKey"] == nil)
      let token = Insecure.MD5.hash(data: Data(("fixture +&密" + salt).utf8)).description
      precondition(token.hasSuffix(fields["t"]!) && fields["t"]!.count == 32)
    } else {
      precondition(fields["apiKey"] == "check+only" && fields["u"] == nil && fields["t"] == nil)
    }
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
      Self.reply.map { Data($0.utf8) }
      ?? (url.lastPathComponent == "stream.view"
        ? Self.noise() : Data("{\"subsonic-response\":{\"status\":\"ok\"\(body)}}".utf8))
    client!.urlProtocol(
      self,
      didReceive: HTTPURLResponse(
        url: url, statusCode: Self.status, httpVersion: nil, headerFields: nil)!,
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
  p.account.mode = .apiKey
  await wait(350)
  capture("connect-key")
  let base = "https://fixture.invalid/music"
  let password = Account(base: base, username: "test+&=é", password: "fixture +&密")
  for address in [
    "http://host", "https://", "https://user@host", "https://host?q", "https://host#x",
    "https://host:65536", "https://bad..host", "https://host/%2e%2e", "https://host/%zz",
  ] {
    precondition((try? Account(base: address, key: "x").request("ping")) == nil)
  }
  let server = Server(password)
  let ping = try! password.request("ping")
  let delegate = server.session.delegate as! Direct
  for target in ["http://fixture.invalid/music", "https://other.invalid"] {
    let redirect = HTTPURLResponse(
      url: ping.url!, statusCode: 307, httpVersion: nil,
      headerFields: ["Location": target])!
    let next = URLRequest(url: URL(string: target)!)
    let refused: Bool = await withCheckedContinuation { result in
      delegate.urlSession(
        server.session, task: server.session.dataTask(with: ping),
        willPerformHTTPRedirection: redirect, newRequest: next
      ) {
        result.resume(returning: $0 == nil)
      }
    }
    precondition(refused)
  }
  var changed = password
  changed.base = "https://other.invalid"
  precondition(!changed.ready)
  changed = password
  changed.mode = .apiKey
  precondition(changed.password.isEmpty && !changed.ready)
  let legacy = Data(#"{"base":"https://fixture.invalid/music","key":"check+only"}"#.utf8)
  var entry = Account.query
  entry[kSecValueData as String] = legacy
  precondition(SecItemAdd(entry as CFDictionary, nil) == errSecSuccess)
  p.account = try! Account.read()!
  precondition(p.account.mode == .apiKey)
  try! p.account.save()
  let restored = try! Account.read()
  try! Account.forget()
  let removed = try! Account.read()
  precondition(restored?.key == p.account.key && restored?.base == p.account.base && removed == nil)
  p.connect()
  await p.fetch?.value
  precondition(p.error == .network && p.server == nil)
  Fixture.offline = false
  for (status, reply, failure) in [
    (200, #"{"subsonic-response":{"status":"failed","error":{"code":44}}}"#, Failure.rejected),
    (401, "", .rejected), (403, "", .rejected), (429, "", .throttled),
    (302, "", .address), (200, "{}", .invalid),
    (200, #"{"subsonic-response":{"status":"ok"}}junk"#, .invalid),
    (200, #"{"subsonic-response":{"status":"failed","error":{"code":40}}}"#, .rejected),
  ] {
    Fixture.status = status
    Fixture.reply = reply
    let count = Fixture.requests
    p.connect()
    await p.fetch?.value
    let saved = try! Account.read()
    precondition(
      Fixture.requests == count + 1 && p.server == nil && saved == nil && p.error == failure)
    p.account = password
  }
  Fixture.status = 200
  Fixture.reply = nil
  p.account = restored!
  p.connect()
  await p.fetch?.value
  await p.fetch?.value
  precondition(p.server?.account.mode == .apiKey)
  p.logout()
  p.account = password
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
  let saved = try! Account.read()
  precondition(saved?.password == password.password && saved?.username == password.username)
  p.logout()
  let empty = try! Account.read()
  precondition(empty == nil && p.server == nil && Fixture.salts.count > 8)
  print(
    "PASS: POST credentials, fresh salts, legacy API key, failed ping, 401/403/429, retry, disconnect"
  )
  print(
    "PASS: isolated Keychain, reconnect, search cancellation/cache, album, playback clock, pause, seek, resume, queue"
  )
  NSApp.terminate(nil)
}
