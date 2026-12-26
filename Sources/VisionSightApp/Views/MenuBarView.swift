import SwiftUI
import VisionSightLib

struct MenuBarView: View {
    @ObservedObject var appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack(spacing: 10) {
                VisionSightLogoView(size: 38, isActive: appState.isDaemonRunning)

                VStack(alignment: .leading, spacing: 1) {
                    Text("VisionSight")
                        .font(.headline)
                    Text(appState.isDaemonRunning ? "Protection Active" : "Protection Paused")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(appState.isDaemonRunning ? .green : .secondary)
                }

                Spacer()

                Toggle("", isOn: Binding(
                    get: { appState.isDaemonRunning },
                    set: { _ in appState.toggleDaemon() }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }
            .padding(.bottom, 2)

            Divider()

            // Info Rows
            VStack(spacing: 8) {
                HStack {
                    Text("State")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(appState.daemonState.rawValue.capitalized)
                        .font(.caption.weight(.semibold))
                }

                if let lastAuth = appState.lastAuthName {
                    HStack {
                        Text("Last Unlock")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(lastAuth)
                            .font(.caption.weight(.semibold))
                    }
                }

                HStack {
                    Text("Profiles")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(appState.identities.count)")
                        .font(.caption.weight(.semibold))
                }

                HStack {
                    Text("Attention")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(appState.config.requireAttention ? "On" : "Off")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(appState.config.requireAttention ? .green : .secondary)
                }

                HStack {
                    Text("Anti-Spoofing")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(appState.config.antiSpoofing ? "On" : "Off")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(appState.config.antiSpoofing ? .green : .secondary)
                }
            }
            .padding(.vertical, 2)

            Divider()

            // Action
            Button {
                NSApp.setActivationPolicy(.regular)
                openWindow(id: "dashboard")
                for window in NSApp.windows where window.canBecomeMain {
                    window.makeKeyAndOrderFront(nil)
                }
                NSApp.activate(ignoringOtherApps: true)
            } label: {
                Label("Open VisionSight...", systemImage: "macwindow")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .liquidGlassButton()

            Divider()

            Button("Quit VisionSight") {
                appState.stopDaemon()
                NSApp.terminate(nil)
            }
            .buttonStyle(.plain)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.red)
        }
        .padding(16)
        .frame(width: 272)
        .fixedSize(horizontal: true, vertical: true)
        .background(Color(red: 0.96, green: 0.98, blue: 1.0).opacity(0.55))
        .onAppear {
            appState.onUnlockSucceeded = { userName, duration in
                UnlockOverlayController.shared.show(
                    userName: userName,
                    durationSeconds: duration
                )
            }
            if !appState.needsOnboarding && !appState.isDaemonRunning {
                appState.startDaemon()
            }
        }
    }
}
