import Foundation
import Vision

// MARK: - FacialGeometrySignature

/// Aspect-corrected, scale- & roll-invariant 16-point craniofacial proportion vector
/// normalized by Inter-Eye Distance (IED).
public struct FacialGeometrySignature: Codable, Sendable {
    public let features: [Double]

    public init(features: [Double]) {
        self.features = features
    }

    /// Average multiple landmark samples taken during enrollment for stability.
    public static func average(_ samples: [FacialGeometrySignature]) -> FacialGeometrySignature? {
        guard let first = samples.first, !samples.isEmpty else { return nil }
        let count = first.features.count
        let valid = samples.filter { $0.features.count == count }
        guard !valid.isEmpty else { return nil }

        var averaged = [Double](repeating: 0.0, count: count)
        for sample in valid {
            for i in 0..<count {
                averaged[i] += sample.features[i]
            }
        }
        let divisor = Double(valid.count)
        return FacialGeometrySignature(features: averaged.map { $0 / divisor })
    }

    /// Compare two facial geometry signatures using scale-normalized relative differences.
    /// Rigid central craniofacial ratios (eyes, nose bridge, eye-to-mouth) carry full weight,
    /// while outer contour & brow ratios carry lighter weight to tolerate glasses and expressions.
    public func compare(to other: FacialGeometrySignature) -> (rmsError: Double, maxDelta: Double)? {
        guard features.count == other.features.count, !features.isEmpty else {
            return nil
        }

        // Indices 0..15 match FaceEngine.extractGeometrySignature order:
        // [0]leftEyeW, [1]rightEyeW, [2]leftBrowH, [3]rightBrowH, [4]leftBrowSpan, [5]rightBrowSpan,
        // [6]noseBridge, [7]noseW, [8]eyeToNose, [9]eyeToMouth, [10]noseToMouth,
        // [11]mouthW, [12]mouthToChin, [13]cheekW, [14]jawW, [15]faceH
        let weights: [Double] = [
            1.0, 1.0, 0.45, 0.45, 0.45, 0.45,
            1.0, 1.0, 1.0, 1.0, 0.9,
            0.55, 0.85, 0.50, 0.50, 0.65,
        ]

        var weightedSumSq = 0.0
        var totalWeight = 0.0
        var maxRigidDelta = 0.0

        for i in 0..<features.count {
            let a = features[i]
            let b = other.features[i]
            let denom = max(0.35, (a + b) * 0.5)
            let relDelta = abs(a - b) / denom
            let w = i < weights.count ? weights[i] : 0.7

            weightedSumSq += w * relDelta * relDelta
            totalWeight += w

            if w >= 0.85 && relDelta > maxRigidDelta {
                maxRigidDelta = relDelta
            }
        }

        guard totalWeight > 0 else { return nil }
        let rms = sqrt(weightedSumSq / totalWeight)
        return (rmsError: rms, maxDelta: maxRigidDelta)
    }
}

// MARK: - Identity

/// A registered face identity with stored biometric embedding and craniofacial geometry.
///
/// Each v2 identity stores both a tight roll-aligned `VNFeaturePrintObservation` and a
/// 16-dimensional craniofacial `FacialGeometrySignature` to prevent lookalike spoofing.
public struct Identity: Codable, Identifiable {

    /// Unique identifier for this identity.
    public let id: UUID

    /// Human-readable name (e.g. "John").
    public var name: String

    /// `NSKeyedArchiver`-serialized `VNFeaturePrintObservation`.
    public var featurePrintData: Data

    /// Optional photo file name stored in `AppPaths.facesDir` (e.g. "john.jpg").
    public var photoFileName: String?

    /// Timestamp when this identity was first registered.
    public var registeredAt: Date

    /// Template format version (`nil` or `1` = legacy crop; `2` = tight roll-aligned crop + geometry).
    public var templateVersion: Int?

    /// Scale- and roll-invariant craniofacial geometry signature (`v2`+).
    public var geometrySignature: FacialGeometrySignature?

    /// True when the profile includes the v2 tight crop + craniofacial geometry lock.
    public var isHighSecurityV2: Bool {
        (templateVersion ?? 1) >= 2 && geometrySignature != nil
    }

    // MARK: Initializer

    /// Create a new identity from a live `VNFeaturePrintObservation` and optional geometry signature.
    public init(
        name: String,
        featurePrint: VNFeaturePrintObservation,
        geometrySignature: FacialGeometrySignature? = nil,
        templateVersion: Int = 2,
        photoFileName: String? = nil
    ) throws {
        self.id = UUID()
        self.name = name
        self.featurePrintData = try NSKeyedArchiver.archivedData(
            withRootObject: featurePrint,
            requiringSecureCoding: true
        )
        self.photoFileName = photoFileName
        self.registeredAt = Date()
        self.templateVersion = geometrySignature != nil ? templateVersion : 1
        self.geometrySignature = geometrySignature
    }

    // MARK: Feature-print access

    /// Reconstruct the `VNFeaturePrintObservation` from the stored data.
    public func loadFeaturePrint() -> VNFeaturePrintObservation? {
        try? NSKeyedUnarchiver.unarchivedObject(
            ofClass: VNFeaturePrintObservation.self,
            from: featurePrintData
        )
    }
}

// MARK: - IdentityStore

public enum IdentityStore {

    // MARK: Read

    /// Load all registered identities from disk.
    public static func loadAll() -> [Identity] {
        let url = AppPaths.identitiesFile
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode([Identity].self, from: data)
        } catch {
            Logger.shared.warning("IdentityStore: failed to load identities – \(error.localizedDescription)")
            return []
        }
    }

    // MARK: Write

    /// Save the full list of identities to disk, replacing any existing file.
    public static func saveAll(_ identities: [Identity]) throws {
        let url = AppPaths.identitiesFile
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(identities)
        try data.write(to: url, options: .atomic)
    }

    // MARK: Convenience mutations

    /// Register a new identity by appending it to the store.
    public static func register(_ identity: Identity) throws {
        var all = loadAll()
        all.append(identity)
        try saveAll(all)
    }

    /// Remove the first identity whose name matches (case-insensitive).
    public static func remove(named name: String) throws {
        var all = loadAll()
        all.removeAll { $0.name.lowercased() == name.lowercased() }
        try saveAll(all)
    }
}
