import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var folder: URL?
  private var lyrics: LyricsBridge?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
    // Draw the player under the native traffic lights, keeping the window opaque.
    styleMask.insert(.fullSizeContentView)
    titlebarAppearsTransparent = true
    titleVisibility = .hidden
    if #available(macOS 11.0, *) {
      titlebarSeparatorStyle = .none
    }
    isOpaque = true
    backgroundColor = .windowBackgroundColor
    let storage = FlutterMethodChannel(name: "lunote/storage", binaryMessenger: flutterViewController.engine.binaryMessenger)
    storage.setMethodCallHandler { [weak self] call, reply in
      guard let self = self else { reply(nil); return }
      do {
        switch call.method {
        case "pick":
          let picker = NSOpenPanel()
          picker.canChooseFiles = false
          picker.canChooseDirectories = true
          picker.canCreateDirectories = true
          guard picker.runModal() == .OK, let url = picker.url else { reply(nil); return }
          let bookmark = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
          reply(bookmark.base64EncodedString())
        case "resolve":
          guard let text = call.arguments as? String, let data = Data(base64Encoded: text) else { reply(nil); return }
          var stale = false
          let url = try URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
                            relativeTo: nil, bookmarkDataIsStale: &stale)
          if self.folder != url {
            guard url.startAccessingSecurityScopedResource() else { reply(nil); return }
            self.folder?.stopAccessingSecurityScopedResource()
            self.folder = url
          }
          reply(url.path)
        default: reply(FlutterMethodNotImplemented)
        }
      } catch { reply(FlutterError(code: "folder", message: nil, details: nil)) }
    }
    let network = FlutterMethodChannel(name: "lunote/network", binaryMessenger: flutterViewController.engine.binaryMessenger)
    network.setMethodCallHandler { call, reply in
      switch call.method {
      case "setDirectBypass":
        let enabled = (call.arguments as? Bool) ?? true
        DirectNeteaseNetwork.setBypass(enabled)
        reply(nil)
      default:
        reply(FlutterMethodNotImplemented)
      }
    }
    lyrics = LyricsBridge(flutterViewController.engine.binaryMessenger)
  }
}

private final class LyricsCanvas: NSView {
  struct RenderItem {
    let plain: NSAttributedString
    let shadow: NSAttributedString
    let rect: NSRect
    let unplayedStart: NSColor
    let unplayedEnd: NSColor
    let playedStart: NSColor
    let playedEnd: NSColor
    let gradientVertical: Bool
    let progress: CGFloat
    let vertical: Bool
    let isPrimary: Bool
    let align: Int
    let useCustom: Bool
  }

  private var offset: NSPoint?
  var dragging: Bool { offset != nil }
  func cancelDrag() { offset = nil }
  var items: [RenderItem] = []
  var dragged: (() -> Void)?
  override var isFlipped: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDown(with event: NSEvent) {
    guard let origin = window?.frame.origin else { return }
    let mouse = NSEvent.mouseLocation
    offset = NSPoint(x: mouse.x - origin.x, y: mouse.y - origin.y)
  }
  override func mouseDragged(with event: NSEvent) {
    guard let delta = offset else { return }
    let mouse = NSEvent.mouseLocation
    window?.setFrameOrigin(NSPoint(x: mouse.x - delta.x, y: mouse.y - delta.y))
  }
  override func mouseUp(with event: NSEvent) {
    guard dragging else { return }
    offset = nil
    dragged?()
  }

  private func drawFilled(_ text: NSAttributedString, in rect: NSRect,
                          start: NSColor, end: NSColor, verticalGrad: Bool) {
    guard rect.width > 1, rect.height > 1 else { return }
    if start == end {
      let colored = NSMutableAttributedString(attributedString: text)
      colored.addAttribute(.foregroundColor, value: start,
                           range: NSRange(location: 0, length: colored.length))
      colored.draw(in: rect)
      return
    }
    let img = NSImage(size: rect.size, flipped: true) { bounds in
      text.draw(in: bounds)
      if let grad = NSGradient(starting: start, ending: end),
         let ctx = NSGraphicsContext.current?.cgContext {
        ctx.setBlendMode(.sourceIn)
        grad.draw(in: bounds, angle: verticalGrad ? 90 : 0)
      }
      return true
    }
    img.draw(in: rect)
  }

  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
    for item in items {
      if !item.useCustom {
        item.shadow.draw(in: item.rect)
        continue
      }
      item.shadow.draw(in: item.rect)
      drawFilled(item.plain, in: item.rect, start: item.unplayedStart,
                 end: item.unplayedEnd, verticalGrad: item.gradientVertical)
      if item.isPrimary && item.progress > 0.005,
         let ctx = NSGraphicsContext.current?.cgContext {
        let clipRect: NSRect
        if item.vertical {
          clipRect = NSRect(x: item.rect.minX, y: item.rect.minY,
                            width: item.rect.width,
                            height: item.rect.height * item.progress)
        } else {
          let measuredW = min(item.rect.width, item.plain.size().width)
          let startX: CGFloat
          if item.align == 0 {
            startX = item.rect.minX
          } else if item.align == 2 {
            startX = item.rect.maxX - measuredW
          } else {
            startX = item.rect.midX - measuredW / 2
          }
          clipRect = NSRect(x: startX, y: item.rect.minY,
                            width: measuredW * item.progress,
                            height: item.rect.height)
        }
        ctx.saveGState()
        ctx.clip(to: clipRect)
        drawFilled(item.plain, in: item.rect, start: item.playedStart,
                   end: item.playedEnd, verticalGrad: item.gradientVertical)
        ctx.restoreGState()
      }
    }
  }
}

private final class LyricsBridge: NSObject {
  private let channel: FlutterMethodChannel
  private let canvas = LyricsCanvas(frame: .zero)
  private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
  private var status: NSStatusItem?
  private var mode = ""
  private var data: [String: Any] = [:]
  private var key: String { "lyrics.position." + mode }

  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "mikazsuki/desktop_lyrics", binaryMessenger: messenger)
    super.init()
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.level = .floating
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    canvas.wantsLayer = true
    panel.contentView = canvas
    canvas.dragged = { [weak self] in
      guard let self = self else { return }
      UserDefaults.standard.set(NSStringFromPoint(self.panel.frame.origin), forKey: self.key)
      self.render()
    }
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      switch call.method {
      case "listFonts": result(NSFontManager.shared.availableFontFamilies); return
      case "update":
        self.data = call.arguments as? [String: Any] ?? [:]
        self.mode = self.data["mode"] as? String ?? "floating"
        self.render()
      case "resetPosition":
        UserDefaults.standard.removeObject(forKey: self.key)
        self.render()
      case "hide":
        self.mode = ""
        self.canvas.cancelDrag()
        self.panel.orderOut(nil)
        self.removeStatus()
      case "show", "setPosition", "getPosition": break
      default: result(FlutterMethodNotImplemented); return
      }
      result(nil)
    }
  }

  private func removeStatus() {
    if let item = status { NSStatusBar.system.removeStatusItem(item); status = nil }
  }

  @objc private func action(_ sender: NSMenuItem) {
    channel.invokeMethod("onAction", arguments: sender.representedObject)
  }

  private func number(_ name: String) -> CGFloat {
    CGFloat((data[name] as? NSNumber)?.doubleValue ?? 0)
  }

  private func color(_ name: String, fallback: NSColor) -> NSColor {
    let rgb = (data[name] as? NSNumber)?.uint64Value ?? 0
    guard rgb != 0 else { return fallback }
    return NSColor(srgbRed: CGFloat((rgb >> 16) & 255)/255,
                   green: CGFloat((rgb >> 8) & 255)/255, blue: CGFloat(rgb & 255)/255, alpha: 1)
  }

  private func argbColor(_ name: String, fallback: NSColor) -> NSColor {
    let argb = (data[name] as? NSNumber)?.uint64Value ?? 0
    guard argb != 0 else { return fallback }
    let alpha = CGFloat((argb >> 24) & 255) / 255
    return NSColor(srgbRed: CGFloat((argb >> 16) & 255) / 255,
                   green: CGFloat((argb >> 8) & 255) / 255,
                   blue: CGFloat(argb & 255) / 255,
                   alpha: alpha > 0 ? alpha : 1)
  }

  private func render() {
    guard !mode.isEmpty, let main = NSScreen.main ?? NSScreen.screens.first else { return }
    let bar = mode == "taskbar"
    let vertical = mode == "vertical"
    let point = UserDefaults.standard.string(forKey: key).map { NSPointFromString($0) }
    let screen = NSScreen.screens.first { screen in
      point.map { screen.frame.contains($0) } ?? false
    } ?? main
    let area = screen.visibleFrame
    let percent = number("widthPercent") / 100
    let fraction: CGFloat = percent > 0 ? percent : (vertical ? 0.65 : (bar ? 0.25 : 0.52))
    let size = max(10, number("fontSize"))
    let bold = number("bold") == 1
    let requested = data["font"] as? String ?? ""
    let family = requested == "Microsoft YaHei UI" ? "" : requested
    let font = NSFontManager.shared.font(withFamily: family, traits: bold ? .boldFontMask : [],
                                         weight: bold ? 9 : 5, size: size)
      ?? NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
    let customColors = (data["customLyricColors"] as? Bool) ?? false
    let playedStart = argbColor("playedStart", fallback: color("accentColor", fallback: .white))
    let playedEnd = argbColor("playedEnd", fallback: playedStart)
    let unplayedStart = argbColor("unplayedStart", fallback: .white)
    let unplayedEnd = argbColor("unplayedEnd", fallback: unplayedStart)
    let gradVertical = (data["gradientVertical"] as? Bool) ?? false
    let useCustomOverlay = !bar
    let ink = bar
      ? (customColors ? playedEnd : color("ink", fallback: .labelColor))
      : unplayedStart
    let primary = data["text"] as? String ?? ""
    let secondary = data["translation"] as? String ?? ""
    let progress = min(1, max(0, number("progress")))
    let align = Int(number("align"))
    func styled(_ text: String, _ translated: Bool = false, plain: Bool = false) -> NSAttributedString {
      let paragraph = NSMutableParagraphStyle()
      paragraph.alignment = vertical || align == 1 ? .center : (align == 0 ? .left : .right)
      paragraph.lineBreakMode = .byClipping
      let face = translated ? NSFontManager.shared.convert(font, toSize: size * 0.78) : font
      var attrs: [NSAttributedString.Key: Any] = [
        .font: face,
        .foregroundColor: plain ? NSColor.white : ink,
        .paragraphStyle: paragraph
      ]
      if !bar && !plain {
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 3
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
        attrs[.shadow] = shadow
      }
      return NSAttributedString(string: text, attributes: attrs)
    }
    func fit(_ text: String, _ limit: CGFloat, _ translated: Bool = false, plain: Bool = false) -> NSAttributedString {
      let line = styled(text, translated, plain: plain)
      let extent = vertical ? line.size().height : line.size().width
      if extent <= limit { return line }
      let cells = vertical ? text.components(separatedBy: "\n") : text.map { String($0) }
      var count = max(1, Int(CGFloat(cells.count) * limit / extent))
      while count > 0 {
        let start = Int(CGFloat(cells.count - count) * progress)
        let part = styled(cells[start..<(start+count)].joined(separator: vertical ? "\n" : ""), translated, plain: plain)
        if (vertical ? part.size().height : part.size().width) <= limit || count == 1 { return part }
        count -= 1
      }
      return line
    }
    if bar {
      canvas.cancelDrag()
      if panel.isVisible { panel.orderOut(nil) }
      if status == nil {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        for (title, id) in [("上一首","prev"),("播放 / 暂停","toggle"),("下一首","next"),
                            ("显示翻译","menuTranslation"),("切换为桌面歌词","toggleMode"),("关闭歌词","close")] {
          let item = NSMenuItem(title: title, action: #selector(action(_:)), keyEquivalent: "")
          item.target = self
          item.representedObject = id
          menu.addItem(item)
        }
        status?.menu = menu
      }
      status?.menu?.items.first(where: { ($0.representedObject as? String) == "menuTranslation" })?.state =
        (data["showTranslation"] as? Bool ?? true) ? .on : .off
      let full = secondary.isEmpty ? primary : primary + "  ·  " + secondary
      let limit = min(main.frame.width * fraction, main.frame.width * 0.4)
      let title = fit(full.isEmpty ? "♫" : full, limit)
      status?.length = max(32, min(limit, ceil(styled(full).size().width) + 2) + 16)
      status?.button?.attributedTitle = title
      status?.button?.toolTip = full
      return
    }
    removeStatus()
    let cross = number("crossSize")
    let two = !secondary.isEmpty
    let width = min(area.width, vertical ? max(cross, size * (two ? 2.6 : 1.5) + 24) : area.width * fraction)
    let height = min(area.height, vertical ? area.height * fraction : max(cross, size * (two ? 3 : 1.6) + 24))
    let origin = point ?? NSPoint(x: vertical ? area.maxX-width-32 : area.midX-width/2,
                                  y: vertical ? area.midY-height/2 : area.minY+48)
    let frame = NSRect(x: max(area.minX,min(origin.x,area.maxX-width)),
                       y: max(area.minY,min(origin.y,area.maxY-height)),width: width,height: height)
    if !canvas.dragging && panel.frame != frame { panel.setFrame(frame, display: true) }
    panel.ignoresMouseEvents = data["locked"] as? Bool ?? false
    canvas.layer?.backgroundColor = color("paper", fallback: .black)
      .withAlphaComponent(max(panel.ignoresMouseEvents ? 0 : 0.01, number("opacity")/100)).cgColor
    canvas.layer?.cornerRadius = number("radius")
    let limit = max(1, (vertical ? height : width) - 24)
    let shadowLines = two ? [fit(primary, limit), fit(secondary, limit, true)] : [fit(primary, limit)]
    let plainLines = two ? [fit(primary, limit, false, plain: true), fit(secondary, limit, true, plain: true)]
                         : [fit(primary, limit, false, plain: true)]
    let total = shadowLines.reduce(CGFloat(0)) { $0 + ceil($1.size().height) } + (two ? 4 : 0)
    var y = (height-total)/2
    canvas.items = []
    for i in 0..<shadowLines.count {
      let line = shadowLines[i]
      let h = ceil(line.size().height)
      let w = vertical && two ? (width-16)/2 : width-16
      let x: CGFloat = vertical && two && i == 0 ? 8+w : 8
      let top = vertical ? (align == 1 ? (height-h)/2 : (align == 0 ? 12 : height-h-12)) : y
      let isPrimary = (i == 0)
      let baseStart = isPrimary ? unplayedStart : unplayedStart.withAlphaComponent(unplayedStart.alphaComponent * 0.9)
      let baseEnd = isPrimary ? unplayedEnd : unplayedEnd.withAlphaComponent(unplayedEnd.alphaComponent * 0.9)
      canvas.items.append(LyricsCanvas.RenderItem(
        plain: plainLines[i],
        shadow: line,
        rect: NSRect(x: x, y: top, width: w, height: h + 2),
        unplayedStart: baseStart,
        unplayedEnd: baseEnd,
        playedStart: playedStart,
        playedEnd: playedEnd,
        gradientVertical: gradVertical,
        progress: progress,
        vertical: vertical,
        isPrimary: isPrimary,
        align: align,
        useCustom: useCustomOverlay
      ))
      y += h+4
    }
    canvas.needsDisplay = true
    if !panel.isVisible { panel.orderFrontRegardless() }
  }
}
