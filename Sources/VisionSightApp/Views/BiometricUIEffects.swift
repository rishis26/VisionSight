import SwiftUI
import AppKit

// MARK: - Light macOS Liquid Glass Theme

public enum AppleTheme {
    // Light, airy luminous base colors
    public static let canvasBase = Color(red: 0.96, green: 0.975, blue: 0.995)
    public static let glassWash = Color.white.opacity(0.56)
    public static let glassSubtleWash = Color.white.opacity(0.42)
    public static let specularTop = Color.white.opacity(0.95)
    public static let specularBottom = Color.white.opacity(0.30)

    public static let accent = Color.accentColor
    public static let green = Color.green
    public static let amber = Color.orange
    public static let red = Color.red
    public static let secondaryText = Color.secondary
}

// MARK: - Transparent Window Configurator

public struct TransparentWindowConfigurator: NSViewRepresentable {
    public init() {}

    public func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.styleMask.insert([.fullSizeContentView, .resizable, .miniaturizable, .closable])
            window.collectionBehavior.insert(.fullScreenPrimary)
            window.backgroundColor = NSColor(red: 0.96, green: 0.975, blue: 0.995, alpha: 1.0)
            window.appearance = NSAppearance(named: .aqua)
        }
        return view
    }

    public func updateNSView(_ nsView: NSView, context: Context) {}
}

// MARK: - Native Aqua Window Translucency

public struct LightGlassBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground

    public init(material: NSVisualEffectView.Material = .underWindowBackground) {
        self.material = material
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .aqua)
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.appearance = NSAppearance(named: .aqua)
    }
}

// MARK: - Airy Light Atmospheric Canvas

/// Soft, bright sunlit canvas with subtle atmospheric drift behind translucent Liquid Glass surfaces.
public struct LiquidGlassCanvas: View {
    @State private var drift: Bool = false

    public init() {}

    public var body: some View {
        ZStack {
            // Solid bright base prevents dark/black background in macOS Full Screen
            AppleTheme.canvasBase

            LightGlassBackdrop(material: .underWindowBackground)

            // Soft pearlescent daylight wash
            LinearGradient(
                colors: [
                    Color(red: 0.968, green: 0.980, blue: 0.998).opacity(0.88),
                    Color(red: 0.935, green: 0.960, blue: 0.992).opacity(0.84),
                    Color(red: 0.955, green: 0.968, blue: 0.990).opacity(0.90)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Subtle ambient daylight refraction orbs for Liquid Glass depth
            RadialGradient(
                colors: [
                    Color(red: 0.68, green: 0.85, blue: 1.0).opacity(0.30),
                    Color.clear
                ],
                center: drift ? UnitPoint(x: 0.18, y: 0.14) : UnitPoint(x: 0.08, y: 0.06),
                startRadius: 20,
                endRadius: 580
            )

            RadialGradient(
                colors: [
                    Color(red: 0.75, green: 0.93, blue: 0.90).opacity(0.24),
                    Color.clear
                ],
                center: drift ? UnitPoint(x: 0.85, y: 0.84) : UnitPoint(x: 0.94, y: 0.92),
                startRadius: 20,
                endRadius: 520
            )

            RadialGradient(
                colors: [
                    Color(red: 0.83, green: 0.86, blue: 1.0).opacity(0.20),
                    Color.clear
                ],
                center: drift ? UnitPoint(x: 0.88, y: 0.16) : UnitPoint(x: 0.78, y: 0.10),
                startRadius: 10,
                endRadius: 460
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 14).repeatForever(autoreverses: true)) {
                drift = true
            }
        }
    }
}

// MARK: - Liquid Glass Card Modifier

public struct LiquidGlassCard: ViewModifier {
    var cornerRadius: CGFloat = 18
    var padding: CGFloat = 18
    var tint: Color? = nil
    var interactive: Bool = false

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        Group {
            if #available(macOS 26.0, *) {
                let glassStyle: Glass = {
                    var g = Glass.regular
                    if let tint {
                        g = g.tint(tint.opacity(0.18))
                    } else {
                        g = g.tint(Color.white.opacity(0.45))
                    }
                    if interactive {
                        g = g.interactive()
                    }
                    return g
                }()

                content
                    .padding(padding)
                    .background(
                        shape
                            .fill(Color.white.opacity(0.56))
                            .overlay(
                                shape.fill(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(0.52),
                                            Color.white.opacity(0.16)
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                            )
                    )
                    .glassEffect(glassStyle, in: shape)
                    .overlay(
                        shape.strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.95),
                                    Color.black.opacity(0.06)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.85
                        )
                    )
                    .shadow(color: Color.black.opacity(0.035), radius: 9, x: 0, y: 3)
            } else {
                content
                    .padding(padding)
                    .background(.ultraThinMaterial, in: shape)
                    .background(
                        shape
                            .fill((tint ?? Color.white).opacity(tint == nil ? 0.50 : 0.08))
                    )
                    .overlay(
                        shape.strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.9),
                                    Color.black.opacity(0.07)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.85
                        )
                    )
                    .shadow(color: Color.black.opacity(0.035), radius: 9, x: 0, y: 3)
            }
        }
    }
}

// MARK: - Liquid Glass Capsule Pill Modifier

public struct LiquidGlassPill: ViewModifier {
    var tint: Color? = nil
    var interactive: Bool = false
    var horizontalPadding: CGFloat = 10
    var verticalPadding: CGFloat = 5

    public func body(content: Content) -> some View {
        let shape = Capsule(style: .continuous)

        Group {
            if #available(macOS 26.0, *) {
                let glassStyle: Glass = {
                    var g = Glass.regular
                    if let tint {
                        g = g.tint(tint.opacity(0.22))
                    } else {
                        g = g.tint(Color.white.opacity(0.5))
                    }
                    if interactive {
                        g = g.interactive()
                    }
                    return g
                }()

                content
                    .padding(.horizontal, horizontalPadding)
                    .padding(.vertical, verticalPadding)
                    .background(shape.fill(Color.white.opacity(0.42)))
                    .glassEffect(glassStyle, in: shape)
                    .overlay(
                        shape.strokeBorder(Color.white.opacity(0.78), lineWidth: 0.8)
                    )
                    .shadow(color: Color.black.opacity(0.04), radius: 6, x: 0, y: 2)
            } else {
                content
                    .padding(.horizontal, horizontalPadding)
                    .padding(.vertical, verticalPadding)
                    .background(.ultraThinMaterial, in: shape)
                    .background(shape.fill((tint ?? Color.white).opacity(tint == nil ? 0.48 : 0.12)))
                    .overlay(
                        shape.strokeBorder(Color.white.opacity(0.75), lineWidth: 0.8)
                    )
                    .shadow(color: Color.black.opacity(0.04), radius: 6, x: 0, y: 2)
            }
        }
    }
}

// MARK: - Liquid Glass Button Helper

public struct LiquidGlassButtonModifier: ViewModifier {
    var prominent: Bool = false
    var tint: Color? = nil

    public func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            if prominent {
                content
                    .buttonStyle(.glassProminent)
                    .tint(tint ?? .accentColor)
            } else {
                content
                    .buttonStyle(.glass)
                    .tint(tint)
            }
        } else {
            if prominent {
                content
                    .buttonStyle(.borderedProminent)
                    .tint(tint ?? .accentColor)
            } else {
                content
                    .buttonStyle(.bordered)
                    .tint(tint)
            }
        }
    }
}

// MARK: - Liquid Glass Morphing Container

public struct LiquidGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    public init(spacing: CGFloat = 10, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    public var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

// MARK: - Light Glass Icon Badge

public struct LiquidGlassIconBadge: View {
    let systemName: String
    var color: Color = .accentColor
    var size: CGFloat = 46

    public init(systemName: String, color: Color = .accentColor, size: CGFloat = 46) {
        self.systemName = systemName
        self.color = color
        self.size = size
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.92),
                            color.opacity(0.14)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white, Color.white.opacity(0.4)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
                .shadow(color: color.opacity(0.15), radius: 8, x: 0, y: 4)

            Image(systemName: systemName)
                .font(.system(size: size * 0.48, weight: .medium))
                .foregroundStyle(color)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - VisionSight Brand Logo Loader & Badge

public enum VisionSightLogo {
    public static let image: NSImage? = {
        let resourceBundleCandidates: [URL] = [
            Bundle.main.bundleURL.appendingPathComponent("VisionSight_VisionSightApp.bundle"),
            Bundle.main.resourceURL?.appendingPathComponent("VisionSight_VisionSightApp.bundle"),
            Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("VisionSight_VisionSightApp.bundle"),
        ].compactMap { $0 }

        var candidates: [URL] = []
        if let mainIcon = Bundle.main.url(forResource: "icon", withExtension: "png") {
            candidates.append(mainIcon)
        }
        for bundleURL in resourceBundleCandidates {
            if let resourceBundle = Bundle(url: bundleURL),
               let bundledIcon = resourceBundle.url(forResource: "icon", withExtension: "png") {
                candidates.append(bundledIcon)
            }
        }
        candidates.append(Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/icon.png"))
        candidates.append(
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Sources/VisionSightApp/Resources/icon.png")
        )
        candidates.append(
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("assets/icon.png")
        )

        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            if let img = NSImage(contentsOf: url) {
                return img
            }
        }
        return nil
    }()

    public static func menuBarIcon(active: Bool) -> NSImage? {
        guard let source = image else { return nil }
        let targetSize = NSSize(width: 18, height: 18)
        let img = NSImage(size: targetSize, flipped: false) { rect in
            let aspect = source.size.width / max(source.size.height, 1)
            let drawWidth = targetSize.width
            let drawHeight = drawWidth / aspect
            let drawRect = NSRect(
                x: (rect.width - drawWidth) / 2,
                y: (rect.height - drawHeight) / 2,
                width: drawWidth,
                height: drawHeight
            )
            source.draw(
                in: drawRect,
                from: .zero,
                operation: .sourceOver,
                fraction: active ? 1.0 : 0.42
            )
            return true
        }
        img.isTemplate = true
        return img
    }
}

public struct VisionSightLogoView: View {
    var size: CGFloat = 42
    var isActive: Bool = true

    public init(size: CGFloat = 42, isActive: Bool = true) {
        self.size = size
        self.isActive = isActive
    }

    public var body: some View {
        let radius = size * 0.28
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        ZStack {
            shape
                .fill(
                    LinearGradient(
                        colors: isActive
                            ? [
                                Color(red: 0.17, green: 0.20, blue: 0.29).opacity(0.92),
                                Color(red: 0.10, green: 0.13, blue: 0.20).opacity(0.96)
                            ]
                            : [
                                Color(red: 0.42, green: 0.45, blue: 0.52).opacity(0.75),
                                Color(red: 0.30, green: 0.33, blue: 0.40).opacity(0.82)
                            ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.92),
                                Color.white.opacity(0.35)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                )
                .shadow(color: Color.black.opacity(0.14), radius: 8, x: 0, y: 4)
                .frame(width: size, height: size)

            if let nsImage = VisionSightLogo.image {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(size * 0.20)
                    .opacity(isActive ? 1.0 : 0.72)
            } else {
                Image(systemName: "faceid")
                    .font(.system(size: size * 0.48, weight: .medium))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - View Extensions

public extension View {
    func liquidGlassCard(
        cornerRadius: CGFloat = 16,
        padding: CGFloat = 18,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(LiquidGlassCard(cornerRadius: cornerRadius, padding: padding, tint: tint, interactive: interactive))
    }

    func appleCard(cornerRadius: CGFloat = 16, padding: CGFloat = 18) -> some View {
        modifier(LiquidGlassCard(cornerRadius: cornerRadius, padding: padding))
    }

    func liquidGlassPill(
        tint: Color? = nil,
        interactive: Bool = false,
        horizontalPadding: CGFloat = 10,
        verticalPadding: CGFloat = 5
    ) -> some View {
        modifier(LiquidGlassPill(
            tint: tint,
            interactive: interactive,
            horizontalPadding: horizontalPadding,
            verticalPadding: verticalPadding
        ))
    }

    func liquidGlassButton(prominent: Bool = false, tint: Color? = nil) -> some View {
        modifier(LiquidGlassButtonModifier(prominent: prominent, tint: tint))
    }

    func liquidGlassField(cornerRadius: CGFloat = 10) -> some View {
        self
            .textFieldStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.white.opacity(0.65))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white, Color.white.opacity(0.45)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(color: Color.black.opacity(0.03), radius: 4, x: 0, y: 2)
    }
}

// MARK: - Clean Aligned Toggle Row

public struct CleanToggleRow: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool
    var icon: String? = nil
    var iconColor: Color = .accentColor

    public init(
        title: String,
        subtitle: String,
        isOn: Binding<Bool>,
        icon: String? = nil,
        iconColor: Color = .accentColor
    ) {
        self.title = title
        self.subtitle = subtitle
        self._isOn = isOn
        self.icon = icon
        self.iconColor = iconColor
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(iconColor)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(iconColor.opacity(0.12))
                    )
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .medium))
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 20)

            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }
}

// MARK: - Inline Feedback Banner (Zero Emoji, SF Symbol Based)

public struct InlineFeedbackBanner: View {
    public enum Style {
        case success, warning, error, info

        var icon: String {
            switch self {
            case .success: return "checkmark.circle.fill"
            case .warning: return "exclamationmark.triangle.fill"
            case .error: return "xmark.circle.fill"
            case .info: return "info.circle.fill"
            }
        }

        var color: Color {
            switch self {
            case .success: return .green
            case .warning: return .orange
            case .error: return .red
            case .info: return .accentColor
            }
        }
    }

    let message: String
    let style: Style

    public init(message: String, style: Style) {
        self.message = message
        self.style = style
    }

    public var body: some View {
        HStack(spacing: 8) {
            Image(systemName: style.icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(style.color)

            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(style.color.opacity(0.09))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(style.color.opacity(0.22), lineWidth: 0.75)
        )
    }
}

// MARK: - Precision Biometric Hero Beacon

/// Minimal concentric glass rings framing the VisionSight emblem with live biometric states.
public struct VisionSightHeroBeacon: View {
    public enum BeaconState: Equatable {
        case idle
        case scanning
        case verified
        case failed
    }

    let isActive: Bool
    let state: BeaconState

    @State private var breathe: Bool = false
    @State private var rippleExpand: Bool = false
    @State private var spin: Double = 0
    @State private var shakeOffset: CGFloat = 0

    public init(isActive: Bool, state: BeaconState = .idle) {
        self.isActive = isActive
        self.state = state
    }

    public init(isActive: Bool, isScanning: Bool) {
        self.isActive = isActive
        self.state = isScanning ? .scanning : .idle
    }

    private var accentTint: Color {
        switch state {
        case .idle: return isActive ? .green : .secondary
        case .scanning: return .accentColor
        case .verified: return .green
        case .failed: return .orange
        }
    }

    public var body: some View {
        ZStack {
            // Outer atmospheric halo
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            accentTint.opacity(state == .idle && !isActive ? 0.05 : 0.16),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 16,
                        endRadius: 56
                    )
                )
                .frame(width: 112, height: 112)
                .scaleEffect(breathe ? 1.07 : 0.94)

            // Sonar ripple pulse during active scanning
            if state == .scanning {
                Circle()
                    .strokeBorder(Color.accentColor.opacity(rippleExpand ? 0.0 : 0.45), lineWidth: 1.5)
                    .frame(width: 88, height: 88)
                    .scaleEffect(rippleExpand ? 1.38 : 1.0)
            }

            // Outer hairline dial
            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.95),
                            Color.black.opacity(0.08)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
                .frame(width: 88, height: 88)

            // Precision orbital / confirmation arc
            Circle()
                .trim(from: 0.0, to: state == .verified || state == .failed ? 1.0 : (state == .scanning ? 0.38 : 0.22))
                .stroke(
                    accentTint.opacity(state == .idle && !isActive ? 0.2 : 0.80),
                    style: StrokeStyle(lineWidth: state == .scanning || state == .verified ? 2.4 : 1.8, lineCap: .round)
                )
                .frame(width: 88, height: 88)
                .rotationEffect(.degrees(spin))
                .animation(.spring(response: 0.42, dampingFraction: 0.82), value: state)

            // Frosted inner dish
            Circle()
                .fill(Color.white.opacity(0.78))
                .overlay(
                    Circle()
                        .strokeBorder(Color.white, lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.05), radius: 8, x: 0, y: 3)
                .frame(width: 68, height: 68)
                .scaleEffect(state == .scanning ? 1.03 : 1.0)
                .animation(.spring(response: 0.32, dampingFraction: 0.72), value: state)

            VisionSightLogoView(size: 46, isActive: isActive || state == .scanning || state == .verified)

            // Subtle corner outcome badge
            if state == .verified || state == .failed {
                Image(systemName: state == .verified ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(state == .verified ? Color.green : Color.orange)
                    .background(Circle().fill(Color.white).padding(2))
                    .offset(x: 26, y: 26)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }
        .offset(x: shakeOffset)
        .animation(.spring(response: 0.32, dampingFraction: 0.75), value: state)
        .onAppear {
            withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
                breathe = true
            }
            restartOrbit(for: state)
        }
        .onChange(of: state) { _, newState in
            restartOrbit(for: newState)
            if newState == .scanning {
                rippleExpand = false
                withAnimation(.easeOut(duration: 1.15).repeatForever(autoreverses: false)) {
                    rippleExpand = true
                }
            } else {
                rippleExpand = false
            }

            if newState == .failed {
                triggerMicroShake()
            }
        }
    }

    private func restartOrbit(for currentState: BeaconState) {
        spin = 0
        guard currentState == .idle || currentState == .scanning else { return }
        let duration = currentState == .scanning ? 1.05 : 9.0
        withAnimation(.linear(duration: duration).repeatForever(autoreverses: false)) {
            spin = 360
        }
    }

    private func triggerMicroShake() {
        withAnimation(.spring(response: 0.10, dampingFraction: 0.45)) { shakeOffset = -5 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            withAnimation(.spring(response: 0.10, dampingFraction: 0.45)) { shakeOffset = 5 }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            withAnimation(.spring(response: 0.14, dampingFraction: 0.7)) { shakeOffset = 0 }
        }
    }
}

// MARK: - Minimal Liquid Glass Face Ring

public struct AppleFaceIDRing: View {
    let isAligned: Bool
    let isAttentionActive: Bool

    @State private var ringPulse: Bool = false

    public init(isAligned: Bool, isAttentionActive: Bool) {
        self.isAligned = isAligned
        self.isAttentionActive = isAttentionActive
    }

    public var body: some View {
        ZStack {
            // Soft luminous glass halo
            Circle()
                .stroke(
                    isAttentionActive
                        ? Color.green.opacity(0.85)
                        : (isAligned ? Color.white.opacity(0.9) : Color.white.opacity(0.45)),
                    lineWidth: isAttentionActive ? 3 : 1.75
                )
                .shadow(
                    color: isAttentionActive ? Color.green.opacity(0.35) : Color.white.opacity(0.4),
                    radius: isAttentionActive ? 8 : 4
                )
                .animation(.easeInOut(duration: 0.25), value: isAttentionActive)

            // Delicate refractive tick dashes
            Circle()
                .stroke(
                    isAttentionActive ? Color.green.opacity(0.75) : Color.white.opacity(0.55),
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [4, 18])
                )
                .opacity(ringPulse ? 0.9 : 0.4)
                .animation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true), value: ringPulse)
        }
        .onAppear {
            ringPulse = true
        }
    }
}
