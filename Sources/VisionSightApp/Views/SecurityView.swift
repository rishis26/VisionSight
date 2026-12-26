import SwiftUI
import VisionSightLib

struct SecurityView: View {
    @ObservedObject var appState: AppState
    @State private var newPassword: String = ""
    @State private var saveStatus: String?
    @State private var isError: Bool = false
    @State private var showResetConfirmation: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Security")
                        .font(.system(size: 26, weight: .bold))
                    Text("Manage your login password in the macOS Keychain and biometric storage.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                // ── Keychain Credentials ──────────────────────────────────────
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        Text("Keychain Credentials")
                            .font(.system(size: 14, weight: .semibold))
                        Spacer()
                        if appState.keychainPasswordExists && (appState.keychainAccessible || !appState.keychainCheckCompleted) {
                            Label(appState.keychainAccessible ? "Authorized" : "Configured", systemImage: "checkmark.shield.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.green)
                        } else if appState.keychainPasswordExists && appState.keychainCheckCompleted {
                            Label("Re-Save Required", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.orange)
                        }
                    }

                    Text("Your Mac login password is stored locally in the encrypted system Keychain and never written to app files.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    if appState.keychainPasswordExists && appState.keychainCheckCompleted && !appState.keychainAccessible {
                        InlineFeedbackBanner(
                            message: "An older build created this entry. Save your password below so the current build owns it.",
                            style: .warning
                        )
                    }

                    SecureField("Mac Login Password", text: $newPassword)
                        .liquidGlassField()

                    HStack(spacing: 10) {
                        Button("Save Password") {
                            savePassword()
                        }
                        .liquidGlassButton(prominent: true, tint: .blue)
                        .disabled(newPassword.isEmpty)

                        if appState.keychainPasswordExists && appState.keychainCheckCompleted && !appState.keychainAccessible {
                            Button("Request Keychain Access") {
                                appState.reloadKeychainCredential()
                            }
                            .liquidGlassButton()
                        }
                    }

                    if let status = saveStatus {
                        InlineFeedbackBanner(message: status, style: isError ? .error : .success)
                    }
                }
                .liquidGlassCard()

                // ── Reset Data ────────────────────────────────────────────────
                VStack(alignment: .leading, spacing: 12) {
                    Text("Reset VisionSight")
                        .font(.system(size: 14, weight: .semibold))

                    Text("Erase all enrolled face profiles, audit logs, and your saved Mac password from the Keychain.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Button("Reset All Data", role: .destructive) {
                        showResetConfirmation = true
                    }
                    .liquidGlassButton(tint: .red)
                }
                .liquidGlassCard()

                Spacer()
            }
            .frame(maxWidth: 900, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
        .confirmationDialog(
            "Are you sure you want to reset all VisionSight data?",
            isPresented: $showResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Erase Everything", role: .destructive) {
                resetAll()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will permanently delete your stored Keychain password and all enrolled face profiles.")
        }
    }

    private func savePassword() {
        guard !newPassword.isEmpty else { return }
        do {
            let saved = newPassword
            try KeychainManager.save(password: saved)
            newPassword = ""
            saveStatus = "Password securely saved to Apple Keychain."
            isError = false
            appState.markKeychainSaved(password: saved)
            appState.refreshPermissions()
        } catch {
            saveStatus = "Failed to save password: \(error.localizedDescription)"
            isError = true
        }
    }

    private func resetAll() {
        UserDefaults.standard.removeObject(forKey: "VisionSight.hasCompletedSetup")
        try? KeychainManager.delete()
        try? FileManager.default.removeItem(at: AppPaths.appDataDir)
        AppPaths.ensureDirectoriesExist()
        appState.refreshIdentities()
        appState.refreshPermissions()
        saveStatus = "All biometric and Keychain data erased."
        isError = false
    }
}
