import AVFoundation
import SwiftUI

@MainActor final class Player: NSObject, ObservableObject, AVAudioPlayerDelegate {
  @Published var server: Server?
  @Published var account = Account()
  @Published var hasSavedAccount = false
  @Published var busy = false
  @Published var error: Failure?
  @Published var albums: [Record] = []
  @Published var album: Record?
  @Published var songs: [Record] = []
  @Published var search = ""
  @Published var queue: [Record] = []
  @Published var current = -1
  @Published var playing = false
  @Published var loading = false
  @Published var position = 0.0
  @Published var duration = 0.0
  @Published var volume: Float = 0.35 { didSet { audio?.volume = volume } }
  @Published var audioError = false
  var audio: AVAudioPlayer?
  var fetch, playTask: Task<Void, Never>?
  var timer: Timer?
  var pages = [String: (Date, [Record])]()
  var active: Record? { queue.indices.contains(current) ? queue[current] : nil }
  func restore() {
    #if CHECK && !BLOOD_DESKTOP
      Task { await verify(self) }
    #else
      do {
        if let saved = try Account.read() {
          hasSavedAccount = true
          account = saved
          connect()
        }
      } catch { self.error = .keychain }
    #endif
  }
  func connect() {
    guard !busy else { return }
    busy = true
    error = nil
    let candidate = Server(account)
    fetch = Task {
      defer { if server == nil { busy = false } }
      do {
        _ = try await candidate.records("ping", 0)
        try Task.checkCancellation()
        try candidate.account.save()
        hasSavedAccount = true
        busy = false
        server = candidate
        account = Account()
        load()
      } catch { if !Task.isCancelled { self.error = error as? Failure ?? .network } }
    }
  }
  func logout() {
    do {
      try Account.forget()
      hasSavedAccount = false
    } catch {
      self.error = .keychain
      return
    }
    fetch?.cancel()
    stop()
    current = -1
    queue = []
    albums = []
    songs = []
    pages = [:]
    album = nil
    account = Account()
    server = nil
    search = ""
    busy = false
    error = nil
  }
  func load(_ detail: Record? = nil, refresh: Bool = false) {
    guard let server else { return }
    fetch?.cancel()
    album = detail
    songs = []
    error = nil
    busy = true
    let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
    let key = detail.map { "album/" + $0.id } ?? "list/" + q
    if detail == nil { albums = [] }
    fetch = Task {
      defer { if !Task.isCancelled { busy = false } }
      do {
        let rows: [Record]
        if !refresh, let (date, hit) = pages[key],
          bleets_fresh(Int64(-date.timeIntervalSinceNow), !q.isEmpty)
        {
          rows = hit
        } else {
          if let detail {
            rows = try await server.records("getAlbum", 2, ["id": detail.id])
          } else if q.isEmpty {
            rows = try await server.records("getAlbumList2", 1, ["type": "newest", "size": "100"])
          } else {
            try await Task.sleep(for: .milliseconds(250))
            rows = try await server.records(
              "search3", 3, ["query": q, "albumCount": "100", "songCount": "0", "artistCount": "0"])
          }
          try Task.checkCancellation()
          if pages.count >= 24 { pages.removeAll() }
          pages[key] = (Date(), rows)
        }
        if detail == nil { albums = rows } else { songs = rows }
      } catch { if !Task.isCancelled { self.error = error as? Failure ?? .network } }
    }
  }
  func stop() {
    playTask?.cancel()
    timer?.invalidate()
    audio?.stop()
    audio = nil
    playing = false
    loading = false
    audioError = false
    position = 0
    duration = 0
  }
  func play(_ i: Int) {
    guard queue.indices.contains(i), let server else { return }
    stop()
    current = i
    loading = true
    let track = queue[i]
    playTask = Task {
      defer { if !Task.isCancelled { loading = false } }
      do {
        let bytes = try await server.data("stream", ["id": track.id])
        try Task.checkCancellation()
        let player = try AVAudioPlayer(data: bytes)
        player.volume = volume
        player.delegate = self
        audio = player
        duration = player.duration
        toggle()
      } catch { if !Task.isCancelled { audioError = true } }
    }
  }
  func toggle() {
    guard let audio else {
      if active != nil { play(current) }
      return
    }
    timer?.invalidate()
    if playing {
      audio.pause()
      playing = false
      position = audio.currentTime
    } else {
      playing = audio.play()
      audioError = !playing
      if playing {
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
          MainActor.assumeIsolated { self?.position = self?.audio?.currentTime ?? 0 }
        }
      }
    }
  }
  func seek(_ value: Double) {
    audio?.currentTime = value
    position = value
  }
  func advance(_ delta: Int64) {
    let i = Int(bleets_step(Int64(current), Int64(queue.count), delta))
    if i >= 0 {
      play(i)
    } else {
      stop()
      current = -1
    }
  }
  nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    Task { @MainActor in
      guard self.audio === player else { return }
      if flag {
        self.advance(1)
      } else {
        self.stop()
        self.audioError = true
      }
    }
  }
}
