import AppKit
import CryptoKit
import Foundation

final class Fixture: URLProtocol {
  static let base = "https://fixture.invalid/music"
  static var pings = 0
  static var albumStar = false
  static var brokenSection = ""
  static var mixed = false
  static var songStar = false
  static var rejectNext = false
  static let lock = NSLock()
  static var requests = [String: Int]()
  static func hits(_ id: String) -> Int { lock.withLock { requests[id, default: 0] } }
  static func cover(_ i: Int) -> Data {
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: 192, pixelsHigh: 192,
      bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false,
      colorSpaceName: .deviceRGB, bytesPerRow: 576, bitsPerPixel: 24)!
    let palettes = [
      (244, 90, 63), (68, 163, 189), (200, 170, 218), (242, 198, 94), (160, 178, 114),
      (240, 145, 95), (99, 96, 190), (120, 187, 160),
    ]
    let rgb = palettes[i % 8]
    for y in 0..<192 {
      for x in 0..<192 {
        let u = Double(x - 96) / 96
        let v = Double(y - 96) / 96
        let angle = Double(i) * 0.65
        let t = u * cos(angle) + v * sin(angle)
        let h = v * cos(angle) - u * sin(angle)
        let wave = sin(5 * t + Double(i)) * 0.23
        let d = hypot(t + 0.32, h + 0.22)
        let light: Double
        switch i % 4 {
        case 0:
          light = d < 0.48 ? 1.25 : h > wave ? 0.28 + 0.14 * cos(50 * (h - wave)) : 0.85 - 0.24 * h
        case 1: light = 0.56 + 0.42 * sin(14 * h + 5 * sin(t * 3 + h))
        case 2: light = sin(27 * d) > 0 ? 0.98 : 0.24
        default: light = abs(t) < 0.26 || abs(h) < 0.26 ? 0.95 : 0.28 + 0.16 * cos(22 * t)
        }
        let px = bitmap.bitmapData! + 576 * y + x * 3
        px[0] = UInt8(clamping: Int(Double(rgb.0) * light) + 8)
        px[1] = UInt8(clamping: Int(Double(rgb.1) * light) + 8)
        px[2] = UInt8(clamping: Int(Double(rgb.2) * light) + 12)
      }
    }
    return bitmap.representation(using: .png, properties: [:])!
  }
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}
  override func startLoading() {
    guard let url = request.url, url.host == "fixture.invalid" else {
      client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
      return
    }
    let names = [
      "Afterglow", "Low Tide", "Intervals", "Paper Moon", "Soft Focus", "Overland", "Daybreak",
      "North Sea", "Static", "West Pier",
    ]
    let artists = ["Studio A", "Inlet", "Room 03", "Arc Light"]
    var form = URLComponents(url: url, resolvingAgainstBaseURL: false)!
    if request.httpMethod == "POST" {
      var body = request.httpBody ?? Data()
      if let stream = request.httpBodyStream {
        stream.open()
        defer { stream.close() }
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
          let count = stream.read(&buffer, maxLength: buffer.count)
          guard count > 0 else { break }
          body.append(buffer, count: count)
        }
      }
      form.percentEncodedQuery = String(decoding: body, as: UTF8.self)
    }
    let params = form.queryItems ?? []
    func param(_ name: String) -> String {
      params.first { $0.name == name }?.value ?? ""
    }
    precondition(request.httpMethod == "POST" && url.query == nil && param("c") == "Bleets")
    precondition(param("p").isEmpty && param("u") == "demo" && !param("s").isEmpty)
    let token = Insecure.MD5.hash(data: Data(("correct" + param("s")).utf8))
      .map { String(format: "%02x", $0) }.joined()
    let accepted = param("t") == token
    func album(_ i: Int) -> [String: String] {
      var row = ["id": String(i), "name": names[i], "artist": artists[i % 4]]
      if i != 7 { row["coverArt"] = "art-\(i)" }
      if i == 0 && Self.albumStar { row["starred"] = "2026-01-01T00:00:00Z" }
      return row
    }
    func songs(_ i: Int) -> [[String: String]] {
      (1...4).map { n in
        let title =
          (i == 0 && n == 4)
          ? "Afterglow / Extended Signal Calibration Study (Midnight Studio Take)"
          : "\(names[i])  /  Test \(n)"
        var row = [
          "id": "\(i)-\(n)", "title": title, "artist": artists[i % 4],
          "coverArt": "art-\(i)",
        ]
        if i == 0 && n == 1 && Self.songStar { row["starred"] = "2026-01-01T00:00:00Z" }
        return row
      }
    }
    var body: [String: Any] = ["status": "ok"]
    switch url.lastPathComponent {
    case "ping.view":
      Self.pings += 1
      precondition((try! Account.read())?.password == "previous")
      if !accepted { body = ["status": "failed", "error": ["code": 40]] }
    case "stream.view": precondition(accepted)

    case "getCoverArt.view":
      precondition(accepted && param("size") == "192" && param("square") == "true")
      let id = param("id")
      Self.lock.withLock { Self.requests[id, default: 0] += 1 }
      let i = Int(id.dropFirst(4))!
      let data = i == 6 ? Data("invalid".utf8) : Self.cover(i)
      client?.urlProtocol(
        self,
        didReceive: HTTPURLResponse(
          url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
        cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: data)
      client?.urlProtocolDidFinishLoading(self)
      return
    case "getAlbumList2.view", "search3.view":
      precondition(accepted && (try! Account.read())?.password == "correct")
      let q = param("query")
      let indices = param("type") == "recent" ? [2, 0] : Array(names.indices)
      let albums = indices.filter { q.isEmpty || names[$0].localizedCaseInsensitiveContains(q) }
        .map(album)
      body[q.isEmpty ? "albumList2" : "searchResult3"] = ["album": albums]
    case "getAlbum.view": body["album"] = ["song": songs(Int(param("id"))!)]
    case "getArtists.view":
      body["artists"] = ["index": [["artist": [["id": "aa", "name": "Studio A"]]]]]
    case "getArtist.view": body["artist"] = ["album": [album(0), album(4)]]
    case "getPlaylists.view":
      body["playlists"] = ["playlist": [["id": "list", "name": "Signal tests"]]]
    case "getPlaylist.view": body["playlist"] = ["entry": songs(1)]
    case "getStarred2.view":
      precondition(accepted)
      var albums = Self.albumStar ? [album(0)] : []
      var tracks = Self.songStar ? [songs(0)[0]] : []
      if Self.mixed {
        albums += [1, 2, 3, 4, 5].map(album)
        for i in [2, 4, 6, 3, 5, 1, 7, 8, 9, 2, 3, 4, 5] {
          var row = songs(i)[tracks.count / 5]
          row["starred"] = "2026-01-01T00:00:00Z"
          if i == 7 { row["coverArt"] = nil }
          tracks.append(row)
        }
      }
      var sections: [String: Any] = [
        "album": albums,
        "song": tracks.map { row -> [String: Any] in
          var track: [String: Any] = row
          track["duration"] = 12
          return track
        },
      ]

      if !Self.brokenSection.isEmpty { sections[Self.brokenSection] = "invalid" }
      body["starred2"] = sections
    case "star.view", "unstar.view":
      precondition(accepted)
      if Self.rejectNext {
        Thread.sleep(forTimeInterval: 0.35)
        Self.rejectNext = false
        body = ["status": "failed", "error": ["code": 50]]
      } else if param("albumId") == "0" {
        Self.albumStar = url.lastPathComponent == "star.view"
      } else {
        precondition(param("id") == "0-1")
        Self.songStar = url.lastPathComponent == "star.view"
      }
    default:
      client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
      return
    }
    let data =
      url.lastPathComponent == "stream.view"
      ? Self.noise() : try! JSONSerialization.data(withJSONObject: ["subsonic-response": body])
    client?.urlProtocol(
      self,
      didReceive: HTTPURLResponse(
        url: url, statusCode: 200,
        httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: data)
    client?.urlProtocolDidFinishLoading(self)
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
