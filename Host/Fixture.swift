import CryptoKit
import Foundation

final class Fixture: URLProtocol {
  static let base = "https://fixture.invalid/music"
  static var pings = 0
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
      "North Sea",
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
    var body: [String: Any] = ["status": "ok"]
    switch url.lastPathComponent {
    case "ping.view":
      Self.pings += 1
      precondition((try! Account.read())?.password == "previous")
      if !accepted { body = ["status": "failed", "error": ["code": 40]] }
    case "stream.view": precondition(accepted)

    case "getAlbumList2.view", "search3.view":
      precondition(accepted && (try! Account.read())?.password == "correct")
      let q = param("query")
      let albums = names.indices.filter {
        q.isEmpty || names[$0].localizedCaseInsensitiveContains(q)
      }
      .map { ["id": String($0), "name": names[$0], "artist": artists[$0 % 4]] }
      body[q.isEmpty ? "albumList2" : "searchResult3"] = ["album": albums]
    case "getAlbum.view":
      let i = Int(param("id"))!
      body["album"] = [
        "song": (1...4).map {
          ["id": "\(i)-\($0)", "title": "\(names[i])  /  Test \($0)", "artist": artists[i % 4]]
        }
      ]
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
