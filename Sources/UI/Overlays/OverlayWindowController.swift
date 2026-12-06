// Multi-display full-screen overlay window controller for breaks and friction.

import AppKit
import SwiftUI

/// Identifies the currently presented full-screen overlay category.
public enum ActiveOverlayKind: Equatable, Sendable {
    case none
    case breakOverlay
    case friction
}

/// Manages full-screen overlay panels across all connected displays.
@MainActor
public final class OverlayWindowController: ObservableObject {
    private var overlayPanels: [NSPanel] = []
    private var currentRootView: AnyView?
    private nonisolated(unsafe) var screenParametersObserver: (any NSObjectProtocol)?

    /// Indicates whether an overlay is currently displayed on at least one screen.
    public private(set) var isShowingOverlay: Bool = false

    /// Indicates which overlay category is currently displayed.
    public private(set) var activeOverlayKind: ActiveOverlayKind = .none

    /// Exposed internally so tests can invoke the wrapped break-glass callback directly.
    internal private(set) var activeBreakGlassHandler: ((String) -> Bool)?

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

    /// Shows a break overlay on all connected screens.
    public func presentBreakOverlay(
        scheduler: BreakScheduler,
        type: BreakType,
        duration: TimeInterval,
        strictMode: Bool = false,
        isDuskCueActive: Bool = false,
        onSkip: @escaping () -> Void,
        onPostpone: @escaping () -> Void
    ) {
        let view = BreakOverlayView(
            scheduler: scheduler,
            type: type,
            duration: duration,
            strictMode: strictMode,
            isDuskCueActive: isDuskCueActive,
            onSkip: { [weak self] in
                self?.dismissBreakOverlay()
                onSkip()
            },
            onPostpone: { [weak self] in
                self?.dismissBreakOverlay()
                onPostpone()
            }
        )

        _ = displayViewOnAllScreens(rootView: AnyView(view), kind: .breakOverlay)
    }

    /// Shows a breathing delay overlay on all connected screens unless suppressed by a break overlay or empty displays.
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

        let wrappedBreakGlass: ((String) -> Bool)? = onBreakGlass.map { handler in
            { [weak self] note in
                let consumed = handler(note)
                if consumed {
                    self?.dismissOverlays()
                }
                return consumed
            }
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
            onCloseApp: { [weak self] in
                self?.dismissOverlays()
                onCloseApp()
            }
        )

        let presented = displayViewOnAllScreens(rootView: AnyView(view), kind: .friction)
        if presented {
            activeBreakGlassHandler = wrappedBreakGlass
        }
        return presented
    }

    /// Dismisses overlays only when a break overlay is currently active.
    public func dismissBreakOverlay() {
        guard activeOverlayKind == .breakOverlay else { return }
        dismissOverlays()
    }

    /// Dismisses all active overlay panels.
    public func dismissOverlays() {
        for panel in overlayPanels {
            panel.orderOut(nil)
        }
        overlayPanels.removeAll()
        currentRootView = nil
        activeBreakGlassHandler = nil
        isShowingOverlay = false
        activeOverlayKind = .none
    }

    // MARK: - Private Panel Creation

    @discardableResult
    private func displayViewOnAllScreens(rootView: AnyView, kind: ActiveOverlayKind) -> Bool {
        dismissOverlays()
        let screens = NSScreen.screens
        guard !screens.isEmpty else {
            return false
        }

        let activeScreen = screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
            ?? NSScreen.main
            ?? screens.first

        currentRootView = rootView
        var keyPanel: NSPanel?
        for screen in screens {
            let panel = createOverlayPanel(for: screen, rootView: rootView)
            if screen == activeScreen {
                keyPanel = panel
            } else {
                panel.orderFrontRegardless()
            }
            overlayPanels.append(panel)
        }
        keyPanel?.makeKeyAndOrderFront(nil)
        isShowingOverlay = true
        activeOverlayKind = kind
        return true
    }

    func createOverlayPanel(for screen: NSScreen, rootView: AnyView) -> NSPanel {
        let panel = KeyableOverlayPanel(
            contentRect: NSRect(origin: .zero, size: screen.frame.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false,
            screen: screen
        )

        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let hostingView = NSHostingView(rootView: rootView)
        // Use local zero-origin bounds so secondary display coordinates do not shift content off-screen.
        hostingView.frame = NSRect(origin: .zero, size: screen.frame.size)
        hostingView.autoresizingMask = [.width, .height]
        panel.contentView = hostingView

        return panel
    }

    private func repositionPanels() {
        guard isShowingOverlay, activeOverlayKind != .none, let rootView = currentRootView else { return }
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }

        if overlayPanels.count == screens.count {
            for (panel, screen) in zip(overlayPanels, screens) {
                panel.setFrame(screen.frame, display: true)
                panel.contentView?.frame = NSRect(origin: .zero, size: screen.frame.size)
            }
            return
        }

        let preservedKind = activeOverlayKind
        let preservedBreakGlassHandler = activeBreakGlassHandler
        if displayViewOnAllScreens(rootView: rootView, kind: preservedKind) {
            activeBreakGlassHandler = preservedBreakGlassHandler
        }
    }
}

private final class KeyableOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
