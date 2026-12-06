// Native macOS Publik sign-in gate window controller, SwiftUI gate view, and WebKit sign-in sheet.

import AppKit
import SwiftUI
import WebKit

/// Tracks whether the user has completed the Publik sign-in gate in the current launch.
@MainActor
final class PublikLaunchState: ObservableObject {
    static let shared = PublikLaunchState()

    @Published var isSignedIn: Bool = false

    private init() {}
}

/// Bridges Publik gate prompts and embedded WebKit sign-in sheets to SwiftUI state.
@MainActor
final class PublikGateModel: ObservableObject, PublikSignInUI {
    @Published var screen: Publik.Screen?
    @Published var signInURL: URL?

    private var pick: CheckedContinuation<String?, Never>?
    private var showToken: UUID?
    private var signInEnd: CheckedContinuation<String, Never>?
    private var signInToken: UUID?

    func show(_ s: Publik.Screen) async -> String? {
        if Task.isCancelled { return nil }
        let token = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                pick?.resume(returning: nil)
                showToken = token
                screen = s
                pick = continuation
            }
        } onCancel: {
            Task { @MainActor in
                guard self.showToken == token else { return }
                self.press(nil)
            }
        }
    }

    func press(_ action: String?) {
        showToken = nil
        pick?.resume(returning: action)
        pick = nil
        if action == nil {
            screen = nil
        }
    }

    func signIn(_ embedURL: URL) async -> String {
        if Task.isCancelled { return "closed" }
        let token = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                signInEnd?.resume(returning: "closed")
                signInToken = token
                signInEnd = continuation
                signInURL = embedURL
            }
        } onCancel: {
            Task { @MainActor in
                guard self.signInToken == token else { return }
                self.endSignIn("closed")
            }
        }
    }

    func endSignIn(_ result: String) {
        signInToken = nil
        signInEnd?.resume(returning: result)
        signInEnd = nil
        signInURL = nil
    }
}

/// Non-persistent WebKit sheet for in-app Publik sign-in without opening external windows or browsers.
struct PublikSignInSheet: NSViewRepresentable {
    let url: URL
    let end: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(end: end)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore.nonPersistent()
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        view.load(URLRequest(url: url))
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let end: (String) -> Void
        private var reachedDone = false

        init(end: @escaping (String) -> Void) {
            self.end = end
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor action: WKNavigationAction
        ) async -> WKNavigationActionPolicy {
            guard let url = action.request.url else {
                return .cancel
            }
            let scheme = url.scheme?.lowercased() ?? ""
            let isMainFrame = action.targetFrame?.isMainFrame ?? true
            if isMainFrame {
                guard scheme == "https" else {
                    return .cancel
                }
                let expectedHost = URL(string: Publik.origin)?.host?.lowercased()
                if let host = url.host?.lowercased(),
                   let expectedHost,
                   host == expectedHost,
                   url.path.hasPrefix("/embed/done") {
                    reachedDone = true
                }
                return .allow
            }
            return scheme == "https" || scheme == "about" ? .allow : .cancel
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if reachedDone {
                end("done")
            }
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for action: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            nil
        }
    }
}

/// SwiftUI content for the Publik sign-in gate window.
struct PublikGateView: View {
    @ObservedObject var model: PublikGateModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let screen = model.screen {
                HStack(spacing: 10) {
                    Image(systemName: "leaf.fill")
                        .font(.title2)
                        .foregroundStyle(ForestTheme.sage)
                        .accessibilityHidden(true)
                    Text(screen.title)
                        .font(.title2.weight(.semibold))
                }

                Text(screen.body)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                if let note = screen.note, !note.isEmpty {
                    Text(note)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                HStack {
                    Spacer()
                    ForEach(Array(screen.buttons.enumerated()), id: \.offset) { index, button in
                        if index == 0 {
                            Button(button.label) {
                                model.press(button.action)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(ForestTheme.lush)
                            .controlSize(.large)
                        } else {
                            Button(button.label) {
                                model.press(button.action)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                        }
                    }
                }
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Checking publik sign-in...")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
        }
        .padding(24)
        .frame(minWidth: 440, maxWidth: 440, minHeight: 220, alignment: .topLeading)
        .sheet(
            isPresented: Binding(
                get: { model.signInURL != nil },
                set: { isPresented in
                    if !isPresented, model.signInURL != nil {
                        model.endSignIn("closed")
                    }
                }
            )
        ) {
            if let url = model.signInURL {
                VStack(spacing: 0) {
                    HStack {
                        Text("Sign in with publik")
                            .font(.headline)
                        Spacer()
                        Button("Cancel") {
                            model.endSignIn("closed")
                        }
                        .keyboardShortcut(.cancelAction)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)

                    Divider()

                    PublikSignInSheet(url: url, end: model.endSignIn)
                }
                .frame(width: 480, height: 720)
            }
        }
    }
}

/// Manages the lazy-created native macOS Publik sign-in gate window.
@MainActor
final class PublikGateWindowController: NSObject, NSWindowDelegate, PublikSignInUI {
    static let shared = PublikGateWindowController()

    private let model = PublikGateModel()
    private var window: NSWindow?
    private var hostingController: NSHostingController<PublikGateView>?
    private var isActivationEntered = false

    private override init() {
        super.init()
    }

    func show(_ screen: Publik.Screen) async -> String? {
        presentWindowIfNeeded()
        return await model.show(screen)
    }

    func signIn(_ embedURL: URL) async -> String {
        presentWindowIfNeeded()
        return await model.signIn(embedURL)
    }

    func dismiss() {
        model.endSignIn("closed")
        model.press(nil)
        if let window {
            window.close()
            self.window = nil
        }
        hostingController = nil
        if isActivationEntered {
            isActivationEntered = false
            AppActivationPolicy.leave()
        }
    }

    func focusIfOpen() {
        guard let window else { return }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if !PublikLaunchState.shared.isSignedIn {
            NSApplication.shared.terminate(nil)
            return false
        }
        return true
    }

    private func presentWindowIfNeeded() {
        if let existing = window {
            enterActivationIfNeeded()
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let controller = NSHostingController(rootView: PublikGateView(model: model))
        hostingController = controller

        let newWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 220),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        newWindow.title = "Sign in with publik"
        newWindow.titleVisibility = .visible
        newWindow.backgroundColor = .windowBackgroundColor
        newWindow.isReleasedWhenClosed = false
        newWindow.delegate = self
        newWindow.contentViewController = controller

        controller.view.layoutSubtreeIfNeeded()
        let fittingSize = controller.view.fittingSize
        if fittingSize.width > 0, fittingSize.height > 0 {
            newWindow.setContentSize(
                NSSize(width: max(440, ceil(fittingSize.width)), height: max(220, ceil(fittingSize.height)))
            )
        }
        newWindow.center()

        window = newWindow
        enterActivationIfNeeded()
        newWindow.makeKeyAndOrderFront(nil)
    }

    private func enterActivationIfNeeded() {
        if !isActivationEntered {
            AppActivationPolicy.enter()
            isActivationEntered = true
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
