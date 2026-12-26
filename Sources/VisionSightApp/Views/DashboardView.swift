import SwiftUI
import VisionSightLib

struct DashboardView: View {
    @ObservedObject var appState: AppState
    @State private var selectedTab: Tab = .overview

    enum Tab: String, CaseIterable, Identifiable {
        case overview = "Overview"
        case identities = "Identities"
        case settings = "Settings"
        case security = "Security"
        case logs = "Logs"

        var id: String { rawValue }
        var icon: String {
            switch self {
            case .overview: return "gauge.with.needle"
            case .identities: return "person.crop.circle"
            case .settings: return "slider.horizontal.3"
            case .security: return "lock.shield"
            case .logs: return "list.bullet.rectangle"
            }
        }
    }

    @Namespace private var sidebarNamespace
    @State private var isFullScreen: Bool = false
    @State private var hoveredTab: Tab?

    var body: some View {
        HStack(spacing: 0) {
            // ── Floating Light Liquid Glass Sidebar ───────────────────────────
            VStack(alignment: .leading, spacing: 14) {
                // Brand Header (traffic lights sit cleanly inside upper-left corner)
                HStack(spacing: 10) {
                    VisionSightLogoView(size: 32, isActive: appState.isDaemonRunning)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("VisionSight")
                            .font(.system(size: 13.5, weight: .semibold))
                        HStack(spacing: 5) {
                            Circle()
                                .fill(appState.isDaemonRunning ? Color.green : Color.secondary.opacity(0.45))
                                .frame(width: 6, height: 6)
                            Text(appState.isDaemonRunning ? "Active" : "Paused")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 6)
                .padding(.top, isFullScreen ? 8 : 34)

                // Navigation Items
                VStack(spacing: 3) {
                    ForEach(Tab.allCases) { tab in
                        sidebarRow(tab)
                    }
                }

                Spacer()

                // Minimal Footer Control
                VStack(spacing: 10) {
                    Divider()

                    HStack(spacing: 8) {
                        Circle()
                            .fill(appState.isDaemonRunning ? Color.green : Color.secondary.opacity(0.45))
                            .frame(width: 7, height: 7)

                        Text(appState.isDaemonRunning ? "Protection On" : "Protection Off")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)

                        Spacer()

                        Toggle("", isOn: Binding(
                            get: { appState.isDaemonRunning },
                            set: { _ in appState.toggleDaemon() }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 6)
                }
            }
            .padding(12)
            .frame(width: 222)
            .frame(maxHeight: .infinity)
            .liquidGlassCard(cornerRadius: 20, padding: 0)
            .padding(.leading, 8)
            .padding(.vertical, 8)

            // ── Detail Content Area ───────────────────────────────────────────
            Group {
                switch selectedTab {
                case .overview:
                    OverviewTab(
                        appState: appState,
                        onOpenSecurity: {
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                                selectedTab = .security
                            }
                        },
                        onOpenLogs: {
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                                selectedTab = .logs
                            }
                        }
                    )
                case .identities:
                    IdentitiesView(appState: appState)
                case .settings:
                    SettingsView(appState: appState)
                case .security:
                    SecurityView(appState: appState)
                case .logs:
                    LogsTabView()
                }
            }
            .id(selectedTab)
            .transition(.opacity.combined(with: .offset(y: 6)))
            .animation(.spring(response: 0.28, dampingFraction: 0.86), value: selectedTab)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { _ in
            withAnimation(.easeInOut(duration: 0.2)) { isFullScreen = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in
            withAnimation(.easeInOut(duration: 0.2)) { isFullScreen = false }
        }
    }

    @ViewBuilder
    private func sidebarRow(_ tab: Tab) -> some View {
        let isSelected = selectedTab == tab
        let isHovered = hoveredTab == tab

        Button {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                selectedTab = tab
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: tab.icon)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .frame(width: 18)

                Text(tab.rawValue)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.84))

                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7.5)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.accentColor.opacity(0.12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(Color.accentColor.opacity(0.20), lineWidth: 0.75)
                        )
                        .matchedGeometryEffect(id: "sidebar_selection", in: sidebarNamespace)
                } else if isHovered {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.black.opacity(0.045))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            withAnimation(.easeInOut(duration: 0.14)) {
                hoveredTab = inside ? tab : (hoveredTab == tab ? nil : hoveredTab)
            }
        }
    }
}

// MARK: - Overview Tab (Bento Architecture)

struct OverviewTab: View {
    @ObservedObject var appState: AppState
    var onOpenSecurity: (() -> Void)? = nil
    var onOpenLogs: (() -> Void)? = nil
    @State private var isTestingScan: Bool = false
    @State private var beaconState: VisionSightHeroBeacon.BeaconState = .idle
    @State private var testFeedback: (message: String, style: InlineFeedbackBanner.Style)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Overview")
                        .font(.system(size: 26, weight: .bold))
                    Spacer()
                    Text(appState.isDaemonRunning ? "Background Guard Running" : "Protection Paused")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                // ── 1. Precision Hero Card ───────────────────────────────────
                HStack(alignment: .center, spacing: 24) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            Text(appState.isDaemonRunning ? "Protection Active" : "Protection Paused")
                                .font(.system(size: 18, weight: .semibold))

                            Text(appState.daemonState.rawValue.capitalized)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(appState.isDaemonRunning ? .green : .secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule()
                                        .fill((appState.isDaemonRunning ? Color.green : Color.secondary).opacity(0.12))
                                )
                        }

                        Text("Wakes automatically on your lock screen, verifies your 16-point facial geometry, and unlocks your Mac.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 10) {
                            Button {
                                appState.toggleDaemon()
                            } label: {
                                Label(
                                    appState.isDaemonRunning ? "Pause Protection" : "Resume Protection",
                                    systemImage: appState.isDaemonRunning ? "pause.fill" : "play.fill"
                                )
                            }
                            .liquidGlassButton(prominent: !appState.isDaemonRunning, tint: .accentColor)

                            Button {
                                testScan()
                            } label: {
                                Label(isTestingScan ? "Scanning..." : "Test Unlock", systemImage: "bolt.fill")
                            }
                            .liquidGlassButton(prominent: appState.isDaemonRunning, tint: .accentColor)
                            .disabled(isTestingScan || appState.identities.isEmpty)
                        }
                    }

                    Spacer(minLength: 16)

                    VisionSightHeroBeacon(
                        isActive: appState.isDaemonRunning,
                        state: beaconState
                    )
                    .padding(.trailing, 6)
                }
                .liquidGlassCard(cornerRadius: 20, padding: 22)

                if let feedback = testFeedback {
                    InlineFeedbackBanner(message: feedback.message, style: feedback.style)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                // ── 2. Two-Column Bento Grid ─────────────────────────────────
                HStack(alignment: .top, spacing: 18) {
                    // Left Column: Security Controls
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Security Controls")
                            .font(.system(size: 14, weight: .semibold))

                        CleanToggleRow(
                            title: "Require Attention",
                            subtitle: "Eyes open and looking toward your Mac.",
                            isOn: $appState.config.requireAttention,
                            icon: "eye.fill",
                            iconColor: .blue
                        )
                        .onChange(of: appState.config.requireAttention) { _, _ in
                            appState.saveConfiguration()
                        }

                        Divider()

                        CleanToggleRow(
                            title: "Anti-Spoofing",
                            subtitle: "Reject static photos and digital displays.",
                            isOn: $appState.config.antiSpoofing,
                            icon: "person.badge.shield.checkmark.fill",
                            iconColor: .green
                        )
                        .onChange(of: appState.config.antiSpoofing) { _, _ in
                            appState.saveConfiguration()
                        }

                        Divider()

                        CleanToggleRow(
                            title: "Auto-Unlock",
                            subtitle: "Enter Mac login password upon match.",
                            isOn: $appState.config.autoUnlock,
                            icon: "key.fill",
                            iconColor: .indigo
                        )
                        .onChange(of: appState.config.autoUnlock) { _, _ in
                            appState.saveConfiguration()
                        }

                        Divider()

                        CleanToggleRow(
                            title: "Unlock Overlay",
                            subtitle: "Show subtle top-screen HUD after unlock.",
                            isOn: $appState.config.unlockNotifications,
                            icon: "rectangle.topthird.inset.filled",
                            iconColor: .teal
                        )
                        .onChange(of: appState.config.unlockNotifications) { _, _ in
                            appState.saveConfiguration()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .liquidGlassCard(cornerRadius: 18, padding: 18)

                    // Right Column: Readiness + Activity Summary
                    VStack(spacing: 18) {
                        // System Readiness
                        VStack(alignment: .leading, spacing: 12) {
                            Text("System Readiness")
                                .font(.system(size: 14, weight: .semibold))

                            readinessRow(
                                title: "Camera",
                                ok: appState.cameraAuthorized,
                                detail: appState.cameraAuthorized ? "Authorized" : "Action Needed"
                            )

                            Divider()

                            readinessRow(
                                title: "Accessibility HID",
                                ok: appState.accessibilityAuthorized,
                                detail: appState.accessibilityAuthorized ? "Authorized" : "Action Needed"
                            )

                            Divider()

                            let keychainOK = appState.keychainPasswordExists && (appState.keychainAccessible || !appState.keychainCheckCompleted)
                            readinessRow(
                                title: "Hardware Keychain",
                                ok: keychainOK,
                                detail: !appState.keychainPasswordExists
                                    ? "Not Configured"
                                    : (appState.keychainCheckCompleted && !appState.keychainAccessible ? "Re-Save Needed" : "Authorized")
                            )

                            if appState.keychainPasswordExists && appState.keychainCheckCompleted && !appState.keychainAccessible {
                                Button("Open Security") {
                                    appState.reloadKeychainCredential()
                                    onOpenSecurity?()
                                }
                                .liquidGlassButton()
                                .controlSize(.small)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .liquidGlassCard(cornerRadius: 18, padding: 18)

                        // Recent Activity
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("Activity")
                                    .font(.system(size: 14, weight: .semibold))
                                Spacer()
                                Button("View Logs") {
                                    onOpenLogs?()
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color.accentColor)
                            }

                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Last Verified")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                    Text(appState.lastAuthName ?? "None yet")
                                        .font(.system(size: 14, weight: .semibold))
                                }

                                Spacer()

                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("Profiles")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                    Text("\(appState.identities.count) enrolled")
                                        .font(.system(size: 14, weight: .semibold))
                                }
                            }

                            if let lastTime = appState.lastScanTime {
                                Divider()
                                HStack {
                                    Text("Last scan \(lastTime.formatted(date: .omitted, time: .shortened))")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    if let scanResult = appState.lastScanResult {
                                        Text(scanResult.rawValue.capitalized)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(scanResult == .success ? Color.green : Color.secondary)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .liquidGlassCard(cornerRadius: 18, padding: 18)
                    }
                    .frame(width: 310)
                }

                Spacer()
            }
            .frame(maxWidth: 920, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func readinessRow(title: String, ok: Bool, detail: String) -> some View {
        HStack {
            Circle()
                .fill(ok ? Color.green : Color.orange)
                .frame(width: 7.5, height: 7.5)
            Text(title)
                .font(.system(size: 13, weight: .medium))
            Spacer()
            Text(detail)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(ok ? Color.secondary : Color.orange)
        }
    }

    private func testScan() {
        isTestingScan = true
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            beaconState = .scanning
            testFeedback = ("Warming up camera...", .info)
        }

        Task {
            let camera = CameraController()
            guard let pixelBuffer = await camera.capturePhotoAsync(
                cameraIndex: appState.config.cameraIndex,
                warmupFrames: 4,
                timeoutSeconds: 4.0
            ) else {
                await MainActor.run {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        testFeedback = ("Camera timed out.", .error)
                        beaconState = .failed
                        isTestingScan = false
                    }
                    scheduleBeaconReset()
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
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                        switch verdict {
                        case .matched(let match):
                            let geo = match.geometryDistance.map { String(format: ", Geometry: %.3f", $0) } ?? ""
                            testFeedback = ("Verified \(match.name) (Feature: \(String(format: "%.3f", match.distance))\(geo))", .success)
                            beaconState = .verified
                        case .noFace:
                            testFeedback = ("No face detected in camera.", .warning)
                            beaconState = .failed
                        case .multipleFaces(let count):
                            testFeedback = ("Multiple faces detected (\(count)). Frame only one person.", .warning)
                            beaconState = .failed
                        case .rejected(let reason):
                            testFeedback = (reason, .warning)
                            beaconState = .failed
                        case .unrecognized(let closest, let dist, let geo):
                            let details = [
                                closest.map { "Closest: \($0)" },
                                dist.map { String(format: "Feature: %.3f", $0) },
                                geo.map { String(format: "Geometry: %.3f", $0) },
                            ].compactMap { $0 }.joined(separator: ", ")
                            testFeedback = (details.isEmpty ? "Face does not match any registered profile." : "Unrecognized face (\(details))", .error)
                            beaconState = .failed
                        }
                        isTestingScan = false
                    }
                    scheduleBeaconReset()
                }
            } catch {
                await MainActor.run {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        testFeedback = ("Verification error: \(error.localizedDescription)", .error)
                        beaconState = .failed
                        isTestingScan = false
                    }
                    scheduleBeaconReset()
                }
            }
        }
    }

    private func scheduleBeaconReset() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
            if !isTestingScan {
                withAnimation(.easeInOut(duration: 0.3)) {
                    beaconState = .idle
                }
            }
        }
    }
}

// MARK: - Structured Security Audit Logs Tab

struct LogsTabView: View {
    enum LogFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case events = "Unlocks"
        case alerts = "Warnings"
        var id: String { rawValue }
    }

    struct LogEntry: Identifiable {
        let id = UUID()
        let timestamp: String
        let level: String
        let message: String
    }

    @State private var entries: [LogEntry] = []
    @State private var filter: LogFilter = .all
    @State private var searchText: String = ""
    @State private var refreshSpin: Double = 0

    private var filteredEntries: [LogEntry] {
        entries.filter { entry in
            let matchesFilter: Bool = {
                switch filter {
                case .all: return true
                case .events: return entry.level == "EVENT"
                case .alerts: return entry.level == "WARN" || entry.level == "ERROR"
                }
            }()
            let matchesSearch = searchText.trimmingCharacters(in: .whitespaces).isEmpty
                || entry.message.localizedCaseInsensitiveContains(searchText)
                || entry.timestamp.localizedCaseInsensitiveContains(searchText)
            return matchesFilter && matchesSearch
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Logs")
                        .font(.system(size: 26, weight: .bold))
                    Text("Recent lock, wake, and biometric verification events.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                HStack(spacing: 8) {
                    Button {
                        clearLogs()
                    } label: {
                        Label("Clear", systemImage: "trash")
                    }
                    .liquidGlassButton()
                    .disabled(entries.isEmpty)

                    Button {
                        withAnimation(.easeInOut(duration: 0.45)) {
                            refreshSpin += 360
                        }
                        loadLogs()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.clockwise")
                                .rotationEffect(.degrees(refreshSpin))
                            Text("Refresh")
                        }
                    }
                    .liquidGlassButton()
                }
            }

            // Filter & Search Bar
            HStack(spacing: 12) {
                Picker("", selection: $filter) {
                    ForEach(LogFilter.allCases) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 240)

                TextField("Filter events...", text: $searchText)
                    .liquidGlassField()
            }

            // Structured Log List
            Group {
                if filteredEntries.isEmpty {
                    ContentUnavailableView(
                        "No Matching Log Entries",
                        systemImage: "doc.text.magnifyingglass",
                        description: Text("Try clearing filters or triggering a lock/wake event.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(filteredEntries.enumerated()), id: \.element.id) { index, entry in
                                if index > 0 {
                                    Divider()
                                }
                                HStack(alignment: .top, spacing: 10) {
                                    Text(entry.timestamp)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 138, alignment: .leading)

                                    Text(entry.level)
                                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(levelColor(entry.level))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(
                                            Capsule()
                                                .fill(levelColor(entry.level).opacity(0.12))
                                        )
                                        .frame(width: 56, alignment: .center)

                                    Text(entry.message)
                                        .font(.system(size: 12))
                                        .foregroundStyle(.primary)
                                        .textSelection(.enabled)

                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, 7)
                                .padding(.horizontal, 4)
                            }
                        }
                    }
                }
            }
            .liquidGlassCard(cornerRadius: 16, padding: 14)
        }
        .frame(maxWidth: 920, alignment: .leading)
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            loadLogs()
        }
    }

    private func levelColor(_ level: String) -> Color {
        switch level {
        case "EVENT": return .green
        case "WARN": return .orange
        case "ERROR": return .red
        default: return .secondary
        }
    }

    private func loadLogs() {
        let url = AppPaths.logFile
        guard let data = try? String(contentsOf: url, encoding: .utf8) else {
            entries = []
            return
        }

        let lines = data.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        entries = lines.suffix(250).reversed().map { parseLine($0) }
    }

    private func clearLogs() {
        try? "".write(to: AppPaths.logFile, atomically: true, encoding: .utf8)
        entries = []
    }

    private func parseLine(_ line: String) -> LogEntry {
        // Expected format: [2026-12-26 20:05:49] [EVENT] Message...
        guard line.hasPrefix("["),
              let firstEnd = line.firstIndex(of: "]") else {
            return LogEntry(timestamp: "", level: "INFO", message: line)
        }

        let ts = String(line[line.index(after: line.startIndex)..<firstEnd])
        let rest = line[line.index(after: firstEnd)...].trimmingCharacters(in: .whitespaces)

        if rest.hasPrefix("["), let secondEnd = rest.firstIndex(of: "]") {
            let level = String(rest[rest.index(after: rest.startIndex)..<secondEnd])
            let msg = String(rest[rest.index(after: secondEnd)...]).trimmingCharacters(in: .whitespaces)
            return LogEntry(timestamp: ts, level: level, message: msg)
        }

        return LogEntry(timestamp: ts, level: "INFO", message: rest)
    }
}
