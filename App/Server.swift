import CryptoKit
import Foundation
import Security

struct Account: Codable {
  enum Mode: String, Codable { case password, apiKey }
  var base: String { didSet { if oldValue != base { clearSecrets() } } }
  var mode: Mode { didSet { if oldValue != mode { clearSecrets() } } }
  var username = "" { didSet { if oldValue != username { password = "" } } }
  var password = ""
  var key = ""
  mutating private func clearSecrets() {
    password = ""
    key = ""
  }
  init(base: String = "", username: String = "", password: String = "") {
    self.base = base
    mode = .password
    self.username = username
    self.password = password
  }
  init(base: String, key: String) {
    self.base = base
    mode = .apiKey
    self.key = key
  }
  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    let base = try values.decode(String.self, forKey: .base)
    switch try values.decodeIfPresent(Mode.self, forKey: .mode) ?? .apiKey {
    case .apiKey: self.init(base: base, key: try values.decode(String.self, forKey: .key))
    case .password:
      self.init(
        base: base, username: try values.decode(String.self, forKey: .username),
        password: try values.decode(String.self, forKey: .password))
    }
  }
  var ready: Bool {
    !base.isEmpty
      && (mode == .apiKey
        ? !key.isEmpty
        : !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty)
  }
  #if CHECK
    static let service = "com.wanony.bleets.check." + UUID().uuidString
  #elseif DEV
    static let service = "com.wanony.bleets.dev"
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
  func request(_ method: String, _ params: [String: String] = [:]) throws -> URLRequest {
    guard ready, var c = URLComponents(string: base, encodingInvalidCharacters: false),
      c.scheme?.lowercased() == "https", let host = c.host, !host.isEmpty,
      !host.contains("%"),
      host.first == "["
        || host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ label in
          !label.isEmpty && label.first != "-" && label.last != "-"
            && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
        }), c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
      (1...65535).contains(c.port ?? 443),
      !base.dropFirst(8).prefix(while: { $0 != "/" }).hasSuffix(":"),
      !c.path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }),
      !c.path.contains("\\"), method.allSatisfy({ $0.isLetter || $0.isNumber }),
      Set(params.keys).isDisjoint(with: ["apiKey", "u", "p", "s", "t", "v", "c", "f"])
    else { throw Failure.address }
    if !c.percentEncodedPath.hasSuffix("/") { c.percentEncodedPath += "/" }
    c.percentEncodedPath += "rest/" + method + ".view"
    guard let url = c.url else { throw Failure.address }
    var fields = params
    fields["v"] = "1.16.1"
    fields["c"] = "Bleets"
    fields["f"] = "json"
    switch mode {
    case .apiKey: fields["apiKey"] = key
    case .password:
      let salt = UUID().uuidString.replacingOccurrences(of: "-", with: "")
      fields["u"] = username
      fields["s"] = salt
      fields["t"] = Insecure.MD5.hash(data: Data((password + salt).utf8))
        .map { String(format: "%02x", $0) }.joined()
    }
    var form = URLComponents()
    form.queryItems = fields.map(URLQueryItem.init)
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.httpBody = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(
      using: .utf8)
    return request
  }
}
enum Failure: String, Error {
  case address = "Enter an HTTPS server address and sign-in details. Include any server path."
  case keychain = "Couldn’t access the login Keychain. Unlock it and try again."
  case rejected = "Request refused. Check your sign-in details and library access."
  case throttled = "Too many requests. Wait before trying again."
  case invalid = "Unexpected reply. Check the server path and API version."
  case network = "Can’t reach the server. Check the network, address and certificate."
  case audio = "Can’t play this track. Check the connection and audio format."
}
struct Record: Decodable, Identifiable {
  let id: String
  let name, title, artist, coverArt: String?
  let starred: String?
  let duration: Double?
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
  let cache = NSCache<NSString, NSData>()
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
    let request = try account.request(method, params)
    let cacheKey = params.sorted { $0.key < $1.key }.description as NSString
    if method == "getCoverArt", let hit = cache.object(forKey: cacheKey) { return hit as Data }
    let data: Data
    let response: URLResponse
    do { (data, response) = try await session.data(for: request) } catch { throw Failure.network }
    guard let http = response as? HTTPURLResponse else { throw Failure.invalid }
    guard http.statusCode == 200 else {
      if http.statusCode == 429 { throw Failure.throttled }
      if (300..<400).contains(http.statusCode) { throw Failure.address }
      throw [401, 403].contains(http.statusCode) ? Failure.rejected : Failure.network
    }
    if method == "getCoverArt",
      http.value(forHTTPHeaderField: "Cache-Control")?.lowercased().contains("no-store") != true
    {
      cache.setObject(data as NSData, forKey: cacheKey, cost: data.count)
    }
    return data
  }
  func records(_ method: String, _ mode: Int32, _ params: [String: String] = [:]) async throws
    -> [Record]
  {
    try decode(await data(method, params), mode)
  }
  func decode(_ data: Data, _ mode: Int32) throws -> [Record] {
    if mode == 0, (try? JSONSerialization.jsonObject(with: data)) == nil { throw Failure.invalid }
    var out = [UInt8](repeating: 0, count: data.count)
    let n = data.withUnsafeBytes {
      bleets_parse($0.bindMemory(to: UInt8.self).baseAddress, data.count, mode, &out, data.count)
    }
    if n == -1 { throw Failure.rejected }
    if n == -2 { return [] }
    guard n > 0 else { throw Failure.invalid }
    if mode == 0 { return [] }
    if mode == 4 {
      struct Group: Decodable { let artist: [Record] }
      return try JSONDecoder().decode([Group].self, from: Data(out.prefix(Int(n)))).flatMap(
        \.artist)
    }
    guard let rows = try? JSONDecoder().decode([Record].self, from: Data(out.prefix(Int(n)))) else {
      throw Failure.invalid
    }
    return rows
  }
}
