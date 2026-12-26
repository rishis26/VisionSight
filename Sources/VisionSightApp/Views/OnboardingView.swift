import SwiftUI
import Combine
import VisionSightLib

struct OnboardingView: View {
    @ObservedObject var appState: AppState
    @State private var step: Int = 0

    @StateObject private var camera = CameraController()
    @State private var passwordInput: String = ""
    @State private var identityName: String = ""
    @State private var isEnrolling: Bool = false
    @State private var enrollError: String?

    private let permissionTimer = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 12)

            // Header
            VStack(spacing: 10) {
                VisionSightLogoView(size: 62)

                Text("Welcome to VisionSight")
                    .font(.system(size: 26, weight: .bold))

                Text("Fast, secure biometric auto-unlock built for Apple Silicon.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            // Step Indicator
            LiquidGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    stepIndicator(stepNum: 1, title: "Permissions", isCurrent: step == 0, isDone: step > 0)
                    stepDivider(filled: step > 0)
                    stepIndicator(stepNum: 2, title: "Password", isCurrent: step == 1, isDone: step > 1)
                    stepDivider(filled: step > 1)
                    stepIndicator(stepNum: 3, title: "Face Scan", isCurrent: step == 2, isDone: step > 2)
                }
            }

            // Step Content
            ZStack {
                switch step {
                case 0:
                    permissionsStep
                        .transition(.asymmetric(
                            insertion: .move(edge: .trailing).combined(with: .opacity),
                            removal: .move(edge: .leading).combined(with: .opacity)
                        ))
                case 1:
                    passwordStep
                        .transition(.asymmetric(
                            insertion: .move(edge: .trailing).combined(with: .opacity),
                            removal: .move(edge: .leading).combined(with: .opacity)
                        ))
                default:
                    faceStep
                        .transition(.asymmetric(
                            insertion: .move(edge: .trailing).combined(with: .opacity),
                            removal: .move(edge: .leading).combined(with: .opacity)
                        ))
                }
            }
            .animation(.spring(response: 0.36, dampingFraction: 0.86), value: step)
            .frame(maxWidth: 560)
            .liquidGlassCard(cornerRadius: 22, padding: 24)

            Spacer(minLength: 20)
        }
        .padding(36)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            appState.refreshPermissions()
            if appState.cameraAuthorized && appState.accessibilityAuthorized {
                if !appState.keychainPasswordExists {
                    step = 1
                } else {
                    step = 2
                    camera.start(cameraIndex: appState.config.cameraIndex)
                }
            }
        }
        .onChange(of: step) { _, newStep in
            if newStep == 2 {
                camera.start(cameraIndex: appState.config.cameraIndex)
            } else {
                camera.stop()
            }
        }
        .onDisappear {
            camera.stop()
        }
        .onReceive(permissionTimer) { _ in
            if step == 0 {
                appState.refreshPermissions()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            appState.refreshPermissions()
        }
    }

    @ViewBuilder
    private func stepIndicator(stepNum: Int, title: String, isCurrent: Bool, isDone: Bool) -> some View {
        HStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(isDone ? Color.green : (isCurrent ? Color.accentColor : Color.secondary.opacity(0.2)))
                    .frame(width: 20, height: 20)

                if isDone {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                } else {
                    Text("\(stepNum)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(isCurrent ? .white : .secondary)
                }
            }
            Text(title)
                .font(.system(size: 12, weight: isCurrent ? .bold : .medium))
                .foregroundStyle(isCurrent ? .primary : .secondary)
        }
    }

    @ViewBuilder
    private func stepDivider(filled: Bool) -> some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.secondary.opacity(0.2))
                .frame(width: 28, height: 2)
            Capsule()
                .fill(Color.green)
                .frame(width: filled ? 28 : 0, height: 2)
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: filled)
        }
    }

    // MARK: - Step 0: Permissions

    private var permissionsStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("1. Required Permissions")
                .font(.headline)

            Text("VisionSight operates completely offline on your Mac. It requires Camera permission to verify your face and Accessibility permission to submit simulated keystrokes to the login window.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if Bundle.main.bundlePath.hasPrefix("/Volumes/") {
                InlineFeedbackBanner(
                    message: "Drag VisionSight into Applications and open it from there before setup so macOS keeps your permissions.",
                    style: .warning
                )
            }

            Divider()

            HStack {
                Label("Camera Access", systemImage: "camera")
                Spacer()
                if appState.cameraAuthorized {
                    Text("Granted").foregroundStyle(.green).font(.caption.bold())
                } else {
                    Button("Grant Access") {
                        Task {
                            _ = await CameraController.requestPermission()
                            appState.refreshPermissions()
                        }
                    }
                    .liquidGlassButton(prominent: true, tint: .blue)
                    .controlSize(.small)
                }
            }

            HStack {
                Label("Accessibility Tap", systemImage: "hand.tap")
                Spacer()
                if appState.accessibilityAuthorized {
                    Text("Granted").foregroundStyle(.green).font(.caption.bold())
                } else {
                    HStack(spacing: 8) {
                        Button("Refresh") {
                            appState.refreshPermissions()
                        }
                        .liquidGlassButton()
                        .controlSize(.small)

                        Button("Open Settings") {
                            appState.requestAccessibilityPermission()
                        }
                        .liquidGlassButton(prominent: true, tint: .blue)
                        .controlSize(.small)
                    }
                }
            }

            if !appState.accessibilityAuthorized {
                Text("If VisionSight is already enabled from an earlier build, remove it (−) in Accessibility settings and re-enable it so macOS trusts this build.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            Button("Continue") {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                    step = 1
                }
            }
            .liquidGlassButton(prominent: true, tint: .blue)
            .disabled(!appState.cameraAuthorized || !appState.accessibilityAuthorized)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    // MARK: - Step 1: Password

    private var passwordStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("2. Secure Keychain Password")
                .font(.headline)

            Text("Enter your Mac account login password. It will be stored exclusively in your local encrypted macOS Keychain.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            SecureField("Mac Login Password...", text: $passwordInput)
                .liquidGlassField()

            if let err = enrollError {
                Text(err).font(.caption).foregroundStyle(.red)
            }

            Divider()

            Button("Save & Continue") {
                do {
                    try KeychainManager.save(password: passwordInput)
                    appState.markKeychainSaved(password: passwordInput)
                    appState.refreshPermissions()
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                        step = 2
                    }
                } catch {
                    enrollError = "Failed to save password: \(error.localizedDescription)"
                }
            }
            .liquidGlassButton(prominent: true, tint: .blue)
            .disabled(passwordInput.isEmpty)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    // MARK: - Step 2: Face

    private var faceStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("3. Register Your Face")
                .font(.headline)

            Text("Position yourself in front of the camera, enter your name, and click Capture.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            CameraPreviewView(camera: camera)
                .frame(height: 200)

            TextField("Your Name (e.g. Rishi)", text: $identityName)
                .liquidGlassField()

            if let err = enrollError {
                Text(err).font(.caption).foregroundStyle(.red)
            }

            Divider()

            Button {
                captureAndFinish()
            } label: {
                if isEnrolling {
                    ProgressView().controlSize(.small)
                } else {
                    Text("Capture & Finish Setup")
                }
            }
            .liquidGlassButton(prominent: true, tint: .blue)
            .disabled(identityName.trimmingCharacters(in: .whitespaces).isEmpty || isEnrolling)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func captureAndFinish() {
        let name = identityName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }

        isEnrolling = true
        enrollError = nil

        Task {
            let buffers = await camera.captureBurstBuffers(
                cameraIndex: appState.config.cameraIndex,
                count: 3,
                warmupFrames: 5,
                timeoutSeconds: 3.0
            )

            guard !buffers.isEmpty else {
                await MainActor.run {
                    enrollError = "Could not capture camera frame."
                    isEnrolling = false
                }
                return
            }

            let engine = appState.faceEngine
            let liveness = appState.livenessDetector
            do {
                let id = try engine.enrollIdentity(
                    name: name,
                    sampleBuffers: buffers,
                    liveness: liveness,
                    requireAttention: appState.config.requireAttention,
                    antiSpoofing: appState.config.antiSpoofing
                )
                try IdentityStore.register(id)

                camera.stop()

                await MainActor.run {
                    AppPaths.ensureDirectoriesExist()
                    FileManager.default.createFile(atPath: AppPaths.setupCompletedFile.path, contents: nil)
                    appState.refreshIdentities()
                    appState.refreshPermissions()
                    if !appState.needsOnboarding {
                        appState.startDaemon()
                    }
                }
            } catch {
                await MainActor.run {
                    enrollError = error.localizedDescription
                    isEnrolling = false
                }
            }
        }
    }
}
