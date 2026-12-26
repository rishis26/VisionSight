import Foundation
import VisionSightLib
import CoreGraphics
import Vision
import AVFoundation

@main
struct VSCLI {
    static func main() async {
        let args = CommandLine.arguments

        if args.count < 2 {
            printUsage()
            return
        }

        let command = args[1].lowercased()

        switch command {
        case "status":
            printStatus()
        case "list":
            listIdentities()
        case "register":
            if args.count < 3 {
                print("Error: Name required.")
                print("Usage: vs register <name>")
                exit(1)
            }
            await registerFace(name: args[2])
        case "remove", "delete":
            if args.count < 3 {
                print("Error: Name required.")
                print("Usage: vs remove <name>")
                exit(1)
            }
            removeIdentity(name: args[2])
        case "test":
            await testRecognition()
        case "setup":
            setupKeychainPassword()
        case "config":
            handleConfig(Array(args.dropFirst(2)))
        case "logs":
            viewLogs()
        case "gui":
            launchGUI()
        case "install":
            installGlobal()
        case "uninstall":
            uninstallAll()
        case "--version", "-v", "version":
            print("VisionSight Swift Version 6.0")
        case "--help", "-h", "help":
            printUsage()
        default:
            print("Unknown command: \(command)")
            printUsage()
            exit(1)
        }
    }

    static func printUsage() {
        print("""
        VisionSight CLI (Swift Native)
        Usage:
          vs status           Show system lock state & registered identities
          vs list             List all registered identities
          vs register <name>  Register a new face from the webcam
          vs remove <name>    Remove a registered identity
          vs test             Perform a one-time face recognition test
          vs setup            Save your Mac login password to macOS Keychain
          vs config           View or modify settings
          vs logs             View recent audit log entries
          vs gui              Open the VisionSight dashboard GUI
          vs install          Install 'vs' binary to /usr/local/bin
          vs uninstall        Erase all data and uninstall
        """)
    }

    static func printStatus() {
        let monitor = LockMonitor()
        let isLocked = monitor.isScreenLocked()
        let identities = IdentityStore.loadAll()
        let hasPassword = KeychainManager.exists()
        let devices = CameraController.availableDevices()

        let config = Configuration.load()

        print("═══════════════════════════════════════")
        print("  VisionSight System Status (Native)   ")
        print("═══════════════════════════════════════")
        print("Screen Locked:       \(isLocked ? "YES" : "NO")")
        print("Keychain Password:   \(hasPassword ? "Configured" : "Missing (run 'vs setup')")")
        print("Camera Authorized:   \(CameraController.isAuthorized ? "Yes" : "No")")
        print("Require Attention:   \(config.requireAttention ? "Enabled" : "Disabled")")
        print("Anti-Spoofing:       \(config.antiSpoofing ? "Enabled" : "Disabled")")
        print("Cameras Detected:    \(devices.count)")
        for (i, d) in devices.enumerated() {
            print("  [\(i)] \(d.localizedName)")
        }
        print("Identities Enrolled: \(identities.count)")
        for id in identities {
            print("  • \(id.name)")
        }
        print("═══════════════════════════════════════")
    }

    static func listIdentities() {
        let identities = IdentityStore.loadAll()
        if identities.isEmpty {
            print("No registered identities found.")
            return
        }
        print("Registered Identities (\(identities.count)):")
        for id in identities {
            let tier = id.isHighSecurityV2 ? "v2 Geometry Lock" : "v1 Legacy — re-enroll recommended"
            print("  - \(id.name) [\(tier)] (enrolled: \(id.registeredAt.formatted(date: .abbreviated, time: .shortened)))")
        }
    }

    static func registerFace(name: String) async {
        let config = Configuration.load()
        print("Preparing to register face for '\(name)'...")
        print("Position yourself in front of the camera and look directly at the lens.")
        print("Press Enter when ready...")
        _ = readLine()

        print("1/3 Opening camera & warming up sensor (3-frame burst)...")
        let camera = CameraController()
        let buffers = await camera.captureBurstBuffers(
            cameraIndex: config.cameraIndex,
            count: 3,
            warmupFrames: 12,
            timeoutSeconds: 6.0
        )
        guard !buffers.isEmpty else {
            print("Error: Failed to capture camera frame. Ensure camera permission is granted in System Settings.")
            return
        }

        print("2/3 Extracting 16-point craniofacial geometry & roll-aligned template...")
        let engine = FaceEngine()
        let liveness = LivenessDetector()
        do {
            let identity = try engine.enrollIdentity(
                name: name,
                sampleBuffers: buffers,
                liveness: liveness,
                requireAttention: config.requireAttention,
                antiSpoofing: config.antiSpoofing
            )
            print("3/3 Saving high-security v2 biometric profile...")
            try IdentityStore.register(identity)
            print("Success: Identity '\(name)' registered with 16-point Geometry Lock.")
        } catch {
            print("Registration failed: \(error.localizedDescription)")
        }
    }

    static func removeIdentity(name: String) {
        do {
            try IdentityStore.remove(named: name)
            print("Identity '\(name)' removed.")
        } catch {
            print("Failed to remove identity: \(error.localizedDescription)")
        }
    }

    static func testRecognition() async {
        let identities = IdentityStore.loadAll()
        guard !identities.isEmpty else {
            print("No registered identities. Run 'vs register <name>' first.")
            return
        }

        let config = Configuration.load()
        print("Starting dual-factor face recognition test (look at the camera)...")
        print("Capturing frame...")
        let camera = CameraController()
        guard let pixelBuffer = await camera.capturePhotoAsync(
            cameraIndex: config.cameraIndex,
            warmupFrames: 12,
            timeoutSeconds: 6.0
        ) else {
            print("Camera error: Failed to acquire frame.")
            return
        }

        let engine = FaceEngine()
        let liveness = LivenessDetector()
        let tolerance = Float(config.tolerance)
        do {
            let verdict = try engine.verifyFrame(
                pixelBuffer: pixelBuffer,
                liveness: liveness,
                identities: identities,
                tolerance: tolerance,
                requireAttention: config.requireAttention,
                antiSpoofing: config.antiSpoofing,
                allowMultipleFaces: false
            )

            switch verdict {
            case .matched(let match):
                print("Authenticated as: '\(match.name)'")
                print("   Feature Distance: \(String(format: "%.4f", match.distance)) (Threshold: \(String(format: "%.2f", tolerance)))")
                if let geo = match.geometryDistance {
                    print("   Geometry RMS:     \(String(format: "%.4f", geo))")
                }
            case .noFace:
                print("No face found in frame.")
            case .multipleFaces(let count):
                print("Multiple faces detected (\(count)). Frame only one person.")
            case .rejected(let reason):
                print("Attention / Anti-Spoofing Check: \(reason)")
            case .unrecognized(let closest, let dist, let geo):
                print("Face detected but does not match within threshold.")
                if let closest, let dist {
                    let geoText = geo.map { String(format: ", Geometry RMS: %.4f", $0) } ?? ""
                    print("   Closest match: '\(closest)' (Feature: \(String(format: "%.4f", dist))\(geoText), Threshold: \(String(format: "%.2f", tolerance)))")
                }
            }
        } catch {
            print("Recognition error: \(error.localizedDescription)")
        }
    }

    static func setupKeychainPassword() {
        print("═══════════════════════════════════════")
        print("  VisionSight Hardware Keychain Setup")
        print("═══════════════════════════════════════")
        print("Enter your Mac Login Password to enable biometric auto-unlock.")
        print("Stored natively in Apple Keychain (never touches disk/argv):")

        guard let pass = String(validatingUTF8: getpass("Password: ")) else {
            print("Invalid password.")
            return
        }

        guard !pass.isEmpty else {
            print("Password cannot be empty.")
            return
        }

        do {
            try KeychainManager.save(password: pass)
            print("Password saved into macOS Keychain.")
        } catch {
            print("Failed to save password: \(error.localizedDescription)")
        }
    }

    static func handleConfig(_ args: [String]) {
        var config = Configuration.load()

        if args.isEmpty {
            print("Current Configuration:")
            print("  tolerance:           \(config.tolerance)")
            print("  autoUnlock:          \(config.autoUnlock)")
            print("  requireAttention:    \(config.requireAttention)")
            print("  antiSpoofing:        \(config.antiSpoofing)")
            print("  cooldownSeconds:     \(config.cooldownSeconds)")
            print("  scanTimeoutSeconds:  \(config.scanTimeoutSeconds)")
            print("  resolution:          \(config.resolution.rawValue)")
            print("  cameraIndex:         \(config.cameraIndex)")
            return
        }

        guard args.count >= 2 else {
            print("Usage: vs config <key> <value>")
            return
        }

        let key = args[0].lowercased()
        let value = args[1]

        switch key {
        case "tolerance":
            if let val = Double(value) { config.tolerance = val }
        case "autounlock":
            config.autoUnlock = (value.lowercased() == "true" || value == "1")
        case "attention":
            config.requireAttention = (value.lowercased() == "true" || value == "1")
        case "antispoofing":
            config.antiSpoofing = (value.lowercased() == "true" || value == "1")
        case "cooldown":
            if let val = Int(value) { config.cooldownSeconds = val }
        case "timeout":
            if let val = Int(value) { config.scanTimeoutSeconds = val }
        case "camera":
            if let val = Int(value) { config.cameraIndex = val }
        default:
            print("Unknown config key: \(key)")
            return
        }

        do {
            try config.save()
            print("Configuration updated.")
        } catch {
            print("Failed to save configuration: \(error.localizedDescription)")
        }
    }

    static func viewLogs() {
        let logUrl = AppPaths.logFile
        guard FileManager.default.fileExists(atPath: logUrl.path) else {
            print("No log file found at \(logUrl.path)")
            return
        }

        do {
            let content = try String(contentsOf: logUrl, encoding: .utf8)
            let lines = content.components(separatedBy: "\n").filter { !$0.isEmpty }
            let lastLines = lines.suffix(30)
            print("Recent Daemon Logs (\(logUrl.path)):")
            print("──────────────────────────────────────────")
            for line in lastLines {
                print(line)
            }
        } catch {
            print("Error reading logs: \(error.localizedDescription)")
        }
    }

    static func launchGUI() {
        // Send distributed notification to wake running app if active
        DistributedNotificationCenter.default().postNotificationName(
            NSNotification.Name("com.visionsight.show_gui"),
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )

        // Also open app bundle if it exists
        let appBundle = URL(fileURLWithPath: "VisionSight.app")
        if FileManager.default.fileExists(atPath: appBundle.path) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            process.arguments = [appBundle.path]
            try? process.run()
            print("Opened VisionSight.app")
        } else {
            print("VisionSight.app bundle not found in current directory. Run 'make app' first.")
        }
    }

    static func installGlobal() {
        let src = URL(fileURLWithPath: CommandLine.arguments[0])
        let dest = URL(fileURLWithPath: "/usr/local/bin/vs")
        print("Installing \(src.path) -> \(dest.path)...")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        proc.arguments = ["cp", src.path, dest.path]
        try? proc.run()
        proc.waitUntilExit()
        print("Installed globally as 'vs'.")
    }

    static func uninstallAll() {
        print("Warning: This will delete all enrolled biometric identities and VisionSight data.")
        print("Type 'CONFIRM' to proceed:")
        guard let response = readLine(), response == "CONFIRM" else {
            print("Aborted.")
            return
        }

        _ = try? KeychainManager.delete()
        _ = try? FileManager.default.removeItem(at: AppPaths.appDataDir)
        print("All VisionSight data wiped.")
    }
}
