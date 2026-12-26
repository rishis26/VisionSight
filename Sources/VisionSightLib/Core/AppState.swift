// AppState.swift — Central observable state for VisionSight
// Coordinates all subsystems and exposes state to SwiftUI views.

import Foundation
import Combine
import AppKit

/// Scan outcome reported by the DaemonController.
public enum ScanResult: String {
    case success
    case failed
    case rejected
    case aborted
    case timeout
}

/// Overall daemon state displayed on the dashboard.
public enum DaemonState: String {
    case offline = "OFFLINE"
    case idle = "IDLE"
    case scanning = "SCANNING"
    case cooldown = "COOLDOWN"
    case locked = "LOCKED"
}

/// Central application state — observed by all SwiftUI views.
public final class AppState: ObservableObject {

    // MARK: - Published State

    @Published public var isDaemonRunning: Bool = false
    @Published public var daemonState: DaemonState = .offline
    @Published public var lastScanResult: ScanResult?
    @Published public var lastScanTime: Date?
    @Published public var lastAuthName: String?

    @Published public var identities: [Identity] = []
    @Published public var config: Configuration = .load()

    @Published public var cameraAuthorized: Bool = false
    @Published public var accessibilityAuthorized: Bool = false
    @Published public var keychainPasswordExists: Bool = false
    @Published public var keychainAccessible: Bool = false
    @Published public var keychainCheckCompleted: Bool = false
    @Published public var keychainErrorMessage: String?

    @Published public var currentStatusMessage: String = ""

    /// Callback invoked on the main thread shortly after Face ID unlocks the Mac.
    public var onUnlockSucceeded: ((_ userName: String, _ durationSeconds: Double) -> Void)?

    // MARK: - Subsystems

    public let lockMonitor = LockMonitor()
    public let cameraController = CameraController()
    public let faceEngine = FaceEngine()
    public let livenessDetector = LivenessDetector()
    private(set) var daemon: DaemonController?

    // MARK: - Lifecycle

    public init() {
        refreshIdentities()
        refreshPermissions()
    }

    // MARK: - Daemon Control

    /// Start the background daemon that monitors lock/wake events.
    public func startDaemon() {
        guard daemon == nil else { return }
        let d = DaemonController(appState: self)
        self.daemon = d
        d.start()
        isDaemonRunning = true
        daemonState = .idle
        Logger.shared.event("Daemon started")
    }

    /// Stop the background daemon.
    public func stopDaemon() {
        daemon?.stop()
        daemon = nil
        isDaemonRunning = false
        daemonState = .offline
        Logger.shared.event("Daemon stopped")
    }

    /// Toggle daemon on/off.
    public func toggleDaemon() {
        if isDaemonRunning {
            stopDaemon()
        } else {
            startDaemon()
        }
    }

    /// Re-verify and pre-warm the stored Keychain password in the active daemon.
    public func reloadKeychainCredential() {
        if let daemon {
            daemon.prewarmKeychain()
        } else {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let result = KeychainManager.retrieveWithDiagnostics()
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.keychainCheckCompleted = true
                    self.keychainAccessible = (result.password != nil)
                    self.keychainErrorMessage = result.password != nil ? nil : result.message
                }
            }
        }
    }

    /// Update state immediately after saving a new password inside the app.
    public func markKeychainSaved(password: String) {
        keychainPasswordExists = true
        keychainAccessible = true
        keychainCheckCompleted = true
        keychainErrorMessage = nil
        daemon?.updateCachedPassword(password)
    }

    // MARK: - Identity Management

    public func refreshIdentities() {
        identities = IdentityStore.loadAll()
    }

    public func removeIdentity(named name: String) {
        do {
            try IdentityStore.remove(named: name)
            refreshIdentities()
            Logger.shared.info("Removed identity: \(name)")
        } catch {
            Logger.shared.error("Failed to remove identity '\(name)': \(error)")
        }
    }

    // MARK: - Permissions

    public func refreshPermissions() {
        let cam = CameraController.isAuthorized
        let ax = checkAccessibility()
        let kc = KeychainManager.exists()

        if cameraAuthorized != cam { cameraAuthorized = cam }
        if accessibilityAuthorized != ax { accessibilityAuthorized = ax }
        if keychainPasswordExists != kc { keychainPasswordExists = kc }
    }

    /// Check if Accessibility permission is granted (required for CGEvent posting).
    private func checkAccessibility() -> Bool {
        return AXIsProcessTrusted() || CGPreflightPostEventAccess()
    }

    /// Trigger the native macOS Accessibility prompt for the current binary and open System Settings.
    public func requestAccessibilityPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        CGRequestPostEventAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        refreshPermissions()
    }

    /// Whether onboarding is needed (missing permissions, password, or identities).
    public var needsOnboarding: Bool {
        !cameraAuthorized || !accessibilityAuthorized || !keychainPasswordExists || identities.isEmpty
    }

    // MARK: - Configuration

    public func saveConfiguration() {
        do {
            try config.save()
            Logger.shared.info("Configuration saved")
        } catch {
            Logger.shared.error("Failed to save configuration: \(error)")
        }
    }

    // MARK: - Scan Result Handling (called by DaemonController)

    func reportScanResult(_ result: ScanResult, authName: String? = nil) {
        lastScanResult = result
        lastScanTime = Date()
        lastAuthName = authName

        switch result {
        case .success:
            Logger.shared.event("Identity verified: \(authName ?? "unknown")")
        case .failed:
            Logger.shared.warning("Scan failed: no match or camera unavailable")
        case .rejected:
            Logger.shared.info("Scan rejected")
        case .aborted:
            Logger.shared.info("Scan aborted: screen unlocked externally")
        case .timeout:
            Logger.shared.info("Scan timed out")
        }
    }
}

