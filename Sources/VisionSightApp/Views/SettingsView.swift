import SwiftUI
import VisionSightLib
import AVFoundation

struct SettingsView: View {
    @ObservedObject var appState: AppState
    @State private var availableDevices: [AVCaptureDevice] = []
    @State private var showSavedAlert: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // ── Page Header ───────────────────────────────────────────────
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Settings")
                            .font(.system(size: 26, weight: .bold))
                        Text("Configure attention rules, matching strictness, and camera hardware.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if showSavedAlert {
                        Label("Saved", systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                            .transition(.opacity)
                    }
                }

                // ── 1. Security ───────────────────────────────────────────────
                VStack(alignment: .leading, spacing: 14) {
                    Text("Security")
                        .font(.system(size: 14, weight: .semibold))

                    CleanToggleRow(
                        title: "Require Attention",
                        subtitle: "Require open eyes looking directly at the camera before unlocking.",
                        isOn: $appState.config.requireAttention
                    )

                    Divider()

                    CleanToggleRow(
                        title: "Anti-Spoofing Protection",
                        subtitle: "Reject photos and screens using live facial motion dynamics.",
                        isOn: $appState.config.antiSpoofing
                    )

                    Divider()

                    CleanToggleRow(
                        title: "Automatic Password Injection",
                        subtitle: "Type your Mac password automatically when verified.",
                        isOn: $appState.config.autoUnlock
                    )

                    Divider()

                    HStack(spacing: 12) {
                        CleanToggleRow(
                            title: "Post-Unlock Overlay",
                            subtitle: "Show a floating confirmation capsule after unlock.",
                            isOn: $appState.config.unlockNotifications
                        )

                        Button("Preview") {
                            let name = appState.identities.first?.name ?? NSUserName()
                            UnlockOverlayController.shared.show(userName: name)
                        }
                        .liquidGlassButton()
                        .controlSize(.small)
                    }
                }
                .liquidGlassCard()

                // ── 2. Recognition Strictness ─────────────────────────────────
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Recognition Strictness")
                            .font(.system(size: 14, weight: .semibold))

                        Spacer()

                        Text("\(String(format: "%.2f", appState.config.tolerance)) · \(strictnessLabel)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }

                    // Visual security spectrum bar
                    GeometryReader { geo in
                        let progress = max(0, min(1, (appState.config.tolerance - 0.34) / 0.30))
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            Color.green.opacity(0.28),
                                            Color.blue.opacity(0.26),
                                            Color.orange.opacity(0.28)
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(height: 6)

                            Circle()
                                .fill(Color.white)
                                .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: 2))
                                .frame(width: 12, height: 12)
                                .offset(x: max(0, min(geo.size.width - 12, progress * (geo.size.width - 12))))
                        }
                    }
                    .frame(height: 12)

                    HStack(spacing: 12) {
                        Text("Strict")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)

                        Slider(
                            value: $appState.config.tolerance,
                            in: 0.34...0.64,
                            step: 0.02
                        )
                        .tint(.accentColor)
                        .onChange(of: appState.config.tolerance) { _, _ in
                            saveChanges()
                        }

                        Text("Relaxed")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }

                    Text("Recommended: 0.46 – 0.54. Lower values strictly reject similar-looking faces.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .liquidGlassCard()

                // ── 3. Timing & Camera Hardware ───────────────────────────────
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Timing")
                            .font(.system(size: 14, weight: .semibold))

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Scan Timeout")
                                    .font(.system(size: 13.5, weight: .medium))
                                Text("Max capture duration")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(appState.config.scanTimeoutSeconds)s")
                                .font(.subheadline.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.secondary)
                            Stepper("", value: $appState.config.scanTimeoutSeconds, in: 2...15)
                                .labelsHidden()
                        }

                        Divider()

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Cooldown Delay")
                                    .font(.system(size: 13.5, weight: .medium))
                                Text("Pause after unlock")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(appState.config.cooldownSeconds)s")
                                .font(.subheadline.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.secondary)
                            Stepper("", value: $appState.config.cooldownSeconds, in: 3...30)
                                .labelsHidden()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .liquidGlassCard()

                    VStack(alignment: .leading, spacing: 14) {
                        Text("Camera")
                            .font(.system(size: 14, weight: .semibold))

                        HStack {
                            Text("Active Camera")
                                .font(.system(size: 13.5, weight: .medium))
                            Spacer()
                            if !availableDevices.isEmpty {
                                Picker("", selection: $appState.config.cameraIndex) {
                                    ForEach(0..<availableDevices.count, id: \.self) { idx in
                                        Text(availableDevices[idx].localizedName).tag(idx)
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: 190)
                            } else {
                                Stepper("Index: \(appState.config.cameraIndex)", value: $appState.config.cameraIndex, in: 0...4)
                            }
                        }

                        Divider()

                        HStack {
                            Text("Resolution")
                                .font(.system(size: 13.5, weight: .medium))
                            Spacer()
                            Picker("", selection: $appState.config.resolution) {
                                ForEach(Configuration.Resolution.allCases, id: \.self) { res in
                                    Text(res.rawValue).tag(res)
                                }
                            }
                            .labelsHidden()
                            .frame(maxWidth: 150)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .liquidGlassCard()
                }

                Spacer(minLength: 10)
            }
            .frame(maxWidth: 900, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            availableDevices = CameraController.availableDevices()
        }
        .onChange(of: appState.config.requireAttention) { _, _ in saveChanges() }
        .onChange(of: appState.config.antiSpoofing) { _, _ in saveChanges() }
        .onChange(of: appState.config.autoUnlock) { _, _ in saveChanges() }
        .onChange(of: appState.config.unlockNotifications) { _, _ in saveChanges() }
        .onChange(of: appState.config.scanTimeoutSeconds) { _, _ in saveChanges() }
        .onChange(of: appState.config.cooldownSeconds) { _, _ in saveChanges() }
        .onChange(of: appState.config.cameraIndex) { _, _ in saveChanges() }
        .onChange(of: appState.config.resolution) { _, _ in saveChanges() }
    }

    private var strictnessLabel: String {
        switch appState.config.tolerance {
        case ..<0.44: return "Very Strict"
        case 0.44..<0.55: return "Recommended"
        default: return "Relaxed"
        }
    }

    private func saveChanges() {
        appState.saveConfiguration()
        withAnimation {
            showSavedAlert = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            withAnimation {
                showSavedAlert = false
            }
        }
    }
}
