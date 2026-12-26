import SwiftUI
import VisionSightLib
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    static var hasCompletedSetupOnDisk: Bool {
        FileManager.default.fileExists(atPath: AppPaths.setupCompletedFile.path)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let shouldShowOnboarding = !Self.hasCompletedSetupOnDisk
            || !CameraController.isAuthorized
            || !(AXIsProcessTrusted() || CGPreflightPostEventAccess())
            || !KeychainManager.exists()
            || IdentityStore.loadAll().isEmpty

        NSApp.setActivationPolicy(shouldShowOnboarding ? .regular : .accessory)
        NSApp.appearance = NSAppearance(named: .aqua)

        if shouldShowOnboarding {
            NSApp.activate(ignoringOtherApps: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                for window in NSApp.windows where window.canBecomeMain {
                    window.makeKeyAndOrderFront(nil)
                }
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NSApp.setActivationPolicy(.regular)
        if !flag {
            for window in sender.windows where window.canBecomeMain {
                window.makeKeyAndOrderFront(nil)
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        return true
    }
}

@main
struct VisionSightApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()
    @Environment(\.openWindow) private var openWindow
    @State private var didHandleInitialLaunch: Bool = false

    init() {
        AppPaths.ensureDirectoriesExist()
    }

    var body: some Scene {
        // ── 1. Main Native Mac Window (Scene #1 so first launch opens automatically) ──
        Window("VisionSight", id: "dashboard") {
            ZStack {
                TransparentWindowConfigurator()
                LiquidGlassCanvas()

                Group {
                    if appState.needsOnboarding {
                        OnboardingView(appState: appState)
                    } else {
                        DashboardView(appState: appState)
                    }
                }
            }
            .frame(minWidth: 860, minHeight: 580)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .preferredColorScheme(.light)
            .onAppear {
                NSApp.appearance = NSAppearance(named: .aqua)
                appState.onUnlockSucceeded = { userName, duration in
                    UnlockOverlayController.shared.show(
                        userName: userName,
                        durationSeconds: duration
                    )
                }
                appState.refreshPermissions()
                appState.refreshIdentities()

                if !didHandleInitialLaunch {
                    didHandleInitialLaunch = true

                    // Listen for distributed notification from CLI `vs gui`
                    DistributedNotificationCenter.default().addObserver(
                        forName: NSNotification.Name("com.visionsight.show_gui"),
                        object: nil,
                        queue: .main
                    ) { _ in
                        NSApp.setActivationPolicy(.regular)
                        openWindow(id: "dashboard")
                        for window in NSApp.windows where window.canBecomeMain {
                            window.makeKeyAndOrderFront(nil)
                        }
                        NSApp.activate(ignoringOtherApps: true)
                    }

                    if appState.needsOnboarding || !AppDelegate.hasCompletedSetupOnDisk {
                        // First launch or missing permissions: ensure setup window is visible & frontmost.
                        NSApp.setActivationPolicy(.regular)
                        for window in NSApp.windows where window.canBecomeMain {
                            window.makeKeyAndOrderFront(nil)
                        }
                        NSApp.activate(ignoringOtherApps: true)
                        if !appState.needsOnboarding && !appState.isDaemonRunning {
                            appState.startDaemon()
                        }
                    } else {
                        if !appState.isDaemonRunning {
                            appState.startDaemon()
                        }
                        // Second launch onward: stay quietly in Menu Bar without opening setup/dashboard.
                        DispatchQueue.main.async {
                            for window in NSApp.windows where window.canBecomeMain {
                                window.orderOut(nil)
                            }
                            NSApp.setActivationPolicy(.accessory)
                        }
                    }
                } else {
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                    if !appState.needsOnboarding && !appState.isDaemonRunning {
                        appState.startDaemon()
                    }
                }
            }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1080, height: 700)
        .windowResizability(.automatic)
        .commands {
            CommandGroup(replacing: .newItem) {}

            CommandGroup(replacing: .appTermination) {
                Button("Hide to Menu Bar") {
                    for window in NSApp.windows where window.canBecomeMain {
                        if window.styleMask.contains(.fullScreen) {
                            window.toggleFullScreen(nil)
                        }
                        window.orderOut(nil)
                    }
                    NSApp.setActivationPolicy(.accessory)
                }
                .keyboardShortcut("q", modifiers: .command)

                Divider()

                Button("Quit VisionSight Completely") {
                    appState.stopDaemon()
                    NSApp.terminate(nil)
                }
                .keyboardShortcut("q", modifiers: [.command, .option])
            }
        }

        // ── 2. Native macOS Menu Bar Extra (Tray Item) ──────────────────────
        MenuBarExtra {
            MenuBarView(appState: appState)
                .preferredColorScheme(.light)
        } label: {
            if let menuIcon = VisionSightLogo.menuBarIcon(active: appState.isDaemonRunning) {
                Image(nsImage: menuIcon)
            } else {
                Image(systemName: appState.isDaemonRunning ? "faceid" : "person.crop.circle.badge.xmark")
            }
        }
        .menuBarExtraStyle(.window)

        // ── 3. Native Settings Scene (Cmd+,) ─────────────────────────────────
        Settings {
            ZStack {
                TransparentWindowConfigurator()
                LiquidGlassCanvas()
                SettingsView(appState: appState)
            }
            .frame(minWidth: 680, minHeight: 560)
            .preferredColorScheme(.light)
        }
    }
}
