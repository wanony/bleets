import Cocoa

@MainActor func checkUI(_ p: Player) async {
  func wait(_ ms: Int) async { try! await Task.sleep(for: .milliseconds(ms)) }
  await wait(800)
  let w = NSApp.windows.first { $0.isVisible && $0.contentView != nil && $0.frame.width > 400 }!
  let dir = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(
    "desktop-check")
  try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  func capture(_ name: String) {
    shot = dir.appendingPathComponent(name + ".png").path
    NSLog(
      "check %@ %@ albums %d songs %d playing %d current %d", name,
      NSStringFromRect(w.contentView!.bounds), p.albums.count, p.songs.count, p.playing ? 1 : 0,
      p.current)
    key(19, "2", .command)
  }
  func key(_ code: UInt16, _ ch: String, _ flags: NSEvent.ModifierFlags = []) {
    for type in [NSEvent.EventType.keyDown, .keyUp] {
      NSApp.postEvent(
        NSEvent.keyEvent(
          with: type, location: .zero, modifierFlags: flags,
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
          context: nil,
          characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code)!,
        atStart: false)
    }
  }
  func click(_ x: CGFloat, _ y: CGFloat) {
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      NSApp.postEvent(
        NSEvent.mouseEvent(
          with: type, location: NSPoint(x: x, y: w.contentView!.bounds.height - y),
          modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: w.windowNumber,
          context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!, atStart: false)
    }
  }
  w.setContentSize(NSSize(width: 960, height: 660))
  await wait(400)
  handle = ((w.delegate as! NSObject).value(forKey: "shellHandle") as! NSNumber).int64Value
  var labels: Set<String> = []
  func inspect(_ node: NSObject, depth: Int = 0) {
    guard depth < 12 else { return }
    for key in ["accessibilityLabel", "accessibilityTitle"]
    where node.responds(to: NSSelectorFromString(key)) {
      if let label = node.value(forKey: key) as? String { labels.insert(label) }
    }
    if node.responds(to: NSSelectorFromString("accessibilityChildren")),
      let children = node.value(forKey: "accessibilityChildren") as? [NSObject]
    {
      for child in children { inspect(child, depth: depth + 1) }
    }
  }
  precondition(p.error == .rejected && p.server == nil && Fixture.pings == 1)
  inspect(w.contentView!)
  capture("restore")
  await wait(400)
  click(450, 294)
  await wait(350)
  capture("api")
  await wait(350)
  inspect(w.contentView!)
  precondition(labels.contains("Enter API key…") && labels.contains("Username"))
  click(340, 294)
  await wait(300)
  func submit(_ password: String) async {
    click(370, 420)
    await wait(550)
    NSLog(
      "sheet visible %d secure %d", w.attachedSheet?.isVisible == true ? 1 : 0,
      w.attachedSheet?.initialFirstResponder is NSSecureTextField ? 1 : 0)
    guard let sheet = w.attachedSheet, sheet.isVisible,
      let field = sheet.initialFirstResponder as? NSSecureTextField,
      let view = sheet.contentView
    else { preconditionFailure("Missing password sheet") }
    precondition(field.stringValue.isEmpty && field.accessibilityLabel() == "Password")
    let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: bitmap)
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
    context.setBlendMode(.destinationOver)
    context.setFillColor(NSColor.windowBackgroundColor.cgColor)
    context.fill(CGRect(x: 0, y: 0, width: bitmap.pixelsWide, height: bitmap.pixelsHigh))
    try! bitmap.representation(using: .png, properties: [:])!.write(
      to: dir.appendingPathComponent("secure.png"))
    field.stringValue = password
    sheet.defaultButtonCell!.performClick(nil)
    await wait(850)
  }
  await submit("incorrect")
  precondition(Fixture.pings == 2 && p.error == .rejected && p.server == nil)
  precondition((try! Account.read())?.password == "previous")
  capture("rejected")
  await wait(350)
  precondition(Fixture.pings == 2)
  await submit("correct")
  precondition(Fixture.pings == 3 && (try! Account.read())?.password == "correct")
  capture("grid")
  await wait(350)
  precondition(p.albums.count == 10 && value(18) == 6 && value(19) == 1)
  func tap(_ x: CGFloat, _ y: CGFloat) async {
    click(x, y)
    await wait(500)
  }
  precondition(Fixture.hits("art-0") == 1 && Fixture.hits("art-6") == 1)
  precondition(Fixture.hits("art-7") == 0 && Fixture.hits("art-8") == 0)
  await tap(912, 79)
  precondition(Fixture.hits("art-8") == 1 && value(18) == 2)
  await tap(911, 79)
  precondition(Fixture.hits("art-0") == 1)
  await tap(76, 245)
  precondition(p.shelf == .artists && p.albums.first?.label == "Studio A")
  await tap(350, 130)
  precondition(p.shelf == .artist && p.albums.count == 2)
  capture("artist")
  await wait(250)
  await tap(80, 380)
  precondition(p.shelf == .recent && p.albums.first?.id == "2")
  await tap(80, 336)
  precondition(p.shelf == .playlists && p.albums.first?.id == "list")
  await tap(340, 132)
  precondition(p.songs.first?.id == "1-1")
  await tap(489, 168)
  precondition(p.playing && p.active?.id == "1-1")
  capture("playlist")
  await wait(300)
  key(49, " ")
  await wait(300)
  await tap(80, 290)
  precondition(p.shelf == .favourites && p.albums.isEmpty)
  capture("empty")
  await wait(250)
  await tap(80, 205)
  click(90, 111)
  await wait(200)
  key(0, "a")
  key(3, "f")
  await wait(700)
  precondition(p.search == "af" && p.albums.count == 1)
  capture("search")
  await wait(350)
  click(327, 180)
  await wait(600)
  precondition(p.songs.count == 4)
  Fixture.rejectNext = true
  click(582, 168)
  await wait(150)
  precondition(p.saving != nil && value(14) == 1)
  await wait(550)
  precondition(p.saveFailed && value(14) == 0 && !Fixture.albumStar)
  capture("rollback")
  await wait(250)
  await tap(581, 201)
  precondition(Fixture.albumStar && !p.saveFailed)
  await tap(906, 250)
  precondition(Fixture.songStar && value(-1) == 1)
  Fixture.mixed = true
  await tap(80, 290)
  await wait(700)
  precondition(p.shelf == .favourites && p.albums.count == 6 && p.songs.count == 14)
  precondition(value(19) == 1 && p.songs[7].coverArt == nil)
  capture("favourites-default")
  await wait(350)
  w.setContentSize(NSSize(width: 960, height: 896))
  await wait(550)
  capture("favourites")
  await wait(400)
  w.setContentSize(NSSize(width: 540, height: 525))
  await wait(600)
  capture("favourites-compact")
  await wait(400)
  w.setContentSize(NSSize(width: 960, height: 660))
  await wait(500)
  await tap(340, 120)
  precondition(p.playing && p.queue.count == 14)
  key(49, " ")
  await wait(350)
  key(125, "\u{f701}", .shift)
  await wait(400)
  await tap(340, 120)
  precondition(p.current == 12)
  key(49, " ")
  await wait(300)
  key(126, "\u{f700}", .shift)
  await wait(400)
  key(124, "\u{f703}", .shift)
  await wait(400)
  await tap(316, 420)
  precondition(p.album?.id == "4")
  key(53, "\u{1b}")
  await wait(600)
  precondition(p.album == nil && p.songs.count == 14)
  for section in ["album", "song"] {
    Fixture.brokenSection = section
    await tap(80, 290)
    precondition(p.favouriteAlbumsFailed == (section == "album"))
    precondition(p.favouriteTracksFailed == (section == "song"))
    precondition(section == "album" ? p.songs.count == 14 : p.albums.count == 6)
  }
  Fixture.brokenSection = ""
  await tap(80, 290)
  Fixture.rejectNext = true
  click(904, 120)
  await wait(140)
  precondition(p.saving != nil && value(-1) == 0)
  await wait(600)
  precondition(p.saveFailed && value(-1) == 1)
  Fixture.mixed = false
  await tap(80, 290)
  await tap(904, 120)
  precondition(!Fixture.songStar && p.songs.isEmpty && p.albums.count == 1)
  await tap(316, 420)
  precondition(p.album?.id == "0")
  await tap(580, 168)
  precondition(!Fixture.albumStar)
  await tap(580, 168)
  await tap(906, 250)
  precondition(Fixture.albumStar && Fixture.songStar)
  capture("album")
  await wait(350)
  click(487, 170)
  await wait(1250)
  precondition(p.playing && p.current == 0 && p.duration == 12 && p.position > 0)
  capture("playing")
  await wait(350)
  inspect(w.contentView!)
  key(49, " ")
  await wait(400)
  precondition(["Previous", "Next", "Seek", "Volume"].allSatisfy(labels.contains))
  precondition(labels.contains("Pause") && labels.contains("Play album"))

  precondition(!p.playing)
  click(304, 621)
  await wait(350)
  precondition(p.playing)
  click(304, 621)
  await wait(350)
  precondition(!p.playing)
  let paused = p.position
  key(124, "\u{f703}", .option)
  await wait(300)
  precondition(abs(p.position - paused - 5) < 0.1)
  capture("paused")
  await wait(350)
  click(490, 621)
  await wait(300)
  precondition((2...4).contains(p.position))
  NSLog("seek %.2f", p.position)
  click(916, 621)
  await wait(300)
  precondition((0.65...0.90).contains(p.volume) && p.audio?.volume == p.volume)
  NSLog("volume %.2f", p.volume)
  click(80, 420)
  await wait(350)
  capture("wide-queue")
  await wait(300)
  click(380, 183)
  await wait(500)
  precondition(p.current == 1)
  key(124, "\u{f703}", .command)
  await wait(500)
  precondition(p.current == 2)
  key(123, "\u{f702}", .command)
  await wait(500)
  precondition(p.current == 1)
  key(53, "\u{1b}")
  await wait(300)
  w.setContentSize(NSSize(width: 540, height: 525))
  await wait(500)
  capture("compact")
  await wait(400)
  click(365, 35)
  await wait(300)
  click(90, 308)
  await wait(400)
  capture("queue")
  await wait(400)
  click(467, 35)
  await wait(350)
  precondition(value(0) == 0 && value(3) == 0 && !p.playing)
  precondition((try! Account.read()) == nil && Fixture.pings == 3 && value(18) == 0)
  w.setContentSize(NSSize(width: 960, height: 660))
  await wait(400)
  capture("connect")
  await wait(350)
  print("Blood desktop checks passed")
  exit(0)
}

@MainActor var shot = ""
@MainActor var handle: Int64 = 0
