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
  w.setContentSize(NSSize(width: 1080, height: 740))
  await wait(400)
  handle = ((w.delegate as! NSObject).value(forKey: "shellHandle") as! NSNumber).int64Value
  var labels: Set<String> = []
  func inspect(_ node: NSObject, depth: Int = 0) {
    guard depth < 7 else { return }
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
  click(492, 331)
  await wait(350)
  capture("api")
  await wait(350)
  inspect(w.contentView!)
  precondition(labels.contains("Enter API key…") && labels.contains("Username"))
  click(405, 331)
  await wait(300)
  func submit(_ password: String) async {
    click(420, 477)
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
  precondition(p.albums.count == 8)
  click(100, 150)
  await wait(200)
  key(0, "a")
  key(3, "f")
  await wait(700)
  precondition(p.search == "af" && p.albums.count == 1)
  capture("search")
  await wait(350)
  click(120, 240)
  await wait(600)
  precondition(p.songs.count == 4)
  capture("album")
  await wait(350)
  click(181, 93)
  await wait(1250)
  precondition(p.playing && p.current == 0 && p.duration == 12 && p.position > 0)
  capture("playing")
  await wait(350)
  inspect(w.contentView!)
  key(49, " ")
  await wait(400)
  precondition(labels.contains("Pause") && labels.contains("Play album"))

  precondition(!p.playing)
  let paused = p.position
  key(124, "\u{f703}", .option)
  await wait(300)
  precondition(abs(p.position - paused - 5) < 0.1)
  capture("paused")
  await wait(350)
  click(900, 200)
  await wait(500)
  precondition(p.current == 1)
  key(124, "\u{f703}", .command)
  await wait(500)
  precondition(p.current == 2)
  key(123, "\u{f702}", .command)
  await wait(500)
  precondition(p.current == 1)
  w.setContentSize(NSSize(width: 540, height: 525))
  await wait(500)
  capture("compact")
  await wait(400)
  click(365, 35)
  await wait(400)
  capture("queue")
  await wait(400)
  click(467, 35)
  await wait(350)
  precondition(value(0) == 0 && value(3) == 0 && !p.playing)
  precondition((try! Account.read()) == nil && Fixture.pings == 3)
  w.setContentSize(NSSize(width: 1080, height: 740))
  await wait(400)
  capture("connect")
  await wait(350)
  print("Blood desktop checks passed")
  exit(0)
}

@MainActor var shot = ""
@MainActor var handle: Int64 = 0
