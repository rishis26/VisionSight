import SwiftUI
import VisionSightLib
import AVFoundation

/// Light, translucent macOS Liquid Glass camera preview for Face ID enrollment & monitoring.
struct CameraPreviewView: View {
    @ObservedObject var camera: CameraController
    var showFaceGuide: Bool = true
    var cornerRadius: CGFloat = 18

    @State private var shimmerPhase: CGFloat = -0.35

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        GeometryReader { geo in
            ZStack {
                // 1. Clean Live Camera Feed or Light Frosted Placeholder
                if let frame = camera.currentFrame {
                    Image(decorative: frame, scale: 1.0, orientation: .up)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .scaleEffect(x: -1, y: 1)
                        .clipped()
                } else {
                    ZStack {
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.75),
                                Color(red: 0.92, green: 0.95, blue: 0.99).opacity(0.85)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )

                        VStack(spacing: 10) {
                            if let error = camera.errorMessage {
                                Image(systemName: "camera.trianglebadge.exclamationmark")
                                    .font(.title2)
                                    .foregroundStyle(.secondary)
                                Text(error)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 16)
                            } else {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Connecting Camera...")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                // 2. Animated Architectural Face Viewfinder
                if showFaceGuide && camera.isSessionReady {
                    let guideSize = CGSize(
                        width: min(geo.size.width * 0.56, 178),
                        height: min(geo.size.height * 0.74, 206)
                    )
                    let guideColor: Color = camera.isAttentionActive
                        ? .green
                        : (camera.detectedFaceCount == 1 ? .white : .white.opacity(0.55))

                    ZStack {
                        // Subtle radial daylight vignette
                        RadialGradient(
                            colors: [Color.clear, Color.black.opacity(0.18)],
                            center: .center,
                            startRadius: geo.size.width * 0.34,
                            endRadius: geo.size.width * 0.74
                        )

                        // Soft translucent frosted light sweep while acquiring attention lock
                        if !camera.isAttentionActive {
                            LinearGradient(
                                colors: [
                                    Color.clear,
                                    Color.white.opacity(0.20),
                                    Color.clear
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .frame(height: 54)
                            .offset(y: (shimmerPhase - 0.5) * geo.size.height)
                            .allowsHitTesting(false)
                            .onAppear {
                                shimmerPhase = -0.3
                                withAnimation(.easeInOut(duration: 2.1).repeatForever(autoreverses: true)) {
                                    shimmerPhase = 1.3
                                }
                            }
                        }

                        // Soft outer frame
                        RoundedRectangle(cornerRadius: 36, style: .continuous)
                            .strokeBorder(guideColor.opacity(camera.isAttentionActive ? 0.35 : 0.22), lineWidth: 1)
                            .frame(width: guideSize.width, height: guideSize.height)

                        // Precision corner brackets that lock gently inward on attention
                        ViewfinderBrackets(cornerRadius: 34, armLength: 22)
                            .stroke(
                                guideColor.opacity(camera.isAttentionActive ? 0.95 : 0.78),
                                style: StrokeStyle(lineWidth: camera.isAttentionActive ? 2.6 : 1.9, lineCap: .round)
                            )
                            .frame(width: guideSize.width, height: guideSize.height)
                            .scaleEffect(camera.isAttentionActive ? 0.97 : 1.03)
                            .shadow(color: camera.isAttentionActive ? Color.green.opacity(0.35) : .clear, radius: 10)
                            .animation(.spring(response: 0.34, dampingFraction: 0.76), value: camera.isAttentionActive)
                    }
                }

                // 3. Floating Light Liquid Glass HUD Pills
                VStack {
                    LiquidGlassContainer(spacing: 8) {
                        HStack {
                            Text(camera.activeDeviceName)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.primary.opacity(0.85))
                                .liquidGlassPill(horizontalPadding: 9, verticalPadding: 4)

                            Spacer()

                            HStack(spacing: 5) {
                                Circle()
                                    .fill(camera.isAttentionActive ? Color.green : (camera.detectedFaceCount == 1 ? Color.orange : Color.secondary))
                                    .frame(width: 6, height: 6)

                                Text(statusText)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.primary.opacity(0.9))
                                    .contentTransition(.numericText())
                            }
                            .liquidGlassPill(
                                tint: camera.isAttentionActive ? .green : (camera.detectedFaceCount == 1 ? .orange : nil),
                                horizontalPadding: 10,
                                verticalPadding: 4
                            )
                            .animation(.spring(response: 0.30, dampingFraction: 0.8), value: statusText)
                        }
                    }
                    .padding(10)

                    Spacer()
                }
            }
        }
        .frame(minHeight: 200)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.95),
                        Color.white.opacity(0.45)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1.2
            )
        )
        .shadow(color: Color.black.opacity(0.08), radius: 14, x: 0, y: 6)
    }

    private var statusText: String {
        if camera.detectedFaceCount == 0 {
            return "Center Face"
        } else if camera.isAttentionActive {
            return "Attention Verified"
        } else {
            return camera.livenessStatusText
        }
    }
}

private struct ViewfinderBrackets: Shape {
    let cornerRadius: CGFloat
    let armLength: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let r = min(cornerRadius, min(rect.width, rect.height) * 0.35)
        let arm = armLength

        // Top-Left
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + r + arm))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        path.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + r + arm, y: rect.minY))

        // Top-Right
        path.move(to: CGPoint(x: rect.maxX - r - arm, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + r + arm))

        // Bottom-Right
        path.move(to: CGPoint(x: rect.maxX, y: rect.maxY - r - arm))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - r - arm, y: rect.maxY))

        // Bottom-Left
        path.move(to: CGPoint(x: rect.minX + r + arm, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - r - arm))

        return path
    }
}
