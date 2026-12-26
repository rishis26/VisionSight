// DaemonController.swift — Orchestrates the face-scan cycle on lock/wake events.
//
// Flow:
//   Screen Locked → pre-warm (no camera)
//   Display Wake + Locked → open camera → detect face → liveness → match → unlock
//   Screen Unlocked → abort scan

import Foundation
import CoreGraphics

/// Orchestrates the biometric scan cycle in response to macOS lock/wake events.
final class DaemonController {

    private weak var appState: AppState?
    private var isScanning: Bool = false
    private var scanTask: Task<Void, Never>?
    private var lastScanEnd: Date = .distantPast
    private var abortFlag: Bool = false
    private let credentialLock = NSLock()
    private var cachedSessionPassword: String?
    private var pendingUnlockNotification: (name: String, duration: Double, timestamp: Date)?

    init(appState: AppState) {
        self.appState = appState
    }

    // MARK: - Lifecycle

    func start() {
        guard let appState else { return }

        appState.lockMonitor.onScreenLocked = { [weak self] in
            Logger.shared.event("Screen locked")
            self?.appState?.daemonState = .locked
        }

        appState.lockMonitor.onScreenWoke = { [weak self] in
            Logger.shared.event("Display wake detected")
            guard let self, let state = self.appState else { return }
            if state.lockMonitor.isScreenLocked() {
                Logger.shared.info("System is locked on wake; starting face scan")
                self.triggerScan()
            } else {
                Logger.shared.info("Display awake and already unlocked")
                state.daemonState = .idle
            }
        }

        appState.lockMonitor.onScreenUnlocked = { [weak self] in
            Logger.shared.event("Screen unlocked")
            self?.abortScan()
            self?.appState?.daemonState = .idle
            self?.deliverPendingUnlockNotificationIfNeeded()
        }

        appState.lockMonitor.start()
        Logger.shared.info("DaemonController started; monitoring lock/wake events")

        // Pre-authorize Keychain access while the Mac is unlocked so any
        // macOS "Always Allow" prompt appears on the desktop instead of
        // blocking silently behind the lock screen on first wake.
        prewarmKeychain()
    }

    func stop() {
        abortScan()
        appState?.lockMonitor.stop()
        credentialLock.lock()
        cachedSessionPassword = nil
        credentialLock.unlock()
        Logger.shared.info("DaemonController stopped")
    }

    func updateCachedPassword(_ password: String) {
        credentialLock.lock()
        cachedSessionPassword = password
        credentialLock.unlock()
    }

    func prewarmKeychain() {
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            let result = KeychainManager.retrieveWithDiagnostics()
            if let password = result.password {
                self.credentialLock.lock()
                self.cachedSessionPassword = password
                self.credentialLock.unlock()
                DispatchQueue.main.async {
                    self.appState?.keychainCheckCompleted = true
                    self.appState?.keychainAccessible = true
                    self.appState?.keychainErrorMessage = nil
                }
                Logger.shared.info("Keychain credential verified and ready for lock-screen unlock")
            } else {
                let errDetail = result.message ?? "OSStatus \(result.status)"
                DispatchQueue.main.async {
                    self.appState?.keychainCheckCompleted = true
                    self.appState?.keychainAccessible = false
                    self.appState?.keychainErrorMessage = errDetail
                }
                Logger.shared.warning("Keychain read failed (\(errDetail)) — re-save password in Security tab")
            }
        }
    }

    // MARK: - Scan Orchestration

    private func triggerScan() {
        guard let appState else { return }

        // Cooldown check
        let elapsed = Date().timeIntervalSince(lastScanEnd)
        let cooldown = Double(appState.config.cooldownSeconds)
        if elapsed < cooldown {
            Logger.shared.info("Scan cooldown active (\(String(format: "%.1f", elapsed))s / \(Int(cooldown))s) — skipping")
            appState.daemonState = .cooldown
            return
        }

        // Prevent overlapping scans
        guard !isScanning else {
            Logger.shared.info("Already scanning — ignoring duplicate trigger")
            return
        }

        appState.daemonState = .scanning
        isScanning = true
        abortFlag = false

        scanTask = Task { [weak self] in
            guard let self else { return }
            let result = await self.performScan()
            await MainActor.run {
                self.handleScanResult(result)
            }
        }
    }

    private func abortScan() {
        abortFlag = true
        scanTask?.cancel()
        scanTask = nil

        if isScanning {
            isScanning = false
            appState?.cameraController.stop()
            Logger.shared.info("Scan aborted")
        }
    }

    // MARK: - Core Scan Pipeline

    private func performScan() async -> (ScanResult, String?) {
        guard let appState else { return (.failed, nil) }

        let config = appState.config
        let camera = appState.cameraController
        let faceEngine = appState.faceEngine
        let livenessDetector = appState.livenessDetector
        let identities = appState.identities

        guard !identities.isEmpty else {
            Logger.shared.warning("No registered identities — cannot scan")
            return (.failed, nil)
        }

        // Start headless camera (skip UI CGImage/preview Vision overhead)
        camera.start(
            cameraIndex: config.cameraIndex,
            width: config.resolution == .hd ? 1280 : 640,
            height: config.resolution == .hd ? 720 : 480,
            enablePreview: false
        )

        // Wait briefly for camera sensor warmup and auto-exposure lock
        let warmupStart = Date()
        while !camera.isSessionReady && Date().timeIntervalSince(warmupStart) < 2.0 {
            try? await Task.sleep(nanoseconds: 15_000_000) // 15ms
        }

        let timeout = config.scanTimeoutSeconds
        let startTime = Date()
        livenessDetector.resetHistory()

        let requiredConsecutiveMatches = 2
        var consecutiveName: String?
        var consecutiveCount = 0
        var lastMismatchLogTime = Date.distantPast
        var lastProcessedFrame = -1

        Logger.shared.info("Scanning for authorized face (2-frame dual-factor consensus)")

        while !abortFlag && !Task.isCancelled {
            // Timeout check
            if Date().timeIntervalSince(startTime) > Double(timeout) {
                camera.stop()
                return (.timeout, nil)
            }

            // Check if screen was unlocked externally
            if !appState.lockMonitor.isScreenLocked() {
                camera.stop()
                return (.aborted, nil)
            }

            // Wait for a fresh frame so we never re-analyze the same buffer twice
            guard let frame = camera.captureNewBuffer(after: lastProcessedFrame) else {
                try? await Task.sleep(nanoseconds: 10_000_000)
                continue
            }
            lastProcessedFrame = frame.frameIndex
            let pixelBuffer = frame.buffer

            do {
                let verdict = try faceEngine.verifyFrame(
                    pixelBuffer: pixelBuffer,
                    liveness: livenessDetector,
                    identities: identities,
                    tolerance: Float(config.tolerance),
                    requireAttention: config.requireAttention,
                    antiSpoofing: config.antiSpoofing,
                    allowMultipleFaces: true
                )

                switch verdict {
                case .matched(let match):
                    if consecutiveName == match.name {
                        consecutiveCount += 1
                    } else {
                        consecutiveName = match.name
                        consecutiveCount = 1
                    }

                    if consecutiveCount >= requiredConsecutiveMatches {
                        let geoLog = match.geometryDistance.map { String(format: ", geo: %.3f", $0) } ?? ""
                        Logger.shared.event("Identity verified (\(consecutiveCount)/\(requiredConsecutiveMatches)): \(match.name) (dist: \(String(format: "%.3f", match.distance))\(geoLog))")

                        // Release camera before unlock (turn off LED first)
                        camera.stop()

                        if config.autoUnlock {
                            let elapsed = Date().timeIntervalSince(startTime)
                            performUnlock(userName: match.name, scanDuration: elapsed)
                        } else {
                            Logger.shared.info("Access granted to \(match.name); auto-unlock is disabled")
                        }

                        return (.success, match.name)
                    }

                case .rejected(let reason):
                    consecutiveName = nil
                    consecutiveCount = 0
                    Logger.shared.warning("Biometric check rejected: \(reason)")

                case .unrecognized(let closest, let dist, let geo):
                    consecutiveName = nil
                    consecutiveCount = 0
                    if Date().timeIntervalSince(lastMismatchLogTime) >= 1.0 {
                        lastMismatchLogTime = Date()
                        if let closest, let dist {
                            let geoLog = geo.map { String(format: ", geoRMS: %.3f", $0) } ?? ""
                            Logger.shared.info("No match yet (closest: \(closest), feat: \(String(format: "%.3f", dist))\(geoLog), limit: \(String(format: "%.2f", config.tolerance)))")
                        }
                    }

                case .noFace, .multipleFaces(_):
                    consecutiveName = nil
                    consecutiveCount = 0
                }
            } catch {
                Logger.shared.error("Biometric verification error: \(error)")
            }
        }

        camera.stop()
        return (abortFlag ? .aborted : .failed, nil)
    }

    // MARK: - Unlock

    private func performUnlock(userName: String, scanDuration: Double) {
        Logger.shared.info("Access Granted to \(userName). Waking Mac...")

        // Keep display awake
        UnlockInjector.keepDisplayAwake(seconds: 5)

        // Retrieve password from session-verified cache first (avoids hidden Keychain
        // modal behind the lock screen), falling back to live Keychain lookup.
        credentialLock.lock()
        let cached = cachedSessionPassword
        credentialLock.unlock()

        let resolvedPassword: String
        if let cached {
            resolvedPassword = cached
        } else {
            let result = KeychainManager.retrieveWithDiagnostics()
            if let fetched = result.password {
                resolvedPassword = fetched
            } else {
                Logger.shared.error("Keychain unlock read failed (\(result.message ?? "OSStatus \(result.status)")) — re-save password in Security tab")
                return
            }
        }

        // Queue unlock notification before posting HID keystrokes so `onScreenUnlocked`
        // reliably picks it up right as the desktop appears.
        credentialLock.lock()
        pendingUnlockNotification = (name: userName, duration: scanDuration, timestamp: Date())
        credentialLock.unlock()

        // Inject keystrokes
        UnlockInjector.injectPassword(resolvedPassword)
        Logger.shared.event("Unlock sequence dispatched for \(userName)")

        // Play unlock sound
        playUnlockSound()
    }

    private func deliverPendingUnlockNotificationIfNeeded() {
        guard let appState, appState.config.unlockNotifications else { return }

        credentialLock.lock()
        let pending = pendingUnlockNotification
        pendingUnlockNotification = nil
        credentialLock.unlock()

        guard let pending, Date().timeIntervalSince(pending.timestamp) < 12.0 else {
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak appState] in
            appState?.onUnlockSucceeded?(pending.name, pending.duration)
        }
    }

    private func playUnlockSound() {
        DispatchQueue.global(qos: .utility).async {
            let sounds = [
                "/System/Library/Sounds/Glass.aiff",
                "/System/Library/Sounds/Ping.aiff",
                "/System/Library/Sounds/Tink.aiff",
            ]
            guard let soundPath = sounds.first(where: { FileManager.default.fileExists(atPath: $0) }) else {
                return
            }
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
            task.arguments = [soundPath]
            try? task.run()
            task.waitUntilExit()
        }
    }

    // MARK: - Result Handling

    private func handleScanResult(_ result: (ScanResult, String?)) {
        isScanning = false
        lastScanEnd = Date()

        let (scanResult, authName) = result
        appState?.reportScanResult(scanResult, authName: authName)

        if scanResult != .aborted {
            appState?.daemonState = .cooldown

            // Return to idle after cooldown
            let cooldown = appState?.config.cooldownSeconds ?? 10
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(cooldown)) { [weak self] in
                if self?.appState?.daemonState == .cooldown {
                    self?.appState?.daemonState = .idle
                }
            }
        } else {
            appState?.daemonState = .idle
        }
    }
}

// MARK: - VNFaceObservation import
import Vision

