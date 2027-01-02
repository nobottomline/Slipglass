import AppKit
import QuartzCore
import SlipglassCore

/// Native, non-activating floating pill for Live Call and optional Quick Bar.
/// Renders natively with AppKit (zero extra WKWebView) and shares Slipglass's
/// CaptureShield so sharingType = .none and opt-in Extra capture protection apply identically.
@MainActor final class FloatingPillPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  var onAnswer: (() -> Void)?
  var onScreen: (() -> Void)?
  var onToggleLive: (() -> Void)?
  var onTogglePause: (() -> Void)?
  var onStopLive: (() -> Void)?
  var onTogglePanel: (() -> Void)?
  var onOpenSettings: (() -> Void)?
  var onSelectLanguage: ((LiveLanguage) -> Void)?
  var onToggleAlwaysShow: (() -> Void)?

  private let pillView = FloatingPillView()
  private var hasCustomPosition = false
  private static let positionKeyPrefix = "floatingPillPosition."

  init(extraCaptureProtection: Bool = false) {
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: 260, height: 42),
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false)
    isReleasedWhenClosed = false
    level = .floating
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications]
    hidesOnDeactivate = false
    setProtectedContent(pillView, extraCaptureProtection: extraCaptureProtection, cornerRadius: 21)
    wireActions()
    placeOnScreen(NSScreen.main)
    NotificationCenter.default.addObserver(
      self, selector: #selector(windowDidMoveNotification),
      name: NSWindow.didMoveNotification, object: self)
    NotificationCenter.default.addObserver(
      self, selector: #selector(screenParametersChanged),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
  }

  private func wireActions() {
    pillView.onAnswer = { [weak self] in self?.onAnswer?() }
    pillView.onScreen = { [weak self] in self?.onScreen?() }
    pillView.onToggleLive = { [weak self] in self?.onToggleLive?() }
    pillView.onTogglePause = { [weak self] in self?.onTogglePause?() }
    pillView.onStopLive = { [weak self] in self?.onStopLive?() }
    pillView.onTogglePanel = { [weak self] in self?.onTogglePanel?() }
    pillView.onOpenSettings = { [weak self] in self?.onOpenSettings?() }
    pillView.onSelectLanguage = { [weak self] lang in self?.onSelectLanguage?(lang) }
    pillView.onToggleAlwaysShow = { [weak self] in self?.onToggleAlwaysShow?() }
  }

  func setExtraCaptureProtection(_ enabled: Bool) {
    (contentView as? CaptureShield)?.setExtraCaptureProtection(enabled)
  }

  func update(
    liveState: LiveCallController.State,
    hint: String?,
    alwaysShow: Bool,
    language: LiveLanguage,
    panelVisible: Bool,
    answerShortcut: String,
    screenShortcut: String,
    liveShortcut: String,
    panelShortcut: String
  ) {
    let shouldShow: Bool
    switch liveState {
    case .idle: shouldShow = alwaysShow
    case .downloading, .starting, .listening, .paused, .error: shouldShow = true
    }

    guard shouldShow else {
      if isVisible { orderOut(nil) }
      return
    }

    let desiredWidth = pillView.configure(
      liveState: liveState,
      hint: hint,
      language: language,
      alwaysShow: alwaysShow,
      panelVisible: panelVisible,
      answerShortcut: answerShortcut,
      screenShortcut: screenShortcut,
      liveShortcut: liveShortcut,
      panelShortcut: panelShortcut)

    let targetWidth = max(168, min(460, ceil(desiredWidth)))
    let targetHeight: CGFloat = 42
    if abs(frame.width - targetWidth) > 0.5 || abs(frame.height - targetHeight) > 0.5 {
      let centerX = frame.midX
      let bottomY = frame.minY
      var next = NSRect(
        x: round(centerX - targetWidth / 2), y: round(bottomY),
        width: targetWidth, height: targetHeight)
      if let area = (screen ?? NSScreen.main)?.visibleFrame {
        next = clamped(next, inside: area)
      }
      setFrame(next, display: true)
    }

    if !isVisible {
      if !hasCustomPosition {
        placeOnScreen(ScreenInput.pointerDisplay ?? NSScreen.main)
      } else if let area = (screen ?? NSScreen.main)?.visibleFrame {
        setFrame(clamped(frame, inside: area), display: true)
      }
      orderFrontRegardless()
    }
    (contentView as? CaptureShield)?.refresh()
  }

  func presentAtCurrentPosition() {
    if !hasCustomPosition {
      placeOnScreen(ScreenInput.pointerDisplay ?? NSScreen.main)
    }
    orderFrontRegardless()
    (contentView as? CaptureShield)?.refresh()
  }

  private func displayKey(for screen: NSScreen?) -> String? {
    guard let id = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
    else { return nil }
    return Self.positionKeyPrefix + id.stringValue
  }

  private func placeOnScreen(_ target: NSScreen?) {
    guard let screen = target ?? NSScreen.main else { return }
    let area = screen.visibleFrame
    if let key = displayKey(for: screen),
      let saved = UserDefaults.standard.string(forKey: key)
    {
      let pt = NSPointFromString(saved)
      if pt.x.isFinite && pt.y.isFinite {
        hasCustomPosition = true
        let rect = NSRect(
          x: round(pt.x - frame.width / 2), y: round(pt.y),
          width: frame.width, height: frame.height)
        setFrame(clamped(rect, inside: area), display: true)
        return
      }
    }
    hasCustomPosition = false
    let rect = NSRect(
      x: round(area.midX - frame.width / 2),
      y: round(area.minY + 18),
      width: frame.width,
      height: frame.height)
    setFrame(clamped(rect, inside: area), display: true)
  }

  private func clamped(_ rect: NSRect, inside area: NSRect) -> NSRect {
    let margin: CGFloat = 12
    let minX = area.minX + margin
    let maxX = max(minX, area.maxX - rect.width - margin)
    let minY = area.minY + margin
    let maxY = max(minY, area.maxY - rect.height - margin)
    return NSRect(
      x: min(max(rect.minX, minX), maxX),
      y: min(max(rect.minY, minY), maxY),
      width: rect.width,
      height: rect.height)
  }

  @objc private func windowDidMoveNotification() {
    guard isVisible, let screen, let key = displayKey(for: screen) else { return }
    // Save center-X and bottom-Y so width changes expand symmetrically around the user's anchor.
    let anchor = NSPoint(x: frame.midX, y: frame.minY)
    UserDefaults.standard.set(NSStringFromPoint(anchor), forKey: key)
    hasCustomPosition = true
  }

  @objc private func screenParametersChanged() {
    guard isVisible, let area = (screen ?? NSScreen.main)?.visibleFrame else { return }
    setFrame(clamped(frame, inside: area), display: true)
  }
}

@MainActor private final class PillIconButton: NSButton {
  private var tracking: NSTrackingArea?
  private var hovered = false
  var hoverFill: NSColor = NSColor.labelColor.withAlphaComponent(0.09)
  var activeTint: NSColor = .labelColor

  init(symbol: String, accessibility: String, target: AnyObject, action: Selector) {
    super.init(frame: NSRect(x: 0, y: 0, width: 28, height: 28))
    isBordered = false
    bezelStyle = .regularSquare
    imagePosition = .imageOnly
    wantsLayer = true
    layer?.cornerRadius = 14
    layer?.cornerCurve = .continuous
    setAccessibilityLabel(accessibility)
    setSymbol(symbol)
    self.target = target
    self.action = action
    translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: 28),
      heightAnchor.constraint(equalToConstant: 28),
    ])
  }

  required init?(coder: NSCoder) { nil }

  func setSymbol(_ name: String) {
    let config = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
    let img = NSImage(systemSymbolName: name, accessibilityDescription: accessibilityLabel())?
      .withSymbolConfiguration(config)
    image = img
    contentTintColor = activeTint
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracking { removeTrackingArea(tracking) }
    let area = NSTrackingArea(
      rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
      owner: self, userInfo: nil)
    addTrackingArea(area)
    tracking = area
  }

  override func mouseEntered(with event: NSEvent) {
    hovered = true
    updateBackground()
  }

  override func mouseExited(with event: NSEvent) {
    hovered = false
    updateBackground()
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    updateBackground()
  }

  private func updateBackground() {
    effectiveAppearance.performAsCurrentDrawingAppearance {
      layer?.backgroundColor = (hovered && isEnabled) ? hoverFill.cgColor : NSColor.clear.cgColor
    }
  }
}

@MainActor private final class PillAccentButton: NSButton {
  private var tracking: NSTrackingArea?
  private var hovered = false
  private var accentReady = true

  init(title: String, target: AnyObject, action: Selector) {
    super.init(frame: .zero)
    isBordered = false
    wantsLayer = true
    layer?.cornerRadius = 14
    layer?.cornerCurve = .continuous
    self.title = title
    self.target = target
    self.action = action
    translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([heightAnchor.constraint(equalToConstant: 28)])
    updateStyle()
  }

  required init?(coder: NSCoder) { nil }

  func setReady(_ ready: Bool, title: String) {
    accentReady = ready
    self.title = title
    isEnabled = true
    updateStyle()
  }

  override var intrinsicContentSize: NSSize {
    let base = super.intrinsicContentSize
    return NSSize(width: max(68, base.width + 20), height: 28)
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracking { removeTrackingArea(tracking) }
    let area = NSTrackingArea(
      rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
      owner: self, userInfo: nil)
    addTrackingArea(area)
    tracking = area
  }

  override func mouseEntered(with event: NSEvent) {
    hovered = true
    updateStyle()
  }

  override func mouseExited(with event: NSEvent) {
    hovered = false
    updateStyle()
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    updateStyle()
  }

  private func updateStyle() {
    let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let bg: NSColor
    let fg: NSColor
    if accentReady {
      if dark {
        bg = hovered
          ? NSColor(srgbRed: 0.44, green: 0.94, blue: 0.87, alpha: 1)
          : NSColor(srgbRed: 0.37, green: 0.92, blue: 0.83, alpha: 1)
        fg = NSColor(srgbRed: 0.04, green: 0.14, blue: 0.13, alpha: 1)
      } else {
        bg = hovered
          ? NSColor(srgbRed: 0.05, green: 0.40, blue: 0.37, alpha: 1)
          : NSColor(srgbRed: 0.06, green: 0.46, blue: 0.43, alpha: 1)
        fg = .white
      }
    } else {
      bg = dark
        ? NSColor.white.withAlphaComponent(hovered ? 0.12 : 0.08)
        : NSColor.black.withAlphaComponent(hovered ? 0.08 : 0.05)
      fg = .secondaryLabelColor
    }
    effectiveAppearance.performAsCurrentDrawingAppearance {
      layer?.backgroundColor = bg.cgColor
    }
    attributedTitle = NSAttributedString(
      string: title,
      attributes: [
        .font: NSFont.systemFont(ofSize: 12.5, weight: .semibold),
        .foregroundColor: fg,
      ])
  }
}

@MainActor private final class PillAudioBarsView: NSView {
  private var bars = [CALayer]()
  private let weights: [CGFloat] = [0.65, 1.0, 0.78]
  private var lastLevel = 0.0
  private var lastPaused = false

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: 13),
      heightAnchor.constraint(equalToConstant: 14),
    ])
    for i in 0..<3 {
      let bar = CALayer()
      bar.cornerRadius = 1.25
      bar.frame = CGRect(x: CGFloat(i) * 5, y: 5, width: 2.5, height: 4)
      layer?.addSublayer(bar)
      bars.append(bar)
    }
    update(level: 0, paused: false)
  }

  required init?(coder: NSCoder) { nil }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    update(level: lastLevel, paused: lastPaused)
  }

  func update(level: Double, paused: Bool) {
    lastLevel = level
    lastPaused = paused
    let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let color: NSColor
    if paused {
      color = NSColor.systemOrange.withAlphaComponent(0.85)
    } else if dark {
      color = NSColor(srgbRed: 0.37, green: 0.92, blue: 0.83, alpha: 1)
    } else {
      color = NSColor(srgbRed: 0.06, green: 0.46, blue: 0.43, alpha: 1)
    }
    effectiveAppearance.performAsCurrentDrawingAppearance {
      CATransaction.begin()
      CATransaction.setAnimationDuration(0.08)
      for (idx, bar) in bars.enumerated() {
        let amp = paused ? 0.0 : max(0.0, min(1.0, level)) * Double(weights[idx])
        let h = CGFloat(3.5 + amp * 10.5)
        let y = (14.0 - h) / 2.0
        bar.frame = CGRect(x: CGFloat(idx) * 5, y: y, width: 2.5, height: h)
        bar.backgroundColor = color.cgColor
      }
      CATransaction.commit()
    }
  }
}

@MainActor private final class FloatingPillView: NSView {
  var onAnswer: (() -> Void)?
  var onScreen: (() -> Void)?
  var onToggleLive: (() -> Void)?
  var onTogglePause: (() -> Void)?
  var onStopLive: (() -> Void)?
  var onTogglePanel: (() -> Void)?
  var onOpenSettings: (() -> Void)?
  var onSelectLanguage: ((LiveLanguage) -> Void)?
  var onToggleAlwaysShow: (() -> Void)?

  private let effect = NSVisualEffectView()
  private let stack = NSStackView()

  // Live Call widgets
  private let statusDot = NSView()
  private let audioBars = PillAudioBarsView()
  private let statusLabel = NSTextField(labelWithString: "")
  private let langBadge = NSTextField(labelWithString: "")
  private let progressBar = NSProgressIndicator()
  private lazy var answerButton = PillAccentButton(
    title: "Answer", target: self, action: #selector(handleAnswer))
  private lazy var screenButton = PillIconButton(
    symbol: "viewfinder", accessibility: "Capture screen", target: self,
    action: #selector(handleScreen))
  private lazy var pauseButton = PillIconButton(
    symbol: "pause.fill", accessibility: "Pause Live Call", target: self,
    action: #selector(handleTogglePause))
  private lazy var stopButton = PillIconButton(
    symbol: "stop.fill", accessibility: "Stop Live Call", target: self,
    action: #selector(handleStopLive))

  // Idle Quick Bar widgets
  private lazy var idleLiveButton = PillAccentButton(
    title: "Live Call", target: self, action: #selector(handleToggleLive))
  private lazy var panelButton = PillIconButton(
    symbol: "rectangle.righthalf.inset.filled", accessibility: "Show or hide panel", target: self,
    action: #selector(handleTogglePanel))
  private lazy var moreButton = PillIconButton(
    symbol: "ellipsis", accessibility: "More options", target: self,
    action: #selector(handleMoreMenu))

  private var currentLanguage: LiveLanguage = .auto
  private var currentAlwaysShow = false
  private var currentPanelVisible = false
  private var currentPanelShortcut = ""
  private var currentLiveActive = false
  private var statusDotColor: NSColor = .systemTeal
  private var statusLabelMaxWidth: NSLayoutConstraint?

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    effect.material = .hudWindow
    effect.blendingMode = .behindWindow
    effect.state = .active
    effect.translatesAutoresizingMaskIntoConstraints = false
    addSubview(effect)

    stack.orientation = .horizontal
    stack.alignment = .centerY
    stack.spacing = 6
    stack.edgeInsets = NSEdgeInsets(top: 0, left: 7, bottom: 0, right: 7)
    stack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stack)

    NSLayoutConstraint.activate([
      effect.leadingAnchor.constraint(equalTo: leadingAnchor),
      effect.trailingAnchor.constraint(equalTo: trailingAnchor),
      effect.topAnchor.constraint(equalTo: topAnchor),
      effect.bottomAnchor.constraint(equalTo: bottomAnchor),
      stack.leadingAnchor.constraint(equalTo: leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: trailingAnchor),
      stack.topAnchor.constraint(equalTo: topAnchor),
      stack.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])

    statusDot.wantsLayer = true
    statusDot.layer?.cornerRadius = 4
    statusDot.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      statusDot.widthAnchor.constraint(equalToConstant: 8),
      statusDot.heightAnchor.constraint(equalToConstant: 8),
    ])

    statusLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
    statusLabel.textColor = .labelColor
    statusLabel.lineBreakMode = .byTruncatingTail
    statusLabel.maximumNumberOfLines = 1
    statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    statusLabel.setContentHuggingPriority(.required, for: .horizontal)
    let maxW = statusLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 210)
    maxW.isActive = true
    statusLabelMaxWidth = maxW

    langBadge.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
    langBadge.textColor = .secondaryLabelColor
    langBadge.setContentHuggingPriority(.required, for: .horizontal)

    progressBar.style = .bar
    progressBar.isIndeterminate = false
    progressBar.minValue = 0
    progressBar.maxValue = 1
    progressBar.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([progressBar.widthAnchor.constraint(equalToConstant: 72)])

    stopButton.hoverFill = NSColor.systemRed.withAlphaComponent(0.16)
  }

  required init?(coder: NSCoder) { nil }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    effectiveAppearance.performAsCurrentDrawingAppearance {
      statusDot.layer?.backgroundColor = statusDotColor.cgColor
    }
  }

  private func setStatusDot(_ color: NSColor) {
    statusDotColor = color
    effectiveAppearance.performAsCurrentDrawingAppearance {
      statusDot.layer?.backgroundColor = color.cgColor
    }
  }

  override func mouseDown(with event: NSEvent) {
    window?.performDrag(with: event)
  }

  func configure(
    liveState: LiveCallController.State,
    hint: String?,
    language: LiveLanguage,
    alwaysShow: Bool,
    panelVisible: Bool,
    answerShortcut: String,
    screenShortcut: String,
    liveShortcut: String,
    panelShortcut: String
  ) -> CGFloat {
    currentLanguage = language
    currentAlwaysShow = alwaysShow
    currentPanelVisible = panelVisible
    currentPanelShortcut = panelShortcut
    currentLiveActive = liveState.isActive

    for view in stack.arrangedSubviews {
      stack.removeArrangedSubview(view)
      view.removeFromSuperview()
    }

    screenButton.toolTip = screenShortcut.isEmpty
      ? "Capture screen" : "Capture screen (\(screenShortcut))"
    panelButton.toolTip = panelShortcut.isEmpty
      ? (panelVisible ? "Hide panel" : "Show panel")
      : "\(panelVisible ? "Hide panel" : "Show panel") (\(panelShortcut))"

    switch liveState {
    case .idle:
      stack.edgeInsets = NSEdgeInsets(top: 0, left: 7, bottom: 0, right: 7)
      idleLiveButton.setReady(true, title: "Live Call")
      idleLiveButton.toolTip = liveShortcut.isEmpty
        ? "Start Live Call" : "Start Live Call (\(liveShortcut))"
      stack.addArrangedSubview(idleLiveButton)
      stack.addArrangedSubview(screenButton)
      stack.addArrangedSubview(panelButton)
      stack.addArrangedSubview(moreButton)

    case .downloading(let progress, _):
      stack.edgeInsets = NSEdgeInsets(top: 0, left: 13, bottom: 0, right: 7)
      statusLabelMaxWidth?.constant = 160
      setStatusDot(.systemTeal)
      let pct = Int(round(min(max(progress, 0), 1) * 100))
      statusLabel.stringValue = "Speech model \(pct)%"
      progressBar.doubleValue = progress
      stopButton.setSymbol("xmark")
      stopButton.toolTip = "Cancel download"
      stack.addArrangedSubview(statusDot)
      stack.addArrangedSubview(statusLabel)
      stack.addArrangedSubview(progressBar)
      stack.addArrangedSubview(stopButton)

    case .starting:
      stack.edgeInsets = NSEdgeInsets(top: 0, left: 13, bottom: 0, right: 7)
      statusLabelMaxWidth?.constant = 180
      setStatusDot(.systemTeal)
      statusLabel.stringValue = "Starting Live Call…"
      stopButton.setSymbol("xmark")
      stopButton.toolTip = "Cancel"
      stack.addArrangedSubview(statusDot)
      stack.addArrangedSubview(statusLabel)
      stack.addArrangedSubview(stopButton)

    case .listening(_, let hasSpeech, let hasNewSpeech, let level, let detectedLang):
      stack.edgeInsets = NSEdgeInsets(top: 0, left: 13, bottom: 0, right: 7)
      statusLabelMaxWidth?.constant = hint != nil ? 175 : 64
      audioBars.update(level: level, paused: false)
      statusLabel.stringValue = hint ?? liveState.timerText
      langBadge.stringValue = detectedLang ?? (language == .auto ? "" : language.rawValue.uppercased())
      answerButton.setReady(hasSpeech && hasNewSpeech, title: "Answer")
      answerButton.toolTip = answerShortcut.isEmpty
        ? "Answer latest question" : "Answer latest question (\(answerShortcut))"
      pauseButton.setSymbol("pause.fill")
      pauseButton.toolTip = "Pause listening"
      stopButton.setSymbol("stop.fill")
      stopButton.toolTip = "Stop Live Call"
      stack.addArrangedSubview(audioBars)
      stack.addArrangedSubview(statusLabel)
      if !langBadge.stringValue.isEmpty && hint == nil {
        stack.addArrangedSubview(langBadge)
      }
      stack.addArrangedSubview(answerButton)
      stack.addArrangedSubview(screenButton)
      stack.addArrangedSubview(pauseButton)
      stack.addArrangedSubview(stopButton)
      stack.addArrangedSubview(moreButton)

    case .paused(_, let hasSpeech, let hasNewSpeech, let detectedLang):
      stack.edgeInsets = NSEdgeInsets(top: 0, left: 13, bottom: 0, right: 7)
      statusLabelMaxWidth?.constant = hint != nil ? 175 : 112
      audioBars.update(level: 0, paused: true)
      statusLabel.stringValue = hint ?? "Paused · \(liveState.timerText)"
      langBadge.stringValue = detectedLang ?? ""
      answerButton.setReady(hasSpeech && hasNewSpeech, title: "Answer")
      answerButton.toolTip = answerShortcut.isEmpty
        ? "Answer latest question" : "Answer latest question (\(answerShortcut))"
      pauseButton.setSymbol("play.fill")
      pauseButton.toolTip = "Resume listening"
      stopButton.setSymbol("stop.fill")
      stopButton.toolTip = "Stop Live Call"
      stack.addArrangedSubview(audioBars)
      stack.addArrangedSubview(statusLabel)
      stack.addArrangedSubview(answerButton)
      stack.addArrangedSubview(screenButton)
      stack.addArrangedSubview(pauseButton)
      stack.addArrangedSubview(stopButton)
      stack.addArrangedSubview(moreButton)

    case .error(let message):
      stack.edgeInsets = NSEdgeInsets(top: 0, left: 13, bottom: 0, right: 7)
      statusLabelMaxWidth?.constant = 220
      setStatusDot(.systemOrange)
      statusLabel.stringValue = message
      idleLiveButton.setReady(true, title: "Retry")
      idleLiveButton.toolTip = "Retry Live Call"
      stopButton.setSymbol("xmark")
      stopButton.toolTip = "Dismiss"
      stack.addArrangedSubview(statusDot)
      stack.addArrangedSubview(statusLabel)
      stack.addArrangedSubview(idleLiveButton)
      stack.addArrangedSubview(stopButton)
    }

    stack.layoutSubtreeIfNeeded()
    return stack.fittingSize.width
  }

  @objc private func handleAnswer() { onAnswer?() }
  @objc private func handleScreen() { onScreen?() }
  @objc private func handleToggleLive() { onToggleLive?() }
  @objc private func handleTogglePause() { onTogglePause?() }
  @objc private func handleStopLive() { onStopLive?() }
  @objc private func handleTogglePanel() { onTogglePanel?() }

  @objc private func handleMoreMenu() {
    let menu = NSMenu()
    let langItem = NSMenuItem(title: "Speech Language", action: nil, keyEquivalent: "")
    let langMenu = NSMenu()
    for option in LiveLanguage.allCases {
      let item = NSMenuItem(
        title: option.label, action: #selector(selectLanguageItem(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = option.rawValue
      item.state = option == currentLanguage ? .on : .off
      langMenu.addItem(item)
    }
    langItem.submenu = langMenu
    menu.addItem(langItem)

    let panelTitle = (currentPanelVisible ? "Hide Panel" : "Show Panel")
      + (currentPanelShortcut.isEmpty ? "" : "  \(currentPanelShortcut)")
    let panelItem = NSMenuItem(
      title: panelTitle, action: #selector(handleTogglePanel), keyEquivalent: "")
    panelItem.target = self
    menu.addItem(panelItem)

    let settingsItem = NSMenuItem(
      title: "Settings…", action: #selector(handleOpenSettings), keyEquivalent: "")
    settingsItem.target = self
    menu.addItem(settingsItem)

    menu.addItem(.separator())
    let alwaysItem = NSMenuItem(
      title: "Always Show Floating Bar", action: #selector(handleToggleAlwaysShow), keyEquivalent: "")
    alwaysItem.target = self
    alwaysItem.state = currentAlwaysShow ? .on : .off
    menu.addItem(alwaysItem)

    let origin = NSPoint(x: 0, y: moreButton.bounds.height + 6)
    menu.popUp(positioning: nil, at: origin, in: moreButton)
  }

  @objc private func handleOpenSettings() { onOpenSettings?() }
  @objc private func handleToggleAlwaysShow() { onToggleAlwaysShow?() }

  @objc private func selectLanguageItem(_ sender: NSMenuItem) {
    guard let raw = sender.representedObject as? String,
      let lang = LiveLanguage(rawValue: raw)
    else { return }
    onSelectLanguage?(lang)
  }
}
