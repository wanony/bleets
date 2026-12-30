import Foundation
import ImageIO

@MainActor final class Artwork {
  nonisolated static let size = 192
  private var slots = [Int: String]()
  private var pending = [String: Task<Void, Never>]()
  private var ready = [String: Data]()
  private var failed = Set<String>()
  private var dirty = Set<Int>()
  #if CHECK
    var decodedCount: Int { ready.count }
    var failedCount: Int { failed.count }
  #endif
  var loading: Bool { !pending.isEmpty }

  func request(_ slot: Int, _ id: String?, server: Server?) {
    if slots[slot] != id {
      slots[slot] = id
      dirty.insert(slot)
      let visible = Set(slots.values)
      ready = ready.filter { visible.contains($0.key) }
      failed.formIntersection(visible)
    }
    guard let id, !id.isEmpty, let server, ready[id] == nil, !failed.contains(id),
      pending[id] == nil, pending.count < 3
    else { return }
    pending[id] = Task { [weak self] in
      let data = try? await server.data(
        "getCoverArt", ["id": id, "size": String(Self.size), "square": "true"])
      let pixels = await Self.decode(data)
      guard let self else { return }
      pending[id] = nil
      guard slots.values.contains(id) else { return }
      if let pixels { ready[id] = pixels } else { failed.insert(id) }
      for (slot, key) in slots where key == id { dirty.insert(slot) }
    }
  }

  func copy(_ slot: Int, to dst: UnsafeMutablePointer<UInt8>, capacity: Int) -> Int {
    guard dirty.remove(slot) != nil else { return 0 }
    guard let key = slots[slot], let bytes = ready[key], bytes.count == capacity else { return -1 }
    bytes.copyBytes(to: dst, count: capacity)
    return 1
  }

  private nonisolated static func decode(_ data: Data?) async -> Data? {
    guard let data, data.count <= 4_194_304,
      let src = CGImageSourceCreateWithData(data as CFData, nil)
    else { return nil }
    let side = size
    let options =
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: side,
      ] as CFDictionary
    guard let image = CGImageSourceCreateThumbnailAtIndex(src, 0, options) else { return nil }
    var bytes = Data(count: side * side * 4)
    let ok = bytes.withUnsafeMutableBytes { ptr -> Bool in
      guard
        let ctx = CGContext(
          data: ptr.baseAddress, width: side, height: side, bitsPerComponent: 8,
          bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
      return true
    }
    return ok ? bytes : nil
  }
}
