// Overlay window controller for break scrims and single-panel friction cards.

import AppKit
import QuartzCore
import SwiftUI

/// Identifies the currently presented overlay category.
public enum ActiveOverlayKind: Equatable, Sendable {
    case none
    case breakOverlay
    case friction
}

/// Manages break scrim panels across displays and single-display floating friction cards.
@MainActor
public final class OverlayWindowController: ObservableObject {
    private var overlayPanels: [NSPanel] = []
    private weak var activeBreakPanel: NSPanel?
    private var breakIsDuskCueActive: Bool = false
    private nonisolated(unsafe) var screenParametersObserver: (any NSObjectProtocol)?

    /// Exposed internally for tests inspecting active panels.
    internal var currentOverlayPanels: [NSPanel] { overlayPanels }

    /// Exposed internally so tests and hot-plug logic can inspect the active friction session.
    internal private(set) var activeSession: OverlaySession?

    /// Invoked after overlays are dismissed.
    public var onOverlaysDismissed: (() -> Void)?

    /// Indicates whether an overlay is currently displayed on at least one screen.
    public private(set) var isShowingOverlay: Bool = false

    /// Indicates which overlay category is currently displayed.
    public private(set) var activeOverlayKind: ActiveOverlayKind = .none

    /// Exposed internally so tests can invoke the wrapped break-glass callback directly.
    internal private(set) var activeBreakGlassHandler: ((String) -> Bool)?

    private static let frictionCardSize = NSSize(width: 480, height: 560)
    /// Duration of the window-level slow fade-in when presenting a break overlay.
    public static let breakFadeInDuration: TimeInterval = 1.1

    /// Creates an overlay window controller that tracks display configuration changes.
    public init() {
        screenParametersObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.repositionPanels()
            }
        }
    }

    deinit {
        if let observer = screenParametersObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    /// Shows a frosted break overlay on the active display and opaque scrims on secondary displays.
    public func presentBreakOverlay(
        scheduler: BreakScheduler,
        type: BreakType,
        duration: TimeInterval,
        strictMode: Bool = false,
        isDuskCueActive: Bool = false,
        onSkip: @escaping () -> Void,
        onPostpone: @escaping () -> Void
    ) {
        tearDownPanels(notify: false)
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }

        let skipAction: () -> Void = { [weak self] in
            self?.dismissBreakOverlay()
            onSkip()
        }
        let postponeAction: () -> Void = { [weak self] in
            self?.dismissBreakOverlay()
            onPostpone()
        }

        let view = BreakOverlayView(
            scheduler: scheduler,
            type: type,
            duration: duration,
            strictMode: strictMode,
            isDuskCueActive: isDuskCueActive,
            onSkip: skipAction,
            onPostpone: postponeAction
        )

        let activeScreen = resolveActiveScreen(from: screens)
        let primaryPanel = createBreakPrimaryPanel(
            for: activeScreen,
            rootView: AnyView(view),
            onEscape: strictMode ? nil : skipAction,
            onPostpone: strictMode ? nil : postponeAction
        )

        let shouldAnimateFade = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            && ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
        let initialAlpha: CGFloat = shouldAnimateFade ? 0.0 : 1.0
        primaryPanel.alphaValue = initialAlpha

        let scrimColor = ForestTheme.scrimNSColor(isDusk: isDuskCueActive)
        var panels: [NSPanel] = [primaryPanel]
        for screen in screens where screen != activeScreen {
            let scrimPanel = createSecondaryScrimPanel(for: screen, scrimColor: scrimColor)
            scrimPanel.alphaValue = initialAlpha
            scrimPanel.orderFrontRegardless()
            panels.append(scrimPanel)
        }

        primaryPanel.makeKeyAndOrderFront(nil)
        if shouldAnimateFade {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.breakFadeInDuration
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                for panel in panels {
                    panel.animator().alphaValue = 1.0
                }
            }
        }
        overlayPanels = panels
        activeBreakPanel = primaryPanel
        breakIsDuskCueActive = isDuskCueActive
        isShowingOverlay = true
        activeOverlayKind = .breakOverlay
    }

    /// Shows a single floating breathing delay card on the active display unless suppressed by a break overlay.
    @discardableResult
    public func presentFrictionOverlay(
        appName: String,
        domainName: String?,
        duration: TimeInterval,
        cooldownDuration: TimeInterval = 900.0,
        focusPhase: FocusPhase = .daytime,
        isStrictCurfew: Bool = false,
        isDuskCueActive: Bool = false,
        isFocusLocked: Bool = false,
        canUseBreakGlass: Bool = false,
        breakGlassWaitSeconds: TimeInterval = 30.0,
        breakGlassMinNoteLength: Int = 4,
        onProceed: @escaping () -> Void,
        onBreakGlass: ((String) -> Bool)? = nil,
        onCloseApp: @escaping () -> Void
    ) -> Bool {
        guard activeOverlayKind != .breakOverlay, !NSScreen.screens.isEmpty else {
            return false
        }

        tearDownPanels(notify: false)
        let screens = NSScreen.screens
        let activeScreen = resolveActiveScreen(from: screens)

        let session = OverlaySession(
            duration: duration,
            breakGlassWaitSeconds: breakGlassWaitSeconds
        )
        let wrappedBreakGlass: ((String) -> Bool)? = onBreakGlass.map { handler in
            { [weak self] note in
                let consumed = handler(note)
                if consumed {
                    self?.dismissOverlays()
                }
                return consumed
            }
        }
        let closeAction: () -> Void = { [weak self] in
            self?.dismissOverlays()
            onCloseApp()
        }

        let view = BreathingBubbleView(
            appName: appName,
            domainName: domainName,
            duration: duration,
            cooldownDuration: cooldownDuration,
            focusPhase: focusPhase,
            isStrictCurfew: isStrictCurfew,
            isDuskCueActive: isDuskCueActive,
            isFocusLocked: isFocusLocked,
            canUseBreakGlass: canUseBreakGlass,
            breakGlassWaitSeconds: breakGlassWaitSeconds,
            breakGlassMinNoteLength: breakGlassMinNoteLength,
            onProceed: { [weak self] in
                self?.dismissOverlays()
                onProceed()
            },
            onBreakGlass: wrappedBreakGlass,
            onCloseApp: closeAction,
            session: session
        )

        let panel = createFrictionCardPanel(
            for: activeScreen,
            rootView: AnyView(view),
            onEscape: closeAction
        )
        panel.makeKeyAndOrderFront(nil)

        overlayPanels = [panel]
        activeSession = session
        activeBreakGlassHandler = wrappedBreakGlass
        isShowingOverlay = true
        activeOverlayKind = .friction
        return true
    }

    /// Dismisses overlays only when a break overlay is currently active.
    public func dismissBreakOverlay() {
        guard activeOverlayKind == .breakOverlay else { return }
        dismissOverlays()
    }

    /// Dismisses all active overlay panels and cancels any active session timers.
    public func dismissOverlays() {
        let wasShowing = isShowingOverlay || !overlayPanels.isEmpty || activeSession != nil
        tearDownPanels(notify: wasShowing)
    }

    // MARK: - Panel Builders

    func createOverlayPanel(for screen: NSScreen, rootView: AnyView) -> NSPanel {
        createBreakPrimaryPanel(
            for: screen,
            rootView: rootView,
            onEscape: nil,
            onPostpone: nil
        )
    }

    private func createBreakPrimaryPanel(
        for screen: NSScreen,
        rootView: AnyView,
        onEscape: (() -> Void)?,
        onPostpone: (() -> Void)?
    ) -> NSPanel {
        let panel = KeyableOverlayPanel(
            contentRect: NSRect(origin: .zero, size: screen.frame.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        panel.onEscape = onEscape
        panel.onPostpone = onPostpone
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.hasShadow = false
        panel.ignoresMouseEvents = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = NSRect(origin: .zero, size: screen.frame.size)
        hostingView.autoresizingMask = [.width, .height]
        panel.contentView = hostingView
        return panel
    }

    private func createSecondaryScrimPanel(for screen: NSScreen, scrimColor: NSColor) -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: screen.frame.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        panel.level = .screenSaver
        panel.isOpaque = true
        panel.backgroundColor = scrimColor
        panel.hasShadow = false
        panel.ignoresMouseEvents = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let scrimView = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        scrimView.autoresizingMask = [.width, .height]
        panel.contentView = scrimView
        return panel
    }

    private func createFrictionCardPanel(
        for screen: NSScreen,
        rootView: AnyView,
        onEscape: @escaping () -> Void
    ) -> NSPanel {
        let cardFrame = centeredCardFrame(on: screen)
        let panel = KeyableOverlayPanel(
            contentRect: cardFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        panel.onEscape = onEscape
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = NSRect(origin: .zero, size: cardFrame.size)
        hostingView.autoresizingMask = [.width, .height]
        panel.contentView = hostingView
        return panel
    }

    // MARK: - Helpers

    private func tearDownPanels(notify: Bool) {
        activeSession?.cancel()
        activeSession = nil

        for panel in overlayPanels {
            panel.contentView = nil
            panel.orderOut(nil)
        }
        overlayPanels.removeAll()
        activeBreakPanel = nil
        activeBreakGlassHandler = nil
        isShowingOverlay = false
        activeOverlayKind = .none

        if notify {
            onOverlaysDismissed?()
        }
    }

    private func resolveActiveScreen(from screens: [NSScreen]) -> NSScreen {
        screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
            ?? NSScreen.main
            ?? screens[0]
    }

    private func centeredCardFrame(on screen: NSScreen) -> NSRect {
        let visible = screen.visibleFrame
        let size = Self.frictionCardSize
        let width = floor(min(size.width, visible.width))
        let height = floor(min(size.height, visible.height))
        return NSRect(
            x: floor(visible.midX - (width / 2)),
            y: floor(visible.midY - (height / 2)),
            width: width,
            height: height
        )
    }

    private func repositionPanels() {
        guard isShowingOverlay, activeOverlayKind != .none else { return }
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }

        let activeScreen = resolveActiveScreen(from: screens)
        switch activeOverlayKind {
        case .none:
            return
        case .friction:
            guard let panel = overlayPanels.first else { return }
            let cardFrame = centeredCardFrame(on: activeScreen)
            panel.setFrame(cardFrame, display: true)
            panel.contentView?.frame = NSRect(origin: .zero, size: cardFrame.size)
        case .breakOverlay:
            guard let primaryPanel = activeBreakPanel else { return }
            primaryPanel.setFrame(activeScreen.frame, display: true)
            primaryPanel.contentView?.frame = NSRect(origin: .zero, size: activeScreen.frame.size)

            for panel in overlayPanels where panel !== primaryPanel {
                panel.contentView = nil
                panel.orderOut(nil)
            }

            let scrimColor = ForestTheme.scrimNSColor(isDusk: breakIsDuskCueActive)
            var updatedPanels: [NSPanel] = [primaryPanel]
            for screen in screens where screen != activeScreen {
                let scrimPanel = createSecondaryScrimPanel(for: screen, scrimColor: scrimColor)
                scrimPanel.orderFrontRegardless()
                updatedPanels.append(scrimPanel)
            }
            overlayPanels = updatedPanels
        }
    }
}

private final class KeyableOverlayPanel: NSPanel {
    var onEscape: (() -> Void)?
    var onPostpone: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        if let onEscape {
            onEscape()
        } else {
            super.cancelOperation(sender)
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53, let onEscape {
            onEscape()
            return
        }
        let disallowedModifiers: NSEvent.ModifierFlags = [.command, .control, .option]
        if event.modifierFlags.intersection(disallowedModifiers).isEmpty,
           event.charactersIgnoringModifiers?.lowercased() == "p",
           let onPostpone {
            onPostpone()
            return
        }
        super.keyDown(with: event)
    }
}
