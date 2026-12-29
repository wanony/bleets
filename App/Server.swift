import Foundation
import Security

struct Account: Codable {
  var base = ""
  var key = ""
  #if CHECK
    static let service = "com.wanony.bleets.check." + UUID().uuidString
  #else
    static let service = "com.wanony.bleets"
  #endif
  static let query: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: service,
    kSecAttrAccount as String: "primary",
  ]
  static func read() throws -> Account? {
    var q = query
    q[kSecReturnData as String] = true
    var result: CFTypeRef?
    let status = SecItemCopyMatching(q as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let data = result as? Data,
      let account = try? JSONDecoder().decode(Self.self, from: data)
    else { throw Failure.keychain }
    return account
  }
  func save() throws {
    var q = Self.query
    let data = try JSONEncoder().encode(self)
    q[kSecValueData as String] = data
    q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    let status = SecItemAdd(q as CFDictionary, nil)
    if status == errSecDuplicateItem {
      guard
        SecItemUpdate(Self.query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
          == errSecSuccess
      else { throw Failure.keychain }
    } else if status != errSecSuccess {
      throw Failure.keychain
    }
  }
  static func forget() throws {
    let status = SecItemDelete(query as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain }
  }
  func url(_ method: String, _ params: [String: String]) throws -> URL {
    guard var c = URLComponents(string: base), c.scheme?.lowercased() == "https",
      c.host?.isEmpty == false, c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
      !key.isEmpty
    else { throw Failure.address }
    if !c.percentEncodedPath.hasSuffix("/") { c.percentEncodedPath += "/" }
    c.percentEncodedPath += "rest/" + method + ".view"
    c.queryItems =
      (["v": "1.16.1", "c": "Bleets", "f": "json", "apiKey": key].merging(params) { a, _ in a })
      .map(URLQueryItem.init)
    c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    guard let url = c.url else { throw Failure.address }
    return url
  }
}
enum Failure: String, Error {
  case address = "Enter an HTTPS server address and API key. Include any server path."
  case keychain = "Couldn’t access the login Keychain. Unlock it and try again."
  case rejected = "Request refused. Check your API key, server support and library access."
  case invalid = "Unexpected reply. Check the server path and API version."
  case network = "Can’t reach the server. Check the network, address and certificate."
  case audio = "Can’t play this track. Check the connection and audio format."
}
struct Record: Decodable, Identifiable {
  let id: String
  let name, title, artist, coverArt: String?
  var label: String { name ?? title ?? "Untitled" }
}
final class Direct: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
}
final class Server {
  let account: Account
  let session: URLSession
  let cache = NSCache<NSURL, NSData>()
  init(_ account: Account) {
    self.account = account
    let config = URLSessionConfiguration.ephemeral
    config.urlCache = nil
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.timeoutIntervalForRequest = 20
    #if CHECK
      config.protocolClasses = [Fixture.self]
    #endif
    session = URLSession(configuration: config, delegate: Direct(), delegateQueue: nil)
    cache.totalCostLimit = 24 * 1024 * 1024
  }
  deinit { session.invalidateAndCancel() }
  func data(_ method: String, _ params: [String: String] = [:]) async throws -> Data {
    let url = try account.url(method, params)
    if method == "getCoverArt", let hit = cache.object(forKey: url as NSURL) { return hit as Data }
    let (data, response) = try await session.data(from: url)
    guard let http = response as? HTTPURLResponse else { throw Failure.invalid }
    guard http.statusCode == 200 else {
      throw [401, 403].contains(http.statusCode) ? Failure.rejected : Failure.network
    }
    if method == "getCoverArt" {
      cache.setObject(data as NSData, forKey: url as NSURL, cost: data.count)
    }
    return data
  }
  func records(_ method: String, _ mode: Int32, _ params: [String: String] = [:]) async throws
    -> [Record]
  {
    let data = try await data(method, params)
    var out = [UInt8](repeating: 0, count: data.count)
    let n = data.withUnsafeBytes {
      bleets_parse($0.bindMemory(to: UInt8.self).baseAddress, data.count, mode, &out, data.count)
    }
    if n == -1 { throw Failure.rejected }
    if n == -2 { return [] }
    guard n > 0 else { throw Failure.invalid }
    if mode == 0 { return [] }
    guard let rows = try? JSONDecoder().decode([Record].self, from: Data(out.prefix(Int(n)))) else {
      throw Failure.invalid
    }
    return rows
  }
}
