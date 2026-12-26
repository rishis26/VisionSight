import SwiftUI
import AppKit

/// Displays a sleek floating macOS Liquid Glass HUD overlay near the top of the screen
/// right after Face ID unlocks the Mac.
@MainActor
public final class UnlockOverlayController {

    public static let shared = UnlockOverlayController()

    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?

    private init() {}

    /// Show the post-unlock Liquid Glass HUD overlay.
    public func show(userName: String, durationSeconds: Double? = nil) {
        dismissWorkItem?.cancel()
        panel?.orderOut(nil)
        panel = nil

        let model = OverlayAnimationModel()
        let overlayView = UnlockOverlayHUDView(
            userName: userName,
            durationSeconds: durationSeconds,
            model: model
        )
        .preferredColorScheme(.light)

        let hostingView = NSHostingView(rootView: overlayView)
        let fitting = hostingView.fittingSize
        let width = max(310, fitting.width + 8)
        let height = max(62, fitting.height + 8)
        hostingView.frame = NSRect(x: 0, y: 0, width: width, height: height)

        let screen = NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let originX = visibleFrame.midX - (width / 2)
        let originY = visibleFrame.maxY - height - 18

        let hudPanel = NSPanel(
            contentRect: NSRect(x: originX, y: originY, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hudPanel.level = .statusBar
        hudPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        hudPanel.isFloatingPanel = true
        hudPanel.hidesOnDeactivate = false
        hudPanel.isOpaque = false
        hudPanel.backgroundColor = .clear
        hudPanel.hasShadow = false
        hudPanel.ignoresMouseEvents = true
        hudPanel.appearance = NSAppearance(named: .aqua)
        hudPanel.contentView = hostingView

        self.panel = hudPanel
        hudPanel.orderFrontRegardless()

        // Animate entrance + ring draw + single frosted glass sheen sweep
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.44, dampingFraction: 0.78)) {
                model.isVisible = true
            }
            withAnimation(.easeOut(duration: 0.42).delay(0.10)) {
                model.ringProgress = 1.0
            }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.62).delay(0.20)) {
                model.checkPopped = true
            }
            withAnimation(.easeInOut(duration: 0.85).delay(0.14)) {
                model.sheenOffset = 1.35
            }
        }

        // Schedule smooth exit after ~2.4s
        let workItem = DispatchWorkItem { [weak self, weak model, weak hudPanel] in
            guard let self, let model, let hudPanel else { return }
            withAnimation(.easeInOut(duration: 0.30)) {
                model.isVisible = false
                model.checkPopped = false
                model.ringProgress = 0
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.34) { [weak self, weak hudPanel] in
                hudPanel?.orderOut(nil)
                if self?.panel === hudPanel {
                    self?.panel = nil
                }
            }
        }
        dismissWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: workItem)
    }
}

@MainActor
private final class OverlayAnimationModel: ObservableObject {
    @Published var isVisible: Bool = false
    @Published var checkPopped: Bool = false
    @Published var ringProgress: CGFloat = 0.0
    @Published var sheenOffset: CGFloat = -1.25
}

private struct UnlockOverlayHUDView: View {
    let userName: String
    let durationSeconds: Double?
    @ObservedObject var model: OverlayAnimationModel

    var body: some View {
        HStack(spacing: 12) {
            VisionSightLogoView(size: 34, isActive: true)

            VStack(alignment: .leading, spacing: 1.5) {
                Text("Unlocked with VisionSight")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)

                Text("Welcome back, \(userName)")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 10)

            ZStack {
                Circle()
                    .fill(Color.green.opacity(0.12))
                    .frame(width: 28, height: 28)

                Circle()
                    .trim(from: 0, to: model.ringProgress)
                    .stroke(Color.green.opacity(0.85), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 28, height: 28)

                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.green)
                    .scaleEffect(model.checkPopped ? 1.0 : 0.35)
                    .opacity(model.checkPopped ? 1.0 : 0.0)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            if #available(macOS 26.0, *) {
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.68))
                    .glassEffect(.regular.tint(Color.white.opacity(0.55)), in: .capsule)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white, Color.white.opacity(0.45)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.1
                            )
                    )
                    .shadow(color: Color.black.opacity(0.12), radius: 18, x: 0, y: 8)
            } else {
                Capsule(style: .continuous)
                    .fill(.ultraThinMaterial)
                    .background(Capsule(style: .continuous).fill(Color.white.opacity(0.62)))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(0.88), lineWidth: 1.1)
                    )
                    .shadow(color: Color.black.opacity(0.12), radius: 18, x: 0, y: 8)
            }
        }
        .overlay {
            GeometryReader { geo in
                LinearGradient(
                    colors: [
                        Color.clear,
                        Color.white.opacity(0.45),
                        Color.clear
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .frame(width: geo.size.width * 0.45)
                .offset(x: model.sheenOffset * geo.size.width)
                .allowsHitTesting(false)
            }
            .clipShape(Capsule(style: .continuous))
        }
        .padding(4)
        .opacity(model.isVisible ? 1 : 0)
        .blur(radius: model.isVisible ? 0 : 3)
        .scaleEffect(model.isVisible ? 1.0 : 0.92)
        .offset(y: model.isVisible ? 0 : -16)
    }
}
