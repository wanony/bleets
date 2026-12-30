import AVFoundation
import SwiftUI

@MainActor final class Player: NSObject, ObservableObject, AVAudioPlayerDelegate {
  var onPlaybackStateChange: (() -> Void)?
  @Published var server: Server? { didSet { onPlaybackStateChange?() } }
  @Published var account = Account()
  @Published var hasSavedAccount = false
  @Published var busy = false
  @Published var error: Failure?
  @Published var albums: [Record] = []
  @Published var album: Record?
  @Published var songs: [Record] = []
  @Published var search = ""
  @Published var queue: [Record] = [] { didSet { onPlaybackStateChange?() } }
  @Published var current = -1 { didSet { if oldValue != current { onPlaybackStateChange?() } } }
  @Published var playing = false { didSet { if oldValue != playing { onPlaybackStateChange?() } } }
  @Published var loading = false { didSet { if oldValue != loading { onPlaybackStateChange?() } } }
  @Published var position = 0.0
  @Published var duration = 0.0
  @Published var volume: Float = 0.35 { didSet { audio?.volume = volume } }
  @Published var audioError = false { didSet { if oldValue != audioError { onPlaybackStateChange?() } } }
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
  enum Shelf: Int {
    case albums, artists, favourites, playlists, recent
    case artist = 6
  }
  var shelf = Shelf.albums
  var artist: Record?
  var changes = [String: Bool]()
  var saving: Task<Void, Never>?
  var saveFailed = false
  var favouriteAlbumsFailed = false, favouriteTracksFailed = false
  func starred(_ row: Record, album: Bool) -> Bool {
    changes[(album ? "a" : "s") + row.id] ?? (row.starred != nil)
  }
  func toggleStar(_ row: Record, album: Bool) {
    guard let server, saving == nil else { return }
    let key = (album ? "a" : "s") + row.id
    let old = changes[key]
    let next = !starred(row, album: album)
    changes[key] = next
    saveFailed = false
    saving = Task {
      defer { if !Task.isCancelled { saving = nil } }
      do {
        _ = try await server.records(
          next ? "star" : "unstar", 0, [album ? "albumId" : "id": row.id])
        try Task.checkCancellation()
        pages.removeAll()
        if self.album == nil && shelf == .favourites { load(refresh: true) }
      } catch {
        if !Task.isCancelled {
          changes[key] = old
          saveFailed = true
        }
      }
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
    saving?.cancel()
    saving = nil
    saveFailed = false
    changes = [:]
    shelf = .albums
    artist = nil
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
    saveFailed = false
    album = detail
    songs = []
    error = nil
    busy = true
    let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
    let section = shelf
    let key = String(section.rawValue) + "/" + (detail.map { "album/" + $0.id } ?? "list/" + q)
    let trackList = detail != nil
    favouriteAlbumsFailed = false
    favouriteTracksFailed = false
    if detail == nil { albums = [] }
    fetch = Task {
      defer { if !Task.isCancelled { busy = false } }
      do {
        let rows: [Record]
        if section == .albums, !refresh, let (date, hit) = pages[key],
          bleets_fresh(Int64(-date.timeIntervalSinceNow), !q.isEmpty)
        {
          rows = hit
        } else {
          if let detail {
            rows = try await server.records(
              section == .playlists ? "getPlaylist" : "getAlbum",
              section == .playlists ? 7 : 2, ["id": detail.id])
          } else if section == .artists {
            rows = try await server.records("getArtists", 4)
          } else if section == .artist, let artist {
            rows = try await server.records("getArtist", 5, ["id": artist.id])
          } else if section == .playlists {
            rows = try await server.records("getPlaylists", 6)
          } else if section == .favourites {
            let data = try await server.data("getStarred2")
            try Task.checkCancellation()
            do { songs = try server.decode(data, 9) } catch { favouriteTracksFailed = true }
            do { albums = try server.decode(data, 8) } catch { favouriteAlbumsFailed = true }
            return
          } else if section == .recent {
            rows = try await server.records("getAlbumList2", 1, ["type": "recent", "size": "100"])
          } else if q.isEmpty {
            rows = try await server.records("getAlbumList2", 1, ["type": "newest", "size": "100"])
          } else {
            try await Task.sleep(for: .milliseconds(250))
            rows = try await server.records(
              "search3", 3, ["query": q, "albumCount": "100", "songCount": "0", "artistCount": "0"])
          }
          try Task.checkCancellation()
          if pages.count >= 24 { pages.removeAll() }
          if section == .albums { pages[key] = (Date(), rows) }
        }
        if trackList { songs = rows } else { albums = rows }
      } catch { if !Task.isCancelled { self.error = error as? Failure ?? .network } }
    }
  }
  func stop() {
    playTask?.cancel()
    timer?.invalidate()
    timer = nil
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
    timer = nil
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
