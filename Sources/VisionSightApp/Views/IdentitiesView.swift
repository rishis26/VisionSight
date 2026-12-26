import SwiftUI
import VisionSightLib

struct IdentitiesView: View {
    @ObservedObject var appState: AppState

    @StateObject private var camera = CameraController()
    @State private var newName: String = ""
    @State private var isCapturing: Bool = false
    @State private var enrollFeedback: (message: String, style: InlineFeedbackBanner.Style)?

    // Verification testing
    @State private var testFeedback: (message: String, style: InlineFeedbackBanner.Style)?
    @State private var isTesting: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Identities")
                        .font(.system(size: 26, weight: .bold))
                    Text("Enroll authorized faces with 16-point craniofacial geometry.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                // ── 1. Enroll Face Section ────────────────────────────────────
                VStack(alignment: .leading, spacing: 16) {
                    Text("Enroll New Face")
                        .font(.system(size: 14, weight: .semibold))

                    HStack(alignment: .top, spacing: 20) {
                        CameraPreviewView(camera: camera)
                            .frame(width: 320, height: 230)

                        VStack(alignment: .leading, spacing: 14) {
                            Text("Center your face and look straight into the camera.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)

                            VStack(alignment: .leading, spacing: 7) {
                                HStack(spacing: 8) {
                                    Image(systemName: camera.detectedFaceCount == 1 ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(camera.detectedFaceCount == 1 ? .green : .secondary)
                                        .contentTransition(.symbolEffect(.replace))
                                    Text("Face centered in frame")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(camera.detectedFaceCount == 1 ? .primary : .secondary)
                                }
                                .animation(.spring(response: 0.28, dampingFraction: 0.8), value: camera.detectedFaceCount)

                                HStack(spacing: 8) {
                                    Image(systemName: camera.isAttentionActive ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(camera.isAttentionActive ? .green : .secondary)
                                        .contentTransition(.symbolEffect(.replace))
                                    Text("Looking directly at camera")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(camera.isAttentionActive ? .primary : .secondary)
                                }
                                .animation(.spring(response: 0.28, dampingFraction: 0.8), value: camera.isAttentionActive)
                            }
                            .padding(.vertical, 2)

                            TextField("Full Name", text: $newName)
                                .liquidGlassField()

                            Button {
                                enrollCurrentFace()
                            } label: {
                                HStack(spacing: 6) {
                                    if isCapturing {
                                        ProgressView().controlSize(.small)
                                        Text("Enrolling...")
                                    } else {
                                        Image(systemName: "person.crop.circle.badge.plus")
                                        Text("Register Face")
                                    }
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .liquidGlassButton(prominent: true, tint: .blue)
                            .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty || isCapturing)

                            if let feedback = enrollFeedback {
                                InlineFeedbackBanner(message: feedback.message, style: feedback.style)
                                    .transition(.opacity.combined(with: .move(edge: .top)))
                            }

                            Spacer(minLength: 0)
                        }
                    }
                }
                .liquidGlassCard()

                // ── 2. Enrolled Profiles Section ─────────────────────────────
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Registered Profiles (\(appState.identities.count))")
                            .font(.system(size: 14, weight: .semibold))

                        Spacer()

                        Button {
                            testLiveRecognition()
                        } label: {
                            Label(isTesting ? "Verifying..." : "Test Match", systemImage: "eye")
                        }
                        .liquidGlassButton()
                        .controlSize(.small)
                        .disabled(appState.identities.isEmpty || isTesting)
                    }

                    if let feedback = testFeedback {
                        InlineFeedbackBanner(message: feedback.message, style: feedback.style)
                    }

                    if appState.identities.isEmpty {
                        ContentUnavailableView(
                            "No Profiles Enrolled",
                            systemImage: "person.crop.circle.badge.plus",
                            description: Text("Register your face above to enable auto-unlock on display wake.")
                        )
                        .padding(.vertical, 20)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(appState.identities.enumerated()), id: \.element.id) { index, id in
                                if index > 0 {
                                    Divider().padding(.vertical, 8)
                                }

                                HStack(spacing: 12) {
                                    ZStack {
                                        Circle()
                                            .fill(Color.accentColor.opacity(0.14))
                                            .frame(width: 36, height: 36)
                                        Text(String(id.name.prefix(1)).uppercased())
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(Color.accentColor)
                                    }

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 8) {
                                            Text(id.name)
                                                .font(.system(size: 14, weight: .semibold))

                                            Text(id.isHighSecurityV2 ? "Geometry Lock" : "Legacy Profile")
                                                .font(.system(size: 10.5, weight: .medium))
                                                .foregroundStyle(id.isHighSecurityV2 ? .green : .orange)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(
                                                    Capsule()
                                                        .fill((id.isHighSecurityV2 ? Color.green : Color.orange).opacity(0.12))
                                                )
                                        }

                                        Text("Enrolled \(id.registeredAt.formatted(date: .abbreviated, time: .shortened))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    Button(role: .destructive) {
                                        withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                                            appState.removeIdentity(named: id.name)
                                        }
                                    } label: {
                                        Image(systemName: "trash")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.borderless)
                                }
                                .padding(.vertical, 4)
                                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                            }
                        }
                        .animation(.spring(response: 0.32, dampingFraction: 0.84), value: appState.identities.count)
                    }
                }
                .liquidGlassCard()

                Spacer()
            }
            .frame(maxWidth: 900, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            camera.start(cameraIndex: appState.config.cameraIndex)
        }
        .onDisappear {
            camera.stop()
        }
    }

    private func enrollCurrentFace() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }

        isCapturing = true
        enrollFeedback = ("Capturing 3-sample biometric geometry...", .info)

        Task {
            let buffers = await camera.captureBurstBuffers(
                cameraIndex: appState.config.cameraIndex,
                count: 3,
                warmupFrames: 5,
                timeoutSeconds: 3.0
            )

            guard !buffers.isEmpty else {
                await MainActor.run {
                    enrollFeedback = ("Could not capture camera frame.", .error)
                    isCapturing = false
                }
                return
            }

            let engine = appState.faceEngine
            let liveness = appState.livenessDetector
            do {
                let identity = try engine.enrollIdentity(
                    name: name,
                    sampleBuffers: buffers,
                    liveness: liveness,
                    requireAttention: appState.config.requireAttention,
                    antiSpoofing: appState.config.antiSpoofing
                )
                try IdentityStore.register(identity)

                await MainActor.run {
                    newName = ""
                    enrollFeedback = ("Enrolled '\(name)' with 16-point Geometry Lock.", .success)
                    isCapturing = false
                    appState.refreshIdentities()
                    appState.refreshPermissions()
                }
            } catch {
                await MainActor.run {
                    enrollFeedback = (error.localizedDescription, .error)
                    isCapturing = false
                }
            }
        }
    }

    private func testLiveRecognition() {
        isTesting = true
        testFeedback = ("Analyzing live camera feed...", .info)

        Task {
            guard let pixelBuffer = camera.captureActiveBuffer() else {
                await MainActor.run {
                    testFeedback = ("No active camera frame available.", .error)
                    isTesting = false
                }
                return
            }

            let engine = appState.faceEngine
            let liveness = appState.livenessDetector
            let identities = appState.identities
            let tolerance = Float(appState.config.tolerance)

            do {
                let verdict = try engine.verifyFrame(
                    pixelBuffer: pixelBuffer,
                    liveness: liveness,
                    identities: identities,
                    tolerance: tolerance,
                    requireAttention: appState.config.requireAttention,
                    antiSpoofing: appState.config.antiSpoofing,
                    allowMultipleFaces: false
                )

                await MainActor.run {
                    switch verdict {
                    case .matched(let match):
                        let geo = match.geometryDistance.map { String(format: ", Geometry: %.3f", $0) } ?? ""
                        testFeedback = ("Recognized '\(match.name)' (Feature: \(String(format: "%.3f", match.distance))\(geo))", .success)
                    case .noFace:
                        testFeedback = ("No face detected in camera.", .warning)
                    case .multipleFaces(let count):
                        testFeedback = ("Multiple faces detected (\(count)). Frame only one person.", .warning)
                    case .rejected(let reason):
                        testFeedback = (reason, .warning)
                    case .unrecognized(let closest, let dist, let geo):
                        let details = [
                            closest.map { "Closest: \($0)" },
                            dist.map { String(format: "Feature: %.3f", $0) },
                            geo.map { String(format: "Geometry: %.3f", $0) },
                        ].compactMap { $0 }.joined(separator: ", ")
                        testFeedback = (details.isEmpty ? "Face does not match any profile." : "Unrecognized face (\(details))", .error)
                    }
                    isTesting = false
                }
            } catch {
                await MainActor.run {
                    testFeedback = ("Verification failed: \(error.localizedDescription)", .error)
                    isTesting = false
                }
            }
        }
    }
}
