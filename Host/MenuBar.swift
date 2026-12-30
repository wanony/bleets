import AppKit
import CoreText

/// Draws the Bleets vampire waveform mark in a top-left-origin 192×192 coordinate space,
/// scaled to fit `size × size`.
func drawFangMark(in context: CGContext, size: CGFloat, color: CGColor) {
  context.saveGState()
  let scale = size / 192.0
  context.scaleBy(x: scale, y: scale)
  context.setFillColor(color)
  for rect in [
    CGRect(x: 10, y: 63, width: 25, height: 62),
    CGRect(x: 83.5, y: 68, width: 25, height: 48),
    CGRect(x: 157, y: 63, width: 25, height: 62),
  ] {
    context.addPath(
      CGPath(roundedRect: rect, cornerWidth: 12.5, cornerHeight: 12.5, transform: nil))
  }
  context.fillPath()
  let fang = CGMutablePath()
  fang.move(to: CGPoint(x: 45, y: 35))
  fang.addQuadCurve(to: CGPoint(x: 58.5, y: 22), control: CGPoint(x: 45, y: 22))
  fang.addQuadCurve(to: CGPoint(x: 72, y: 35), control: CGPoint(x: 72, y: 22))
  fang.addLine(to: CGPoint(x: 72, y: 111))
  fang.addCurve(
    to: CGPoint(x: 65, y: 170), control1: CGPoint(x: 54, y: 128), control2: CGPoint(x: 56, y: 151))
  fang.addCurve(
    to: CGPoint(x: 45, y: 111), control1: CGPoint(x: 51, y: 148), control2: CGPoint(x: 45, y: 129))
  fang.closeSubpath()
  context.addPath(fang)
  context.fillPath()
  context.translateBy(x: 192, y: 0)
  context.scaleBy(x: -1, y: 1)
  context.addPath(fang)
  context.fillPath()
  context.restoreGState()
}

private func makeTemplateFangImage(size: CGFloat) -> NSImage {
  let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
    guard let context = NSGraphicsContext.current?.cgContext else { return false }
    drawFangMark(in: context, size: size, color: NSColor.black.cgColor)
    return true
  }
  image.isTemplate = true
  return image
}

private func makeSymbolImage(_ name: String, pointSize: CGFloat, weight: NSFont.Weight) -> NSImage? {
  let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
  guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
    .withSymbolConfiguration(config)
  else { return nil }
  image.isTemplate = true
  return image
}

private func withSafeUTF8<R>(_ text: String, _ body: (UnsafePointer<UInt8>, Int) -> R) -> R {
  let bytes = Array(text.utf8)
  if bytes.isEmpty {
    var empty: UInt8 = 0
    return withUnsafePointer(to: &empty) { body($0, 0) }
  }
  return bytes.withUnsafeBufferPointer { body($0.baseAddress!, $0.count) }
}

private func formatMenuBarLabel(title: String, artist: String, showArtist: Bool, maxChars: Int64)
  -> String
{
  var out = [UInt8](repeating: 0, count: 1024)
  let written = withSafeUTF8(title) { tPtr, tLen in
    withSafeUTF8(artist) { aPtr, aLen in
      out.withUnsafeMutableBufferPointer { oBuf in
        bleets_menubar_label(
          tPtr, tLen, aPtr, aLen, showArtist, maxChars, oBuf.baseAddress, oBuf.count)
      }
    }
  }
  guard written > 0 else { return "" }
  return String(decoding: out.prefix(Int(written)), as: UTF8.self)
}

private struct MenuBarPrefs: Equatable {
  var enabled: Bool = true
  var showArtist: Bool = true
  var hideWhenStopped: Bool = true

  private static let enabledKey = "bleets.menubar.enabled"
  private static let showArtistKey = "bleets.menubar.showArtist"
  private static let hideWhenStoppedKey = "bleets.menubar.hideWhenStopped"

  static func load() -> MenuBarPrefs {
    #if CHECK
      return MenuBarPrefs()
    #else
      let defaults = UserDefaults.standard
      func flag(_ key: String) -> Bool {
        defaults.object(forKey: key) == nil ? true : defaults.bool(forKey: key)
      }
      return MenuBarPrefs(
        enabled: flag(enabledKey),
        showArtist: flag(showArtistKey),
        hideWhenStopped: flag(hideWhenStoppedKey))
    #endif
  }

  func save() {
    #if !CHECK
      let defaults = UserDefaults.standard
      defaults.set(enabled, forKey: Self.enabledKey)
      defaults.set(showArtist, forKey: Self.showArtistKey)
      defaults.set(hideWhenStopped, forKey: Self.hideWhenStoppedKey)
    #endif
  }
}

private struct MenuBarSnapshot: Equatable {
  let visible: Bool
  let hasTrack: Bool
  let playing: Bool
  let loading: Bool
  let showArtist: Bool
  let titlePart: String
  let artistSuffix: String
  let fullText: String
  let tooltip: String
  let enabled: Bool
  let hideWhenStopped: Bool
}

@MainActor private final class BarButton: NSButton {
  var icon: NSImage? { didSet { needsDisplay = true } }
  var iconSize: NSSize = NSSize(width: 14, height: 14) { didSet { needsDisplay = true } }
  var iconAlpha: CGFloat = 1.0 { didSet { needsDisplay = true } }
  var labelText: NSAttributedString? { didSet { needsDisplay = true } }
  var contentPadding: CGFloat = 0 { didSet { needsDisplay = true } }
  var textLeadingGap: CGFloat = 5 { didSet { needsDisplay = true } }
  var a11yLabel: String = ""
  var a11yHelp: String = ""

  private var hovered = false { didSet { if oldValue != hovered { needsDisplay = true } } }
  private var pressed = false { didSet { if oldValue != pressed { needsDisplay = true } } }
  private var tracking: NSTrackingArea?

  override var isFlipped: Bool { true }
  override var isEnabled: Bool { didSet { if oldValue != isEnabled { needsDisplay = true } } }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracking { removeTrackingArea(tracking) }
    let area = NSTrackingArea(
      rect: bounds,
      options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
      owner: self,
      userInfo: nil)
    addTrackingArea(area)
    tracking = area
  }

  override func mouseEntered(with event: NSEvent) {
    hovered = true
  }

  override func mouseExited(with event: NSEvent) {
    hovered = false
  }

  override func highlight(_ flag: Bool) {
    pressed = flag
  }

  override func rightMouseDown(with event: NSEvent) {
    if let menu {
      NSMenu.popUpContextMenu(menu, with: event, for: self)
    } else {
      super.rightMouseDown(with: event)
    }
  }

  override func isAccessibilityElement() -> Bool { true }
  override func accessibilityRole() -> NSAccessibility.Role? { .button }
  override func accessibilityLabel() -> String? { a11yLabel }
  override func accessibilityHelp() -> String? { a11yHelp }
  override func accessibilityPerformPress() -> Bool {
    guard isEnabled, let action else { return false }
    return sendAction(action, to: target)
  }

  override func draw(_ dirtyRect: NSRect) {
    effectiveAppearance.performAsCurrentDrawingAppearance {
      guard let context = NSGraphicsContext.current?.cgContext else { return }
      if (pressed || hovered) && isEnabled {
        let alpha: CGFloat = pressed ? 0.20 : 0.12
        context.setFillColor(NSColor.labelColor.withAlphaComponent(alpha).cgColor)
        let pill = CGPath(
          roundedRect: bounds.insetBy(dx: 0.5, dy: 1.5),
          cornerWidth: 4, cornerHeight: 4, transform: nil)
        context.addPath(pill)
        context.fillPath()
      }

      let hasText = (labelText?.length ?? 0) > 0
      let tint = isEnabled ? NSColor.labelColor : NSColor.tertiaryLabelColor

      if hasText, let labelText {
        var x = contentPadding
        if let icon {
          let y = ((bounds.height - iconSize.height) / 2).rounded()
          let iconRect = NSRect(origin: NSPoint(x: x, y: y), size: iconSize)
          drawTinted(icon, in: iconRect, tint: tint, alpha: iconAlpha, context: context)
          x += iconSize.width + textLeadingGap
        }
        let textWidth = max(0, bounds.width - x - contentPadding)
        let fullLine = CTLineCreateWithAttributedString(labelText)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let fullWidth = CTLineGetTypographicBounds(fullLine, &ascent, &descent, &leading)
        let line: CTLine
        if fullWidth > textWidth {
          let font =
            (labelText.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
            ?? NSFont.menuBarFont(ofSize: 12)
          let ellipsis = CTLineCreateWithAttributedString(
            NSAttributedString(string: "…", attributes: [.font: font, .foregroundColor: tint]))
          line =
            CTLineCreateTruncatedLine(fullLine, Double(textWidth), .end, ellipsis) ?? fullLine
        } else {
          line = fullLine
        }
        let baselineY = ((bounds.height + ascent - descent) / 2).rounded()
        context.saveGState()
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: x, y: baselineY)
        CTLineDraw(line, context)
        context.restoreGState()
      } else if let icon {
        let x = ((bounds.width - iconSize.width) / 2).rounded()
        let y = ((bounds.height - iconSize.height) / 2).rounded()
        let iconRect = NSRect(origin: NSPoint(x: x, y: y), size: iconSize)
        drawTinted(icon, in: iconRect, tint: tint, alpha: iconAlpha, context: context)
      }
    }
  }

  private func drawTinted(
    _ image: NSImage, in rect: NSRect, tint: NSColor, alpha: CGFloat, context: CGContext
  ) {
    context.saveGState()
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: alpha)
    tint.setFill()
    rect.fill(using: .sourceIn)
    context.endTransparencyLayer()
    context.restoreGState()
  }
}

@MainActor private final class BarView: NSView {
  let trackButton = BarButton(frame: .zero)
  let previousButton = BarButton(frame: .zero)
  let playPauseButton = BarButton(frame: .zero)
  let nextButton = BarButton(frame: .zero)

  private let fangImage = makeTemplateFangImage(size: 14)
  private let previousImage = makeSymbolImage("backward.end.fill", pointSize: 11, weight: .medium)
  private let playImage = makeSymbolImage("play.fill", pointSize: 11.5, weight: .semibold)
  private let pauseImage = makeSymbolImage("pause.fill", pointSize: 11.5, weight: .semibold)
  private let nextImage = makeSymbolImage("forward.end.fill", pointSize: 11, weight: .medium)

  private var trackWidth: CGFloat = 72
  private var showTransport = false

  private let outerPad: CGFloat = 4
  private let trackPad: CGFloat = 5
  private let fangSize: CGFloat = 14
  private let iconGap: CGFloat = 5
  private let sectionGap: CGFloat = 2
  private let buttonGap: CGFloat = 1
  private let sideBtnWidth: CGFloat = 20
  private let centerBtnWidth: CGFloat = 22
  private let controlHeight: CGFloat = 20

  override var isFlipped: Bool { true }
  override func isAccessibilityElement() -> Bool { false }
  override func accessibilityRole() -> NSAccessibility.Role? { .group }
  override func accessibilityLabel() -> String? { "Bleets playback controls" }
  override func accessibilityChildren() -> [Any]? {
    showTransport
      ? [trackButton, previousButton, playPauseButton, nextButton]
      : [trackButton]
  }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    for button in [trackButton, previousButton, playPauseButton, nextButton] {
      button.isBordered = false
      button.title = ""
      button.setButtonType(.momentaryChange)
      button.bezelStyle = .regularSquare
      addSubview(button)
    }
    trackButton.icon = fangImage
    trackButton.iconSize = NSSize(width: fangSize, height: fangSize)
    trackButton.contentPadding = trackPad
    trackButton.textLeadingGap = iconGap
    trackButton.a11yHelp = "Brings the Bleets window to the front"

    previousButton.icon = previousImage
    previousButton.iconSize = NSSize(width: 11, height: 11)
    previousButton.a11yLabel = "Previous track"
    previousButton.toolTip = "Previous track"

    playPauseButton.icon = playImage
    playPauseButton.iconSize = NSSize(width: 11.5, height: 11.5)
    playPauseButton.a11yLabel = "Play"
    playPauseButton.toolTip = "Play"

    nextButton.icon = nextImage
    nextButton.iconSize = NSSize(width: 11, height: 11)
    nextButton.a11yLabel = "Next track"
    nextButton.toolTip = "Next track"
  }

  required init?(coder: NSCoder) { nil }

  func attachContextMenu(_ menu: NSMenu) {
    self.menu = menu
    for button in [trackButton, previousButton, playPauseButton, nextButton] {
      button.menu = menu
    }
  }

  override func rightMouseDown(with event: NSEvent) {
    if let menu {
      NSMenu.popUpContextMenu(menu, with: event, for: self)
    } else {
      super.rightMouseDown(with: event)
    }
  }

  override func mouseDown(with event: NSEvent) {}

  func configure(_ snapshot: MenuBarSnapshot) -> CGFloat {
    let font = NSFont.menuBarFont(ofSize: 12)
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineBreakMode = .byTruncatingTail
    let attributed = NSMutableAttributedString()
    if !snapshot.titlePart.isEmpty {
      attributed.append(
        NSAttributedString(
          string: snapshot.titlePart,
          attributes: [
            .font: font,
            .foregroundColor: snapshot.hasTrack
              ? NSColor.labelColor : NSColor.secondaryLabelColor,
            .paragraphStyle: paragraph,
          ]))
    }
    if !snapshot.artistSuffix.isEmpty {
      attributed.append(
        NSAttributedString(
          string: snapshot.artistSuffix,
          attributes: [
            .font: font,
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: paragraph,
          ]))
    }

    trackButton.labelText = attributed
    trackButton.iconAlpha = snapshot.playing ? 1.0 : 0.62
    trackButton.toolTip = snapshot.tooltip
    trackButton.a11yLabel =
      snapshot.hasTrack
      ? "Show Bleets: \(snapshot.tooltip)"
      : "Show Bleets (stopped)"

    let maxTextWidth: CGFloat =
      snapshot.hasTrack ? (snapshot.showArtist ? 176 : 140) : 64
    let measuredText = min(maxTextWidth, ceil(attributed.size().width))
    let rawTrackWidth = trackPad + fangSize + iconGap + measuredText + trackPad
    let maxTrackWidth: CGFloat =
      snapshot.hasTrack ? (snapshot.showArtist ? 204 : 168) : 92
    trackWidth = min(maxTrackWidth, rawTrackWidth)

    showTransport = snapshot.hasTrack
    previousButton.isHidden = !showTransport
    playPauseButton.isHidden = !showTransport
    nextButton.isHidden = !showTransport

    if showTransport {
      playPauseButton.icon = snapshot.playing ? pauseImage : playImage
      playPauseButton.a11yLabel = snapshot.playing ? "Pause" : "Play"
      playPauseButton.toolTip = snapshot.playing ? "Pause" : "Play"
      playPauseButton.isEnabled = !snapshot.loading
    }

    let transportWidth =
      showTransport
      ? (sectionGap + sideBtnWidth + buttonGap + centerBtnWidth + buttonGap + sideBtnWidth)
      : 0
    let totalWidth = ceil(outerPad + trackWidth + transportWidth + outerPad)
    needsLayout = true
    return totalWidth
  }

  override func layout() {
    super.layout()
    let barHeight = bounds.height > 0 ? bounds.height : 22
    let btnY = ((barHeight - controlHeight) / 2).rounded()
    var x = outerPad
    trackButton.frame = NSRect(x: x, y: btnY, width: trackWidth, height: controlHeight)
    x += trackWidth
    if showTransport {
      x += sectionGap
      previousButton.frame = NSRect(x: x, y: btnY, width: sideBtnWidth, height: controlHeight)
      x += sideBtnWidth + buttonGap
      playPauseButton.frame = NSRect(x: x, y: btnY, width: centerBtnWidth, height: controlHeight)
      x += centerBtnWidth + buttonGap
      nextButton.frame = NSRect(x: x, y: btnY, width: sideBtnWidth, height: controlHeight)
    }
  }
}

@MainActor final class MenuBarController: NSObject, NSMenuItemValidation {
  private unowned let player: Player
  weak var mainWindow: NSWindow?

  private var prefs = MenuBarPrefs.load()
  private var statusItem: NSStatusItem?
  private var visibilityObservation: NSKeyValueObservation?
  private var programmaticVisibilityChange = false
  private let barView = BarView(frame: NSRect(x: 0, y: 0, width: 120, height: 22))
  private var lastSnapshot: MenuBarSnapshot?
  private var currentWidth: CGFloat = 0
  private var syncScheduled = false
  private var menuItemsInstalled = false

  private weak var showMenuItem: NSMenuItem?
  private weak var artistMenuItem: NSMenuItem?
  private weak var hideStoppedMenuItem: NSMenuItem?

  private let contextMenu = NSMenu(title: "Bleets")
  private let ctxShowArtist = NSMenuItem(
    title: "Show Artist", action: #selector(toggleShowArtist(_:)), keyEquivalent: "")
  private let ctxHideStopped = NSMenuItem(
    title: "Hide When Stopped", action: #selector(toggleHideWhenStopped(_:)), keyEquivalent: "")

  #if CHECK
    var activationCount = 0
    var isVisible: Bool { statusItem?.isVisible == true && lastSnapshot?.visible == true }
    var itemWidth: CGFloat { currentWidth }
    var displayedText: String { lastSnapshot?.fullText ?? "" }
    var statusWindow: NSWindow? { statusItem?.button?.window }
    var statusAccessibilityRoot: NSObject? { statusItem?.button }
    var trackControl: NSButton { barView.trackButton }
    var previousControl: NSButton { barView.previousButton }
    var playPauseControl: NSButton { barView.playPauseButton }
    var nextControl: NSButton { barView.nextButton }
    var transportHidden: Bool {
      barView.previousButton.isHidden && barView.playPauseButton.isHidden
        && barView.nextButton.isHidden
    }
    var prefsEnabled: Bool { prefs.enabled }
    var prefsShowArtist: Bool { prefs.showArtist }
    var prefsHideWhenStopped: Bool { prefs.hideWhenStopped }

    func captureBar(to url: URL) throws {
      let scale: CGFloat = 2.0
      let barHeight: CGFloat = 28
      let stripWidth = max(ceil(currentWidth) + 28, 120)
      let savedFrame = barView.frame
      defer {
        barView.frame = savedFrame
        barView.layoutSubtreeIfNeeded()
      }
      barView.frame = NSRect(x: 0, y: 0, width: currentWidth, height: barHeight)
      barView.layoutSubtreeIfNeeded()
      barView.displayIfNeeded()

      guard let barBitmap = barView.bitmapImageRepForCachingDisplay(in: barView.bounds) else {
        preconditionFailure("Could not allocate bar bitmap")
      }
      barView.cacheDisplay(in: barView.bounds, to: barBitmap)

      let pxW = Int(stripWidth * scale)
      let pxH = Int(barHeight * scale)
      guard
        let outRep = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: pxW, pixelsHigh: pxH,
          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
      else {
        preconditionFailure("Could not allocate output bitmap")
      }
      outRep.size = NSSize(width: stripWidth, height: barHeight)

      NSGraphicsContext.saveGraphicsState()
      let ctx = NSGraphicsContext(bitmapImageRep: outRep)!
      NSGraphicsContext.current = ctx
      barView.effectiveAppearance.performAsCurrentDrawingAppearance {
        let isDark =
          barView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let bg =
          isDark
          ? NSColor(calibratedRed: 0.118, green: 0.118, blue: 0.122, alpha: 1)
          : NSColor(calibratedRed: 0.90, green: 0.90, blue: 0.91, alpha: 1)
        let hairline =
          isDark
          ? NSColor(white: 1, alpha: 0.10)
          : NSColor(white: 0, alpha: 0.12)
        bg.setFill()
        NSRect(x: 0, y: 0, width: stripWidth, height: barHeight).fill()
        hairline.setFill()
        NSRect(x: 0, y: 0, width: stripWidth, height: 1 / scale).fill()
        if let cg = barBitmap.cgImage {
          ctx.cgContext.draw(
            cg, in: CGRect(x: 14, y: 0, width: currentWidth, height: barHeight))
        }
      }
      NSGraphicsContext.restoreGraphicsState()

      guard let png = outRep.representation(using: .png, properties: [:]) else {
        preconditionFailure("Could not encode PNG")
      }
      try png.write(to: url)
    }
  #endif

  init(player: Player) {
    self.player = player
    super.init()

    barView.trackButton.target = self
    barView.trackButton.action = #selector(onTrackClick(_:))
    barView.previousButton.target = self
    barView.previousButton.action = #selector(onPrevious(_:))
    barView.playPauseButton.target = self
    barView.playPauseButton.action = #selector(onPlayPause(_:))
    barView.nextButton.target = self
    barView.nextButton.action = #selector(onNext(_:))

    let showBleets = NSMenuItem(
      title: "Show Bleets", action: #selector(onTrackClick(_:)), keyEquivalent: "")
    showBleets.target = self
    ctxShowArtist.target = self
    ctxHideStopped.target = self
    let hideItem = NSMenuItem(
      title: "Hide Menu Bar Controls", action: #selector(disableFromContext(_:)), keyEquivalent: "")
    hideItem.target = self
    contextMenu.addItem(showBleets)
    contextMenu.addItem(.separator())
    contextMenu.addItem(ctxShowArtist)
    contextMenu.addItem(ctxHideStopped)
    contextMenu.addItem(.separator())
    contextMenu.addItem(hideItem)
    barView.attachContextMenu(contextMenu)
  }

  func installAppMenuItems() {
    guard !menuItemsInstalled,
      let viewMenu = NSApp.mainMenu?.items.first(where: { $0.submenu?.title == "View" })?.submenu
    else { return }
    menuItemsInstalled = true
    viewMenu.addItem(.separator())

    let show = NSMenuItem(
      title: "Show Menu Bar Controls", action: #selector(toggleEnabled(_:)), keyEquivalent: "b")
    show.keyEquivalentModifierMask = [.command, .option]
    show.target = self
    viewMenu.addItem(show)
    showMenuItem = show

    let artist = NSMenuItem(
      title: "Show Artist in Menu Bar", action: #selector(toggleShowArtist(_:)), keyEquivalent: "")
    artist.target = self
    viewMenu.addItem(artist)
    artistMenuItem = artist

    let hideStopped = NSMenuItem(
      title: "Hide Menu Bar Controls When Stopped",
      action: #selector(toggleHideWhenStopped(_:)),
      keyEquivalent: "")
    hideStopped.target = self
    viewMenu.addItem(hideStopped)
    hideStoppedMenuItem = hideStopped

    updateMenuStates()
  }

  func scheduleSync() {
    guard !syncScheduled else { return }
    syncScheduled = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.syncScheduled = false
      self.syncNow()
    }
  }

  private func captureMainWindowIfNeeded() {
    if let mainWindow, NSApp.windows.contains(where: { $0 === mainWindow }) { return }
    mainWindow = NSApp.windows.first(where: {
      ($0.canBecomeMain || $0.isMiniaturized)
        && $0.sheetParent == nil
        && $0.level == .normal
        && $0.styleMask.contains(.titled)
    })
  }

  func syncNow() {
    captureMainWindowIfNeeded()
    let snapshot = makeSnapshot()
    updateMenuStates()
    if snapshot == lastSnapshot { return }
    lastSnapshot = snapshot

    if !prefs.enabled {
      removeStatusItem()
      return
    }

    guard snapshot.visible else {
      if let item = statusItem {
        programmaticVisibilityChange = true
        item.isVisible = false
        programmaticVisibilityChange = false
      }
      return
    }

    let item = ensureStatusItem()
    let width = barView.configure(snapshot)
    currentWidth = width
    item.length = width
    if let button = item.button {
      let barHeight = button.bounds.height > 0 ? button.bounds.height : 22
      barView.frame = NSRect(x: 0, y: 0, width: width, height: barHeight)
      barView.layoutSubtreeIfNeeded()
      button.setAccessibilityChildren([barView])
    }
    programmaticVisibilityChange = true
    item.isVisible = true
    programmaticVisibilityChange = false
  }

  private func ensureStatusItem() -> NSStatusItem {
    if let statusItem { return statusItem }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    #if !CHECK
      item.autosaveName = "BleetsNowPlaying"
      item.behavior = .removalAllowed
    #endif
    if let button = item.button {
      button.title = ""
      button.image = nil
      button.action = nil
      button.target = nil
      (button.cell as? NSButtonCell)?.highlightsBy = []
      button.setAccessibilityElement(false)
      button.setAccessibilityRole(.group)
      barView.autoresizingMask = [.height]
      button.addSubview(barView)
      button.setAccessibilityChildren([barView])
    }
    programmaticVisibilityChange = true
    item.isVisible = true
    programmaticVisibilityChange = false
    visibilityObservation = item.observe(\.isVisible, options: [.new]) { [weak self] _, change in
      guard Thread.isMainThread, change.newValue == false else { return }
      MainActor.assumeIsolated {
        guard let self, !self.programmaticVisibilityChange, self.lastSnapshot?.visible == true
        else { return }
        self.prefs.enabled = false
        self.prefs.save()
        self.removeStatusItem()
        self.lastSnapshot = self.makeSnapshot()
        self.updateMenuStates()
      }
    }
    statusItem = item
    return item
  }

  private func removeStatusItem() {
    visibilityObservation = nil
    if let statusItem {
      NSStatusBar.system.removeStatusItem(statusItem)
    }
    statusItem = nil
    currentWidth = 0
  }

  private func makeSnapshot() -> MenuBarSnapshot {
    let connected = player.server != nil
    let active = player.active
    let hasTrack = active != nil
    let visible = bleets_menubar_visible(prefs.enabled, connected, hasTrack, prefs.hideWhenStopped)
    guard hasTrack, let active else {
      return MenuBarSnapshot(
        visible: visible,
        hasTrack: false,
        playing: false,
        loading: false,
        showArtist: prefs.showArtist,
        titlePart: "Stopped",
        artistSuffix: "",
        fullText: "Stopped",
        tooltip: "Bleets — Stopped",
        enabled: prefs.enabled,
        hideWhenStopped: prefs.hideWhenStopped)
    }

    let rawTitle = active.label
    let rawArtist = active.artist ?? ""
    let maxChars: Int64 = prefs.showArtist ? 30 : 22
    let formatted = formatMenuBarLabel(
      title: rawTitle, artist: rawArtist, showArtist: prefs.showArtist, maxChars: maxChars)

    let titlePart: String
    let artistSuffix: String
    if prefs.showArtist {
      let titleOnly = formatMenuBarLabel(
        title: rawTitle, artist: "", showArtist: false, maxChars: maxChars)
      let prefix = titleOnly + " · "
      if formatted.hasPrefix(prefix) {
        titlePart = titleOnly
        artistSuffix = String(formatted.dropFirst(titleOnly.count))
      } else {
        titlePart = formatted
        artistSuffix = ""
      }
    } else {
      titlePart = formatted
      artistSuffix = ""
    }

    let stateWord = player.loading ? "Loading" : player.playing ? "Playing" : "Paused"
    let cleanArtist = rawArtist.trimmingCharacters(in: .whitespacesAndNewlines)
    let tooltip =
      cleanArtist.isEmpty
      ? "\(rawTitle) (\(stateWord))"
      : "\(rawTitle) — \(cleanArtist) (\(stateWord))"

    return MenuBarSnapshot(
      visible: visible,
      hasTrack: true,
      playing: player.playing,
      loading: player.loading,
      showArtist: prefs.showArtist,
      titlePart: titlePart,
      artistSuffix: artistSuffix,
      fullText: formatted,
      tooltip: tooltip,
      enabled: prefs.enabled,
      hideWhenStopped: prefs.hideWhenStopped)
  }

  private func updateMenuStates() {
    showMenuItem?.state = prefs.enabled ? .on : .off
    artistMenuItem?.state = prefs.showArtist ? .on : .off
    hideStoppedMenuItem?.state = prefs.hideWhenStopped ? .on : .off
    ctxShowArtist.state = prefs.showArtist ? .on : .off
    ctxHideStopped.state = prefs.hideWhenStopped ? .on : .off
  }

  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
    if menuItem == artistMenuItem || menuItem == hideStoppedMenuItem {
      return prefs.enabled
    }
    return true
  }

  @objc func toggleEnabled(_ sender: Any?) {
    prefs.enabled.toggle()
    prefs.save()
    syncNow()
  }

  @objc func disableFromContext(_ sender: Any?) {
    prefs.enabled = false
    prefs.save()
    syncNow()
  }

  @objc func toggleShowArtist(_ sender: Any?) {
    prefs.showArtist.toggle()
    prefs.save()
    syncNow()
  }

  @objc func toggleHideWhenStopped(_ sender: Any?) {
    prefs.hideWhenStopped.toggle()
    prefs.save()
    syncNow()
  }

  @objc private func onPrevious(_ sender: Any?) {
    player.advance(-1)
  }

  @objc private func onPlayPause(_ sender: Any?) {
    player.toggle()
  }

  @objc private func onNext(_ sender: Any?) {
    player.advance(1)
  }

  @objc private func onTrackClick(_ sender: Any?) {
    bringMainWindowToFront()
  }

  func bringMainWindowToFront() {
    #if CHECK
      activationCount += 1
    #endif
    captureMainWindowIfNeeded()
    let target = mainWindow
    if NSApp.isHidden { NSApp.unhide(nil) }
    NSApp.activate(ignoringOtherApps: true)
    if let target {
      if target.isMiniaturized { target.deminiaturize(nil) }
      target.makeKeyAndOrderFront(nil)
    }
  }
}
