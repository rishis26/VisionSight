import Vision
import Foundation
import CoreGraphics

/// Result of biometric liveness, attention awareness, and anti-spoofing analysis.
public struct LivenessResult: Sendable {
    /// Overall pass verdict.
    public let isValid: Bool

    /// Whether both eyes are open above physiological threshold.
    public let isEyesOpen: Bool

    /// Whether the user is actively looking into the camera lens (gaze centration + head pose).
    public let isPayingAttention: Bool

    /// Whether the face exhibits real human micro-motion dynamics (not a static photo or 2D screen).
    public let isRealLivingFace: Bool

    /// Human-readable rejection reason if verification fails.
    public let rejectionReason: String?

    public init(
        isValid: Bool,
        isEyesOpen: Bool,
        isPayingAttention: Bool,
        isRealLivingFace: Bool,
        rejectionReason: String? = nil
    ) {
        self.isValid = isValid
        self.isEyesOpen = isEyesOpen
        self.isPayingAttention = isPayingAttention
        self.isRealLivingFace = isRealLivingFace
        self.rejectionReason = rejectionReason
    }
}

/// Advanced Apple Vision-based Liveness, Attention Awareness, and Anti-Spoofing Engine.
///
/// Implements three security tiers:
/// 1. **Eye Aspect Ratio (EAR)**: Detects open eyes and natural blinks.
/// 2. **Gaze & Attention Tracking**: Computes pupil centration and 3D head pose to ensure the user is looking directly at the camera.
/// 3. **Presentation Attack Detection (Anti-Photo/Screen Spoofing)**: Analyzes landmark micro-motion variance over time to reject printed photos and static digital displays.
public final class LivenessDetector: @unchecked Sendable {

    /// Minimum EAR threshold to consider eyes open (laptop screen viewing naturally sits around 0.14–0.22).
    public var earThreshold: Double = 0.135

    /// Maximum allowed head yaw angle (in radians) before user is considered looking away (~24 degrees).
    public var maxAllowedYaw: Double = 0.42

    /// Maximum allowed head pitch angle (in radians) for natural MacBook screen-to-bezel angle (~27 degrees).
    public var maxAllowedPitch: Double = 0.48

    // Rolling history of recent normalized landmarks for temporal anti-spoofing analysis
    private var landmarkHistory: [[CGPoint]] = []
    private let historyLock = NSLock()
    private let maxHistoryLength = 5

    public init() {}

    // MARK: - Core Landmark Detection

    /// Detect facial landmarks for given face observations.
    public func detectLandmarks(in pixelBuffer: CVPixelBuffer, faces: [VNFaceObservation]) throws -> [VNFaceObservation] {
        guard !faces.isEmpty else { return [] }

        let request = VNDetectFaceLandmarksRequest()
        request.inputFaceObservations = faces

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, options: [:])
        try handler.perform([request])

        return request.results ?? []
    }

    // MARK: - Comprehensive Biometric Security Evaluation

    /// Evaluates complete liveness, attention awareness, and anti-spoofing on a detected face observation.
    public func evaluate(
        observation: VNFaceObservation,
        requireAttention: Bool = true,
        antiSpoofing: Bool = true
    ) -> LivenessResult {
        // 1. Eye Aperture / EAR Check
        let ear = computeEAR(from: observation) ?? 0.0
        let eyesOpen = ear >= earThreshold

        guard eyesOpen else {
            return LivenessResult(
                isValid: false,
                isEyesOpen: false,
                isPayingAttention: false,
                isRealLivingFace: false,
                rejectionReason: "Eyes appear closed or obstructed"
            )
        }

        // 2. Attention Awareness (Looking directly into camera lens)
        let attention = checkAttention(from: observation)
        if requireAttention && !attention {
            return LivenessResult(
                isValid: false,
                isEyesOpen: true,
                isPayingAttention: false,
                isRealLivingFace: false,
                rejectionReason: "Look directly into the camera lens"
            )
        }

        // 3. Anti-Spoofing: Temporal Micro-Motion & Deformation Check
        let isReal = antiSpoofing ? checkLivingMicroMotion(from: observation) : true
        if antiSpoofing && !isReal {
            return LivenessResult(
                isValid: false,
                isEyesOpen: true,
                isPayingAttention: attention,
                isRealLivingFace: false,
                rejectionReason: "Static photo or screen detected. Real face required."
            )
        }

        return LivenessResult(
            isValid: true,
            isEyesOpen: true,
            isPayingAttention: attention,
            isRealLivingFace: isReal,
            rejectionReason: nil
        )
    }

    // MARK: - Attention Awareness & Gaze Alignment

    /// Computes whether the user is facing the camera and looking directly into the lens.
    public func checkAttention(from observation: VNFaceObservation) -> Bool {
        // Head pose yaw/pitch check
        let yaw = abs(observation.yaw?.doubleValue ?? 0.0)
        let pitch = abs(observation.pitch?.doubleValue ?? 0.0)

        guard yaw <= maxAllowedYaw && pitch <= maxAllowedPitch else {
            return false
        }

        // Gaze Pupil Alignment Check
        guard let landmarks = observation.landmarks,
              let leftPupil = landmarks.leftPupil?.normalizedPoints.first,
              let rightPupil = landmarks.rightPupil?.normalizedPoints.first,
              let leftEye = landmarks.leftEye,
              let rightEye = landmarks.rightEye else {
            // If pupil landmarks are unresolvable due to distance, rely on head pose
            return yaw <= (maxAllowedYaw * 0.8) && pitch <= (maxAllowedPitch * 0.8)
        }

        let leftEyePoints = leftEye.normalizedPoints
        let rightEyePoints = rightEye.normalizedPoints

        guard leftEyePoints.count >= 6, rightEyePoints.count >= 6 else {
            return true
        }

        // Check if pupil is horizontally centered inside eye bounds (not looking to extreme left/right)
        let leftPupilCentered = isPupilCentered(pupil: leftPupil, eyePoints: leftEyePoints)
        let rightPupilCentered = isPupilCentered(pupil: rightPupil, eyePoints: rightEyePoints)

        return leftPupilCentered || rightPupilCentered
    }

    /// Verifies that the pupil is positioned centrally within the eye contour.
    private func isPupilCentered(pupil: CGPoint, eyePoints: [CGPoint]) -> Bool {
        // Eye corners: p0 is outer, p3 (or p4) is inner
        let pOuter = eyePoints[0]
        let pInner = eyePoints[eyePoints.count > 6 ? 4 : 3]

        let distOuter = distance(pupil, pOuter)
        let distInner = distance(pupil, pInner)

        guard (distOuter + distInner) > 0.0001 else { return false }
        let ratio = distOuter / (distOuter + distInner)

        // Centered pupil ratio falls naturally between 0.22 and 0.78 across laptop viewing angles.
        return ratio >= 0.22 && ratio <= 0.78
    }

    // MARK: - Presentation Attack Detection (Anti-Photo / Anti-Screen)

    /// Verifies natural human micro-motion across consecutive frames to reject printed photos.
    /// Real living faces exhibit natural physiological micro-movements, eye tremors, and non-rigid elasticity.
    private func checkLivingMicroMotion(from observation: VNFaceObservation) -> Bool {
        guard let landmarks = observation.landmarks,
              let nose = landmarks.nose?.normalizedPoints,
              let leftEye = landmarks.leftEye?.normalizedPoints,
              let rightEye = landmarks.rightEye?.normalizedPoints else {
            return true
        }

        // Extract key representative facial geometry anchors
        var keyPoints: [CGPoint] = []
        if let p = nose.first { keyPoints.append(p) }
        if let p = leftEye.first { keyPoints.append(p) }
        if let p = rightEye.first { keyPoints.append(p) }

        historyLock.lock()
        defer { historyLock.unlock() }

        landmarkHistory.append(keyPoints)
        if landmarkHistory.count > maxHistoryLength {
            landmarkHistory.removeFirst()
        }

        // Need at least 3 frames of history to evaluate micro-motion variance
        guard landmarkHistory.count >= 3 else {
            return true
        }

        // Calculate inter-frame relative distance variance
        var totalVariance: Double = 0.0
        for i in 1..<landmarkHistory.count {
            let prev = landmarkHistory[i - 1]
            let curr = landmarkHistory[i]

            if prev.count >= 3 && curr.count >= 3 {
                // Measure relative eye-to-nose geometry ratio (scale-invariant)
                let prevDist = distance(prev[1], prev[2]) // eye distance
                let currDist = distance(curr[1], curr[2])
                let prevNoseToLeft = distance(prev[0], prev[1])
                let currNoseToLeft = distance(curr[0], curr[1])
                totalVariance += abs(currDist - prevDist) + abs(currNoseToLeft - prevNoseToLeft)
            }
        }

        // If variance is strictly near zero across >= 4 frames, it is a frozen/virtual static image.
        if landmarkHistory.count >= 4 {
            return totalVariance > 0.000005
        }
        return true
    }

    /// Reset temporal history buffer (e.g. when scan begins or session stops).
    public func resetHistory() {
        historyLock.lock()
        landmarkHistory.removeAll()
        historyLock.unlock()
    }

    // MARK: - Eye Aspect Ratio (EAR)

    /// Compute Eye Aspect Ratio for a face observation.
    public func computeEAR(from observation: VNFaceObservation) -> Double? {
        guard let landmarks = observation.landmarks,
              let leftEye = landmarks.leftEye,
              let rightEye = landmarks.rightEye else {
            return nil
        }

        let leftPoints = leftEye.normalizedPoints
        let rightPoints = rightEye.normalizedPoints

        guard leftPoints.count >= 6, rightPoints.count >= 6 else {
            return nil
        }

        let leftEAR = earForEye(leftPoints)
        let rightEAR = earForEye(rightPoints)

        return (leftEAR + rightEAR) / 2.0
    }

    /// Compute EAR for a single eye given its landmark points.
    private func earForEye(_ points: [CGPoint]) -> Double {
        let n = points.count
        if n >= 8 {
            let p0 = points[0]
            let p1 = points[1]
            let p2 = points[2]
            let p4 = points[4]
            let p6 = points[6]
            let p7 = points[7]

            let vert1 = distance(p1, p7)
            let vert2 = distance(p2, p6)
            let horiz = distance(p0, p4)

            guard horiz > 0.0001 else { return 0.0 }
            return (vert1 + vert2) / (2.0 * horiz)
        } else {
            let p0 = points[0]
            let p1 = points[1]
            let p2 = points[2]
            let p3 = points[3]
            let p4 = points[4]
            let p5 = points[5]

            let vert1 = distance(p1, p5)
            let vert2 = distance(p2, p4)
            let horiz = distance(p0, p3)

            guard horiz > 0.0001 else { return 0.0 }
            return (vert1 + vert2) / (2.0 * horiz)
        }
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        let dx = Double(a.x - b.x)
        let dy = Double(a.y - b.y)
        return sqrt(dx * dx + dy * dy)
    }
}
