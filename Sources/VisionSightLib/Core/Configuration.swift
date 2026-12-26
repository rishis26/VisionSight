import Foundation

/// User-configurable settings, persisted as JSON in the app data directory.
///
/// Load the current settings with ``load()`` which returns defaults if no
/// configuration file exists yet. Mutate the struct and call ``save()``
/// to persist changes.
public struct Configuration: Codable {

    /// Index of the camera device to use for face capture (0 = default).
    public var cameraIndex: Int = 0

    /// Face recognition tolerance — lower values are stricter.
    /// 0.50 balances lookalike rejection (via 16-point Geometry Lock) with glasses and dim lighting.
    public var tolerance: Double = 0.50

    /// Whether automatic unlock on face recognition is enabled.
    public var autoUnlock: Bool = true

    /// Show a native macOS Notification Center banner after Face ID unlocks the Mac.
    public var unlockNotifications: Bool = true

    /// Require attention: user must be looking directly into camera with eyes open.
    public var requireAttention: Bool = true

    /// Anti-spoofing protection: rejects printed photos and static phone screens.
    public var antiSpoofing: Bool = true

    /// Minimum seconds to wait between consecutive unlock attempts.
    public var cooldownSeconds: Int = 10

    /// Maximum seconds to scan for a face before timing out.
    public var scanTimeoutSeconds: Int = 6

    /// Camera capture resolution.
    public var resolution: Resolution = .standard

    /// Supported camera capture resolutions.
    public enum Resolution: String, Codable, CaseIterable {
        case standard = "640x480"
        case hd = "1280x720"
    }

    public init(
        cameraIndex: Int = 0,
        tolerance: Double = 0.50,
        autoUnlock: Bool = true,
        unlockNotifications: Bool = true,
        requireAttention: Bool = true,
        antiSpoofing: Bool = true,
        cooldownSeconds: Int = 10,
        scanTimeoutSeconds: Int = 6,
        resolution: Resolution = .standard
    ) {
        self.cameraIndex = cameraIndex
        self.tolerance = tolerance
        self.autoUnlock = autoUnlock
        self.unlockNotifications = unlockNotifications
        self.requireAttention = requireAttention
        self.antiSpoofing = antiSpoofing
        self.cooldownSeconds = cooldownSeconds
        self.scanTimeoutSeconds = scanTimeoutSeconds
        self.resolution = resolution
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.cameraIndex = try container.decodeIfPresent(Int.self, forKey: .cameraIndex) ?? 0
        self.tolerance = try container.decodeIfPresent(Double.self, forKey: .tolerance) ?? 0.50
        self.autoUnlock = try container.decodeIfPresent(Bool.self, forKey: .autoUnlock) ?? true
        self.unlockNotifications = try container.decodeIfPresent(Bool.self, forKey: .unlockNotifications) ?? true
        self.requireAttention = try container.decodeIfPresent(Bool.self, forKey: .requireAttention) ?? true
        self.antiSpoofing = try container.decodeIfPresent(Bool.self, forKey: .antiSpoofing) ?? true
        self.cooldownSeconds = try container.decodeIfPresent(Int.self, forKey: .cooldownSeconds) ?? 10
        self.scanTimeoutSeconds = try container.decodeIfPresent(Int.self, forKey: .scanTimeoutSeconds) ?? 6
        self.resolution = try container.decodeIfPresent(Resolution.self, forKey: .resolution) ?? .standard
    }

    // MARK: - Persistence

    /// Load configuration from disk, or return defaults if no file exists.
    public static func load() -> Configuration {
        let url = AppPaths.configFile
        guard FileManager.default.fileExists(atPath: url.path) else {
            return Configuration()
        }
        do {
            let data = try Data(contentsOf: url)
            let config = try JSONDecoder().decode(Configuration.self, from: data)
            return config
        } catch {
            return Configuration()
        }
    }

    /// Save the current configuration to disk as pretty-printed JSON.
    public func save() throws {
        AppPaths.ensureDirectoriesExist()

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        try data.write(to: AppPaths.configFile, options: .atomic)
    }
}
