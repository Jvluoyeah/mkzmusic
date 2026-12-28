import Carbon.HIToolbox
import Cocoa
import CoreAudio
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var folder: URL?
  private var lyrics: LyricsBridge?
  private var hotkeys: GlobalHotkeyBridge?
  private var audioOutput: AudioOutputObserver?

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
    hotkeys = GlobalHotkeyBridge(flutterViewController.engine.binaryMessenger)
    audioOutput = AudioOutputObserver(flutterViewController.engine.binaryMessenger)
  }
}

// Switching between two already connected devices does not change the device
// list. Notify Dart separately when CoreAudio changes the default route.
private final class AudioOutputObserver {
  private let system = AudioObjectID(kAudioObjectSystemObject)
  private var address = AudioObjectPropertyAddress(
    mSelector: kAudioHardwarePropertyDefaultOutputDevice,
    mScope: kAudioObjectPropertyScopeGlobal,
    mElement: 0
  )
  private let listener: AudioObjectPropertyListenerBlock

  init(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "lunote/audio_output", binaryMessenger: messenger)
    listener = { _, _ in
      channel.invokeMethod("defaultOutputChanged", arguments: nil)
    }
    AudioObjectAddPropertyListenerBlock(system, &address, .main, listener)
  }

  deinit {
    AudioObjectRemovePropertyListenerBlock(system, &address, .main, listener)
  }
}

private final class GlobalHotkeyBridge {
  private static let signature: OSType = 0x4C554E54 // 'LUNT'
  private let channel: FlutterMethodChannel
  private var eventHandler: EventHandlerRef?
  private var refs: [EventHotKeyRef] = []
  private var namesById: [UInt32: String] = [:]

  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "mikazsuki/player_keys",
      binaryMessenger: messenger
    )
    var eventType = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard),
      eventKind: UInt32(kEventHotKeyPressed)
    )
    let selfPtr = Unmanaged.passUnretained(self).toOpaque()
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, eventRef, userData in
        guard let eventRef = eventRef, let userData = userData else {
          return OSStatus(eventNotHandledErr)
        }
        let bridge = Unmanaged<GlobalHotkeyBridge>.fromOpaque(userData)
          .takeUnretainedValue()
        return bridge.handleHotKeyEvent(eventRef)
      },
      1,
      &eventType,
      selfPtr,
      &eventHandler
    )
    channel.setMethodCallHandler { [weak self] call, reply in
      guard let self = self else { reply([]); return }
      guard call.method == "replace" else {
        reply(FlutterMethodNotImplemented)
        return
      }
      guard let keys = call.arguments as? [String: Any] else {
        reply(FlutterError(code: "invalid", message: "Expected a key map", details: nil))
        return
      }
      reply(self.replace(keys))
    }
  }

  deinit {
    clear()
    if let handler = eventHandler {
      RemoveEventHandler(handler)
      eventHandler = nil
    }
    channel.setMethodCallHandler(nil)
  }

  private func clear() {
    for ref in refs {
      UnregisterEventHotKey(ref)
    }
    refs.removeAll()
    namesById.removeAll()
  }

  private func replace(_ keys: [String: Any]) -> [String] {
    clear()
    var conflicts: [String] = []
    var nextId: UInt32 = 1
    for (name, rawValue) in keys {
      let chord = (rawValue as? NSNumber)?.intValue ?? 0
      guard chord > 0, chord <= 0x0FFF,
            let keyCode = Self.carbonKeyCode(forWinVk: chord & 0xFF) else {
        conflicts.append(name)
        continue
      }
      let modifiers = Self.carbonModifiers(forChord: chord)
      guard modifiers != 0 else {
        conflicts.append(name)
        continue
      }
      var ref: EventHotKeyRef?
      let hotKeyID = EventHotKeyID(signature: Self.signature, id: nextId)
      let status = RegisterEventHotKey(
        keyCode,
        modifiers,
        hotKeyID,
        GetApplicationEventTarget(),
        0,
        &ref
      )
      if status == noErr, let registered = ref {
        refs.append(registered)
        namesById[nextId] = name
        nextId += 1
      } else {
        conflicts.append(name)
      }
    }
    return conflicts
  }

  private func handleHotKeyEvent(_ event: EventRef) -> OSStatus {
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
      event,
      EventParamName(kEventParamDirectObject),
      EventParamType(typeEventHotKeyID),
      nil,
      MemoryLayout<EventHotKeyID>.size,
      nil,
      &hotKeyID
    )
    guard status == noErr,
          hotKeyID.signature == Self.signature,
          let name = namesById[hotKeyID.id] else {
      return OSStatus(eventNotHandledErr)
    }
    DispatchQueue.main.async { [weak self] in
      self?.channel.invokeMethod("pressed", arguments: name)
    }
    return noErr
  }

  private static func carbonModifiers(forChord chord: Int) -> UInt32 {
    var mods: UInt32 = 0
    if (chord & 256) != 0 { mods |= UInt32(optionKey) }
    if (chord & 512) != 0 { mods |= UInt32(controlKey) }
    if (chord & 1024) != 0 { mods |= UInt32(shiftKey) }
    if (chord & 2048) != 0 { mods |= UInt32(cmdKey) }
    return mods
  }

  private static func carbonKeyCode(forWinVk vk: Int) -> UInt32? {
    switch vk {
    case 32: return UInt32(kVK_Space)
    case 37: return UInt32(kVK_LeftArrow)
    case 38: return UInt32(kVK_UpArrow)
    case 39: return UInt32(kVK_RightArrow)
    case 40: return UInt32(kVK_DownArrow)
    case 48: return UInt32(kVK_ANSI_0)
    case 49: return UInt32(kVK_ANSI_1)
    case 50: return UInt32(kVK_ANSI_2)
    case 51: return UInt32(kVK_ANSI_3)
    case 52: return UInt32(kVK_ANSI_4)
    case 53: return UInt32(kVK_ANSI_5)
    case 54: return UInt32(kVK_ANSI_6)
    case 55: return UInt32(kVK_ANSI_7)
    case 56: return UInt32(kVK_ANSI_8)
    case 57: return UInt32(kVK_ANSI_9)
    case 65: return UInt32(kVK_ANSI_A)
    case 66: return UInt32(kVK_ANSI_B)
    case 67: return UInt32(kVK_ANSI_C)
    case 68: return UInt32(kVK_ANSI_D)
    case 69: return UInt32(kVK_ANSI_E)
    case 70: return UInt32(kVK_ANSI_F)
    case 71: return UInt32(kVK_ANSI_G)
    case 72: return UInt32(kVK_ANSI_H)
    case 73: return UInt32(kVK_ANSI_I)
    case 74: return UInt32(kVK_ANSI_J)
    case 75: return UInt32(kVK_ANSI_K)
    case 76: return UInt32(kVK_ANSI_L)
    case 77: return UInt32(kVK_ANSI_M)
    case 78: return UInt32(kVK_ANSI_N)
    case 79: return UInt32(kVK_ANSI_O)
    case 80: return UInt32(kVK_ANSI_P)
    case 81: return UInt32(kVK_ANSI_Q)
    case 82: return UInt32(kVK_ANSI_R)
    case 83: return UInt32(kVK_ANSI_S)
    case 84: return UInt32(kVK_ANSI_T)
    case 85: return UInt32(kVK_ANSI_U)
    case 86: return UInt32(kVK_ANSI_V)
    case 87: return UInt32(kVK_ANSI_W)
    case 88: return UInt32(kVK_ANSI_X)
    case 89: return UInt32(kVK_ANSI_Y)
    case 90: return UInt32(kVK_ANSI_Z)
    case 112: return UInt32(kVK_F1)
    case 113: return UInt32(kVK_F2)
    case 114: return UInt32(kVK_F3)
    case 115: return UInt32(kVK_F4)
    case 116: return UInt32(kVK_F5)
    case 117: return UInt32(kVK_F6)
    case 118: return UInt32(kVK_F7)
    case 119: return UInt32(kVK_F8)
    case 120: return UInt32(kVK_F9)
    case 121: return UInt32(kVK_F10)
    case 122: return UInt32(kVK_F11)
    case 123: return UInt32(kVK_F12)
    default: return nil
    }
  }
}

private final class LyricsCanvas: NSView {
  enum VerticalRunKind { case upright, rotatedPunct, sideways, space }

  struct VerticalRun {
    let text: String
    let kind: VerticalRunKind
    var advance: CGFloat = 0
    var size: NSSize = .zero
  }

  struct RenderItem {
    let plain: NSAttributedString
    let shadow: NSAttributedString
    let rawText: String
    let font: NSFont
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

  private static func isVerticalSpace(_ cp: UInt32) -> Bool {
    cp == 0x20 || cp == 0x09 || cp == 0x3000
  }

  private static func isVerticalRotatedPunct(_ cp: UInt32) -> Bool {
    cp == 0x30FC || cp == 0x2013 || cp == 0x2014 || cp == 0x2015 ||
      cp == 0x2026 || cp == 0x22EF || cp == 0x301C || cp == 0xFF5E ||
      cp == 0xFF0D || (cp >= 0x3008 && cp <= 0x3011) ||
      (cp >= 0x3014 && cp <= 0x301B) || cp == 0xFF08 || cp == 0xFF09 ||
      cp == 0xFF1C || cp == 0xFF1E || cp == 0xFF3B || cp == 0xFF3D ||
      cp == 0xFF5B || cp == 0xFF5D
  }

  private static func isVerticalSideways(_ cp: UInt32) -> Bool {
    (cp >= 0x21 && cp <= 0x7E) ||
      (cp >= 0x00A1 && cp <= 0x024F && cp != 0x00B7) ||
      (cp >= 0x0370 && cp <= 0x04FF) ||
      (cp >= 0x2018 && cp <= 0x201F)
  }

  private static func buildVerticalRuns(_ columnText: String) -> [VerticalRun] {
    let graphemes = columnText.components(separatedBy: "\n").filter { !$0.isEmpty }
    if graphemes.isEmpty { return [] }
    let kinds: [VerticalRunKind] = graphemes.map { g in
      let cp = g.unicodeScalars.first?.value ?? 0
      if isVerticalSpace(cp) { return .space }
      if isVerticalRotatedPunct(cp) { return .rotatedPunct }
      if isVerticalSideways(cp) { return .sideways }
      return .upright
    }
    var runs: [VerticalRun] = []
    var i = 0
    while i < graphemes.count {
      let kind = kinds[i]
      if kind == .space {
        while i < graphemes.count && kinds[i] == .space { i += 1 }
        if !runs.isEmpty && i < graphemes.count {
          runs.append(VerticalRun(text: " ", kind: .space))
        }
        continue
      }
      if kind == .sideways {
        var merged = graphemes[i]
        i += 1
        while i < graphemes.count {
          if kinds[i] == .sideways {
            merged += graphemes[i]
            i += 1
          } else if kinds[i] == .space {
            var look = i
            while look < graphemes.count && kinds[look] == .space { look += 1 }
            if look < graphemes.count && kinds[look] == .sideways {
              merged += " "
              i = look
            } else {
              break
            }
          } else {
            break
          }
        }
        runs.append(VerticalRun(text: merged, kind: .sideways))
        continue
      }
      runs.append(VerticalRun(text: graphemes[i], kind: kind))
      i += 1
    }
    return runs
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

  private func drawVerticalItem(_ item: RenderItem) {
    var runs = Self.buildVerticalRuns(item.rawText)
    if runs.isEmpty { return }
    let area = max(16, item.rect.height - 8)
    let baseSize = item.font.pointSize
    func measure(_ sz: CGFloat) -> CGFloat {
      let drawFont = NSFontManager.shared.convert(item.font, toSize: sz)
      let attrs: [NSAttributedString.Key: Any] = [.font: drawFont]
      var total: CGFloat = 0
      for idx in runs.indices {
        switch runs[idx].kind {
        case .space:
          runs[idx].advance = sz * 0.48
          runs[idx].size = .zero
        case .upright:
          let s = (runs[idx].text as NSString).size(withAttributes: attrs)
          runs[idx].size = s
          runs[idx].advance = sz * 1.08
        case .rotatedPunct:
          let s = (runs[idx].text as NSString).size(withAttributes: attrs)
          runs[idx].size = s
          runs[idx].advance = sz * 1.04
        case .sideways:
          let s = (runs[idx].text as NSString).size(withAttributes: attrs)
          runs[idx].size = s
          runs[idx].advance = max(sz * 0.48, s.width + sz * 0.14)
        }
        total += runs[idx].advance
      }
      return total
    }

    var drawSize = baseSize
    var extent = measure(drawSize)
    if extent > area {
      let scale = extent <= area * 1.22 ? max(0.84, area / extent) : 0.92
      drawSize = max(10, baseSize * scale)
      extent = measure(drawSize)
    }
    let drawFont = NSFontManager.shared.convert(item.font, toSize: drawSize)
    let scroll = extent > area
      ? min(extent - area, max(0, item.progress * extent - area * 0.5))
      : 0
    let free = max(0, area - extent)
    let alignOff: CGFloat = item.align == 0 ? 0 : (item.align == 2 ? free : free * 0.5)
    let startY = item.rect.minY + 4 + alignOff - scroll
    let sweepY = startY + item.progress * extent
    let cx = item.rect.midX
    let shadow = NSShadow()
    shadow.shadowBlurRadius = 3
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.5)

    guard let ctx = NSGraphicsContext.current?.cgContext else { return }
    ctx.saveGState()
    ctx.clip(to: item.rect)
    var y = startY
    for run in runs {
      let y0 = y
      let y1 = y + run.advance
      y = y1
      if run.kind == .space { continue }
      if y1 < item.rect.minY - drawSize || y0 > item.rect.maxY + drawSize { continue }
      let midY = (y0 + y1) * 0.5
      let rotated = run.kind == .rotatedPunct || run.kind == .sideways
      let plainAttr = NSAttributedString(
        string: run.text,
        attributes: [.font: drawFont, .foregroundColor: NSColor.white]
      )
      let shadowAttr = NSAttributedString(
        string: run.text,
        attributes: [
          .font: drawFont,
          .foregroundColor: item.unplayedStart,
          .shadow: shadow,
        ]
      )
      let localW = ceil(run.size.width) + 2
      let localH = ceil(run.size.height) + 2
      let drawPass: (NSColor, NSColor, Bool) -> Void = { startC, endC, withShadow in
        ctx.saveGState()
        if rotated {
          ctx.translateBy(x: cx, y: midY)
          ctx.rotate(by: CGFloat.pi / 2)
          let r = NSRect(x: -localW / 2, y: -localH / 2, width: localW, height: localH)
          if withShadow { shadowAttr.draw(in: r) }
          self.drawFilled(plainAttr, in: r, start: startC, end: endC,
                          verticalGrad: !item.gradientVertical)
        } else {
          let r = NSRect(x: cx - localW / 2, y: midY - localH / 2, width: localW, height: localH)
          if withShadow { shadowAttr.draw(in: r) }
          self.drawFilled(plainAttr, in: r, start: startC, end: endC,
                          verticalGrad: item.gradientVertical)
        }
        ctx.restoreGState()
      }

      let sweeping = item.isPrimary && item.progress > 0.005
      if !sweeping || sweepY <= y0 {
        drawPass(item.unplayedStart, item.unplayedEnd, true)
      } else if sweepY >= y1 {
        drawPass(item.playedStart, item.playedEnd, true)
      } else {
        ctx.saveGState()
        ctx.clip(to: NSRect(x: item.rect.minX, y: item.rect.minY,
                            width: item.rect.width, height: max(0, sweepY - item.rect.minY)))
        drawPass(item.playedStart, item.playedEnd, true)
        ctx.restoreGState()
        ctx.saveGState()
        ctx.clip(to: NSRect(x: item.rect.minX, y: sweepY,
                            width: item.rect.width, height: max(0, item.rect.maxY - sweepY)))
        drawPass(item.unplayedStart, item.unplayedEnd, true)
        ctx.restoreGState()
      }
    }
    ctx.restoreGState()
  }

  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
    for item in items {
      if item.vertical && item.useCustom {
        drawVerticalItem(item)
        continue
      }
      if !item.useCustom {
        item.shadow.draw(in: item.rect)
        continue
      }
      item.shadow.draw(in: item.rect)
      drawFilled(item.plain, in: item.rect, start: item.unplayedStart,
                 end: item.unplayedEnd, verticalGrad: item.gradientVertical)
      if item.isPrimary && item.progress > 0.005,
         let ctx = NSGraphicsContext.current?.cgContext {
        let measuredW = min(item.rect.width, item.plain.size().width)
        let startX: CGFloat
        if item.align == 0 {
          startX = item.rect.minX
        } else if item.align == 2 {
          startX = item.rect.maxX - measuredW
        } else {
          startX = item.rect.midX - measuredW / 2
        }
        let clipRect = NSRect(x: startX, y: item.rect.minY,
                              width: measuredW * item.progress,
                              height: item.rect.height)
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
    let rawLines = two ? [primary, secondary] : [primary]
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
      let isPrimary = (i == 0)
      let itemFont = isPrimary ? font : NSFontManager.shared.convert(font, toSize: size * 0.78)
      let rect = vertical
        ? NSRect(x: x, y: 8, width: w, height: max(16, height - 16))
        : NSRect(x: x, y: y, width: w, height: h + 2)
      let baseStart = isPrimary ? unplayedStart : unplayedStart.withAlphaComponent(unplayedStart.alphaComponent * 0.9)
      let baseEnd = isPrimary ? unplayedEnd : unplayedEnd.withAlphaComponent(unplayedEnd.alphaComponent * 0.9)
      canvas.items.append(LyricsCanvas.RenderItem(
        plain: plainLines[i],
        shadow: line,
        rawText: rawLines[i],
        font: itemFont,
        rect: rect,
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
