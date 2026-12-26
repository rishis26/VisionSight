import Vision
import CoreImage
import CoreGraphics
import Foundation

// MARK: - FaceEngine

/// Dual-factor face detection and biometric recognition engine built on Apple's Vision framework.
///
/// Combines:
/// 1. Tight, roll-aligned inner-face embeddings (`VNGenerateImageFeaturePrintRequest`) without
///    background/hair/clothing contamination.
/// 2. A 16-dimensional craniofacial geometric proportion signature (`FacialGeometrySignature`)
///    derived from `VNFaceLandmarks2D` to reject lookalike individuals.
public final class FaceEngine {

    // MARK: Result types

    /// Detection result for a single frame.
    public struct DetectionResult {
        /// Detected face bounding boxes.
        public let faces: [VNFaceObservation]
        /// Feature-print embeddings, one per successfully encoded face.
        public let featurePrints: [VNFeaturePrintObservation]
    }

    /// Match result when comparing a live face against stored identities.
    public struct MatchResult {
        /// The matched identity's name.
        public let name: String
        /// The computed Vision feature-print distance (lower is closer).
        public let distance: Float
        /// The craniofacial geometry RMS difference (lower is closer), if v2 geometry was verified.
        public let geometryDistance: Double?
        /// The full matched identity record.
        public let identity: Identity
    }

    /// Outcome of evaluating a live camera frame through liveness, geometry, and feature matching.
    public enum FrameVerificationResult {
        case matched(MatchResult)
        case noFace
        case multipleFaces(Int)
        case rejected(reason: String)
        case unrecognized(closestName: String?, featureDistance: Float?, geometryRMS: Double?)
    }

    public enum EnrollmentError: LocalizedError {
        case noFace
        case multipleFaces(Int)
        case securityRejected(String)
        case headNotCentered
        case featureExtractionFailed

        public var errorDescription: String? {
            switch self {
            case .noFace:
                return "No face detected. Center your face and look at the camera."
            case .multipleFaces(let count):
                return "Multiple faces detected (\(count)). Frame only one person."
            case .securityRejected(let reason):
                return reason
            case .headNotCentered:
                return "Look straight into the camera during enrollment."
            case .featureExtractionFailed:
                return "Could not extract facial geometry and biometric template."
            }
        }
    }

    public init() {}

    // MARK: - Private helpers

    /// Shared `CIContext` for pixel-buffer → `CGImage` conversion.
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Legacy v1 padding factor (kept only for backward compatibility with legacy templates).
    private let legacyFacePaddingFactor: CGFloat = 0.20

    /// In-memory cache of unarchived feature prints to avoid per-frame NSKeyedUnarchiver overhead.
    private let cacheLock = NSLock()
    private var featurePrintCache: [UUID: (dataCount: Int, observation: VNFeaturePrintObservation)] = [:]

    private func storedFeaturePrint(for identity: Identity) -> VNFeaturePrintObservation? {
        let count = identity.featurePrintData.count
        cacheLock.lock()
        if let entry = featurePrintCache[identity.id], entry.dataCount == count {
            cacheLock.unlock()
            return entry.observation
        }
        cacheLock.unlock()

        guard let loaded = identity.loadFeaturePrint() else { return nil }
        cacheLock.lock()
        featurePrintCache[identity.id] = (dataCount: count, observation: loaded)
        cacheLock.unlock()
        return loaded
    }

    // MARK: - Detection

    /// Detect all faces in a pixel buffer.
    public func detectFaces(in pixelBuffer: CVPixelBuffer) throws -> [VNFaceObservation] {
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, options: [:])
        try handler.perform([request])
        return request.results ?? []
    }

    // MARK: - Feature-print & Geometry Generation

    /// Generate a v2 tight, roll-aligned inner-face feature print (no background leakage).
    public func generateAlignedFeaturePrint(
        from pixelBuffer: CVPixelBuffer,
        face: VNFaceObservation
    ) throws -> VNFeaturePrintObservation? {
        let prepared = prepareImageForAnalysis(from: pixelBuffer)
        return try generateAlignedFeaturePrint(from: prepared.ciImage, face: face)
    }

    /// Generate a v2 tight, roll-aligned inner-face feature print from a prepared `CIImage`.
    public func generateAlignedFeaturePrint(
        from baseCI: CIImage,
        face: VNFaceObservation
    ) throws -> VNFeaturePrintObservation? {
        guard let faceImage = cropAlignedFace(from: baseCI, face: face) else {
            return nil
        }
        return try runFeaturePrintRequest(on: faceImage)
    }

    /// Generate a feature-print embedding for a single detected face.
    /// Uses tight v2 aligned crop by default; set `legacyCrop: true` only when matching legacy v1 profiles.
    public func generateFeaturePrint(
        from pixelBuffer: CVPixelBuffer,
        face: VNFaceObservation,
        legacyCrop: Bool = false
    ) throws -> VNFeaturePrintObservation? {
        if !legacyCrop {
            return try generateAlignedFeaturePrint(from: pixelBuffer, face: face)
        }
        guard let cgImage = cgImage(from: pixelBuffer) else { return nil }
        let cropped = cropFace(from: cgImage, boundingBox: face.boundingBox, padding: legacyFacePaddingFactor)
        guard let faceImage = cropped else { return nil }
        return try runFeaturePrintRequest(on: faceImage)
    }

    /// Generate a feature-print embedding from an arbitrary `CGImage`.
    public func generateFeaturePrint(from image: CGImage) throws -> VNFeaturePrintObservation? {
        let detectRequest = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([detectRequest])

        guard let firstFace = detectRequest.results?.first else { return nil }
        let cropped = cropFace(from: image, boundingBox: firstFace.boundingBox, padding: 0.02)
        guard let faceImage = cropped else { return nil }
        return try runFeaturePrintRequest(on: faceImage)
    }

    /// Extract a scale-, aspect-, and roll-invariant 16-point craniofacial proportion signature
    /// from a landmarked `VNFaceObservation`.
    public func extractGeometrySignature(
        from observation: VNFaceObservation,
        imageSize: CGSize
    ) -> FacialGeometrySignature? {
        guard let landmarks = observation.landmarks,
              let leftEye = landmarks.leftEye,
              let rightEye = landmarks.rightEye,
              let nose = landmarks.nose,
              let noseCrest = landmarks.noseCrest,
              let outerLips = landmarks.outerLips,
              let faceContour = landmarks.faceContour else {
            return nil
        }

        let leftEyePts = leftEye.pointsInImage(imageSize: imageSize)
        let rightEyePts = rightEye.pointsInImage(imageSize: imageSize)
        let nosePts = nose.pointsInImage(imageSize: imageSize)
        let noseCrestPts = noseCrest.pointsInImage(imageSize: imageSize)
        let lipPts = outerLips.pointsInImage(imageSize: imageSize)
        let contourPts = faceContour.pointsInImage(imageSize: imageSize)

        guard leftEyePts.count >= 4,
              rightEyePts.count >= 4,
              !nosePts.isEmpty,
              noseCrestPts.count >= 2,
              lipPts.count >= 4,
              contourPts.count >= 7 else {
            return nil
        }

        // Prefer pupil centers when available; fall back to eye contour centroids.
        let leftPupilCenter = landmarks.leftPupil?
            .pointsInImage(imageSize: imageSize).first ?? centroid(of: leftEyePts)
        let rightPupilCenter = landmarks.rightPupil?
            .pointsInImage(imageSize: imageSize).first ?? centroid(of: rightEyePts)

        let dx = rightPupilCenter.x - leftPupilCenter.x
        let dy = rightPupilCenter.y - leftPupilCenter.y
        let ied = hypot(dx, dy)
        guard ied > 12.0 else { return nil }

        // Local eye-aligned unit axis (u along eye line, v perpendicular).
        let ux = dx / ied
        let uy = dy / ied
        let eyeMid = CGPoint(
            x: (leftPupilCenter.x + rightPupilCenter.x) / 2.0,
            y: (leftPupilCenter.y + rightPupilCenter.y) / 2.0
        )

        let leftBrowPts = landmarks.leftEyebrow?.pointsInImage(imageSize: imageSize) ?? []
        let rightBrowPts = landmarks.rightEyebrow?.pointsInImage(imageSize: imageSize) ?? []

        let leftEyeWidth = spanAlongAxis(leftEyePts, ux: ux, uy: uy) / ied
        let rightEyeWidth = spanAlongAxis(rightEyePts, ux: ux, uy: uy) / ied
        let leftBrowHeight = leftBrowPts.isEmpty ? 0.30 : (pointDistance(centroid(of: leftBrowPts), leftPupilCenter) / ied)
        let rightBrowHeight = rightBrowPts.isEmpty ? 0.30 : (pointDistance(centroid(of: rightBrowPts), rightPupilCenter) / ied)
        let leftBrowSpan = leftBrowPts.isEmpty ? 0.55 : (spanAlongAxis(leftBrowPts, ux: ux, uy: uy) / ied)
        let rightBrowSpan = rightBrowPts.isEmpty ? 0.55 : (spanAlongAxis(rightBrowPts, ux: ux, uy: uy) / ied)

        let noseTop = noseCrestPts.first!
        let noseTip = noseCrestPts.last!
        let noseBridgeLength = pointDistance(noseTop, noseTip) / ied
        let noseWidth = spanAlongAxis(nosePts, ux: ux, uy: uy) / ied
        let eyeToNoseTip = pointDistance(eyeMid, noseTip) / ied

        let mouthCenter = centroid(of: lipPts)
        let eyeToMouthCenter = pointDistance(eyeMid, mouthCenter) / ied
        let noseToMouth = pointDistance(noseTip, mouthCenter) / ied
        let mouthWidth = spanAlongAxis(lipPts, ux: ux, uy: uy) / ied

        // Chin apex = contour point furthest from eye midpoint along downward axis.
        let chinPoint = contourPts.max { a, b in
            pointDistance(eyeMid, a) < pointDistance(eyeMid, b)
        } ?? contourPts[contourPts.count / 2]

        let mouthToChin = pointDistance(mouthCenter, chinPoint) / ied
        let faceHeight = pointDistance(eyeMid, chinPoint) / ied

        // Cheekbone span (upper contour pair) & lower jaw span (mid-lower contour pair).
        let nC = contourPts.count
        let cheekWidth = pointDistance(contourPts[1], contourPts[nC - 2]) / ied
        let jawIdx = max(2, nC / 4)
        let jawWidth = pointDistance(contourPts[jawIdx], contourPts[nC - 1 - jawIdx]) / ied

        let vector: [Double] = [
            leftEyeWidth,
            rightEyeWidth,
            leftBrowHeight,
            rightBrowHeight,
            leftBrowSpan,
            rightBrowSpan,
            noseBridgeLength,
            noseWidth,
            eyeToNoseTip,
            eyeToMouthCenter,
            noseToMouth,
            mouthWidth,
            mouthToChin,
            cheekWidth,
            jawWidth,
            faceHeight,
        ]

        return FacialGeometrySignature(features: vector)
    }

    // MARK: - Dual-Factor Biometric Matching

    /// Match a live face (both feature print and craniofacial geometry) against stored identities.
    ///
    /// - Parameters:
    ///   - featurePrint: Tight v2 feature print from `generateAlignedFeaturePrint`.
    ///   - legacyFeaturePrint: Optional legacy v1 feature print if matching older profiles.
    ///   - geometry: Live 16-point craniofacial geometry signature.
    ///   - identities: Stored identities.
    ///   - tolerance: User-configured strictness threshold.
    public func match(
        featurePrint: VNFeaturePrintObservation,
        legacyFeaturePrint: VNFeaturePrintObservation? = nil,
        geometry: FacialGeometrySignature? = nil,
        against identities: [Identity],
        tolerance: Float
    ) -> MatchResult? {
        var bestResult: MatchResult?

        // Relative craniofacial geometry tolerances derived from user strictness slider.
        // At default 0.50: allows ~9.5% weighted relative RMS (accommodating glasses & laptop pitch)
        // while blocking distinct lookalike nose/eye/mouth proportions.
        let strictFactor = Double(max(0.32, min(0.66, tolerance)))
        let maxGeometryRMS = 0.068 + ((strictFactor - 0.34) * 0.17)   // ~0.078 at 0.40, ~0.095 at 0.50, ~0.112 at 0.60
        let maxRigidDelta = maxGeometryRMS * 2.25                   // caps worst rigid-feature mismatch (~21% at 0.50)

        for identity in identities {
            guard let stored = storedFeaturePrint(for: identity) else { continue }

            if identity.isHighSecurityV2, let storedGeo = identity.geometrySignature {
                // Dual-factor v2 verification: requires BOTH feature print AND geometry match.
                guard let liveGeo = geometry,
                      let geoComparison = liveGeo.compare(to: storedGeo) else {
                    continue
                }

                guard geoComparison.rmsError <= maxGeometryRMS,
                      geoComparison.maxDelta <= maxRigidDelta else {
                    continue
                }

                var distance: Float = 0
                do {
                    try featurePrint.computeDistance(&distance, to: stored)
                } catch {
                    continue
                }

                if distance < tolerance {
                    if bestResult == nil || distance < bestResult!.distance {
                        bestResult = MatchResult(
                            name: identity.name,
                            distance: distance,
                            geometryDistance: geoComparison.rmsError,
                            identity: identity
                        )
                    }
                }
            } else {
                // Legacy v1 fallback: cap tolerance strictly to reduce false positives.
                let probe = legacyFeaturePrint ?? featurePrint
                var distance: Float = 0
                do {
                    try probe.computeDistance(&distance, to: stored)
                } catch {
                    continue
                }

                let legacyCap = min(tolerance, 0.42)
                if distance < legacyCap {
                    if bestResult == nil || distance < bestResult!.distance {
                        bestResult = MatchResult(
                            name: identity.name,
                            distance: distance,
                            geometryDistance: nil,
                            identity: identity
                        )
                    }
                }
            }
        }

        return bestResult
    }

    // MARK: - Unified Verification & Enrollment

    /// Evaluates a single camera frame through detection, liveness/attention, craniofacial geometry,
    /// and dual-factor biometric matching.
    public func verifyFrame(
        pixelBuffer: CVPixelBuffer,
        liveness: LivenessDetector,
        identities: [Identity],
        tolerance: Float,
        requireAttention: Bool,
        antiSpoofing: Bool,
        allowMultipleFaces: Bool = true
    ) throws -> FrameVerificationResult {
        // Adaptive low-light enhancement + single-pass face/landmark detection
        let prepared = prepareImageForAnalysis(from: pixelBuffer)
        let landmarkRequest = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(ciImage: prepared.ciImage, options: [:])
        try handler.perform([landmarkRequest])
        let landmarked = landmarkRequest.results ?? []

        guard !landmarked.isEmpty else {
            return .noFace
        }
        if !allowMultipleFaces && landmarked.count > 1 {
            return .multipleFaces(landmarked.count)
        }

        let imageSize = prepared.imageSize
        let hasLegacyProfiles = identities.contains { !$0.isHighSecurityV2 }
        let effectiveTolerance: Float = prepared.isLowLight ? min(0.58, tolerance + 0.05) : tolerance

        var lastRejection: String?
        var closestName: String?
        var closestFeatureDist: Float = .infinity
        var closestGeoRMS: Double?

        for checked in landmarked {
            let eval = liveness.evaluate(
                observation: checked,
                requireAttention: requireAttention,
                antiSpoofing: antiSpoofing
            )
            guard eval.isValid else {
                lastRejection = eval.rejectionReason
                continue
            }

            // Enforce reasonable frontal pose limit for geometric accuracy without rejecting MacBook screen angle.
            let yaw = abs(checked.yaw?.doubleValue ?? 0.0)
            let pitch = abs(checked.pitch?.doubleValue ?? 0.0)
            guard yaw <= 0.42 && pitch <= 0.48 else {
                lastRejection = "Face the camera straight-on"
                continue
            }

            guard let fp = try generateAlignedFeaturePrint(from: prepared.ciImage, face: checked) else {
                continue
            }
            let legacyFP: VNFeaturePrintObservation?
            if hasLegacyProfiles, let enhancedCG = ciContext.createCGImage(prepared.ciImage, from: prepared.ciImage.extent),
               let croppedLegacy = cropFace(from: enhancedCG, boundingBox: checked.boundingBox, padding: legacyFacePaddingFactor) {
                legacyFP = try? runFeaturePrintRequest(on: croppedLegacy)
            } else {
                legacyFP = nil
            }
            let geometry = extractGeometrySignature(from: checked, imageSize: imageSize)

            if let match = match(
                featurePrint: fp,
                legacyFeaturePrint: legacyFP,
                geometry: geometry,
                against: identities,
                tolerance: effectiveTolerance
            ) {
                return .matched(match)
            }

            // Track closest candidate for diagnostics.
            for id in identities {
                guard let stored = storedFeaturePrint(for: id) else { continue }
                let probe = id.isHighSecurityV2 ? fp : (legacyFP ?? fp)
                var dist: Float = 0
                if (try? probe.computeDistance(&dist, to: stored)) != nil, dist < closestFeatureDist {
                    closestFeatureDist = dist
                    closestName = id.name
                    if let g = geometry, let sg = id.geometrySignature {
                        closestGeoRMS = g.compare(to: sg)?.rmsError
                    } else {
                        closestGeoRMS = nil
                    }
                }
            }
        }

        if let reason = lastRejection, closestName == nil {
            return .rejected(reason: reason)
        }
        return .unrecognized(
            closestName: closestName,
            featureDistance: closestFeatureDist < .infinity ? closestFeatureDist : nil,
            geometryRMS: closestGeoRMS
        )
    }

    /// Creates a high-security v2 Identity by averaging craniofacial geometry across sample frames
    /// and extracting a tight roll-aligned inner-face feature print.
    public func enrollIdentity(
        name: String,
        sampleBuffers: [CVPixelBuffer],
        liveness: LivenessDetector,
        requireAttention: Bool,
        antiSpoofing: Bool
    ) throws -> Identity {
        var collectedGeometries: [FacialGeometrySignature] = []
        var bestFeaturePrint: VNFeaturePrintObservation?
        var bestFrontality: Double = .infinity
        var sawMultipleFaces = 0
        var lastRejection: String?
        var sawTiltedHead = false

        for buffer in sampleBuffers {
            let prepared = prepareImageForAnalysis(from: buffer)
            let landmarkRequest = VNDetectFaceLandmarksRequest()
            let handler = VNImageRequestHandler(ciImage: prepared.ciImage, options: [:])
            try handler.perform([landmarkRequest])
            let faces = landmarkRequest.results ?? []
            guard !faces.isEmpty else { continue }
            if faces.count > 1 {
                sawMultipleFaces = faces.count
                continue
            }

            let checked = faces[0]
            let eval = liveness.evaluate(
                observation: checked,
                requireAttention: requireAttention,
                antiSpoofing: antiSpoofing
            )
            guard eval.isValid else {
                lastRejection = eval.rejectionReason
                continue
            }

            let yaw = abs(checked.yaw?.doubleValue ?? 0.0)
            let pitch = abs(checked.pitch?.doubleValue ?? 0.0)
            guard yaw <= 0.22 && pitch <= 0.22 else {
                sawTiltedHead = true
                continue
            }

            guard let geo = extractGeometrySignature(from: checked, imageSize: prepared.imageSize),
                  let fp = try generateAlignedFeaturePrint(from: prepared.ciImage, face: checked) else {
                continue
            }

            collectedGeometries.append(geo)
            let score = yaw + pitch
            if bestFeaturePrint == nil || score < bestFrontality {
                bestFrontality = score
                bestFeaturePrint = fp
            }
        }

        if let fp = bestFeaturePrint,
           let averagedGeo = FacialGeometrySignature.average(collectedGeometries) {
            return try Identity(
                name: name,
                featurePrint: fp,
                geometrySignature: averagedGeo,
                templateVersion: 2
            )
        }

        if sawMultipleFaces > 1 {
            throw EnrollmentError.multipleFaces(sawMultipleFaces)
        }
        if let reason = lastRejection {
            throw EnrollmentError.securityRejected(reason)
        }
        if sawTiltedHead {
            throw EnrollmentError.headNotCentered
        }
        if bestFeaturePrint == nil && collectedGeometries.isEmpty {
            throw EnrollmentError.noFace
        }
        throw EnrollmentError.featureExtractionFailed
    }

    // MARK: - Full pipeline

    /// Detect faces and generate feature prints in one call.
    func detectAndEncode(in pixelBuffer: CVPixelBuffer) throws -> DetectionResult {
        let faces = try detectFaces(in: pixelBuffer)
        var prints: [VNFeaturePrintObservation] = []

        for face in faces {
            if let fp = try generateAlignedFeaturePrint(from: pixelBuffer, face: face) {
                prints.append(fp)
            }
        }

        return DetectionResult(faces: faces, featurePrints: prints)
    }

    // MARK: - Low-Light Adaptive Pipeline & Helpers

    private func prepareImageForAnalysis(from pixelBuffer: CVPixelBuffer) -> (ciImage: CIImage, imageSize: CGSize, isLowLight: Bool) {
        let size = CGSize(
            width: CVPixelBufferGetWidth(pixelBuffer),
            height: CVPixelBufferGetHeight(pixelBuffer)
        )
        let rawCI = CIImage(cvPixelBuffer: pixelBuffer)
        let luma = measureCenterLuma(from: pixelBuffer)

        guard luma < 0.24 else {
            return (rawCI, size, false)
        }

        // Lift dark/screen-lit frames via GPU CoreImage without blowing out highlights.
        let evBoost = min(2.0, max(0.45, (0.28 - luma) * 7.2))
        var enhanced = rawCI
            .applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: evBoost])
            .applyingFilter("CIHighlightShadowAdjust", parameters: [
                "inputShadowAmount": 0.55,
                "inputHighlightAmount": 0.88,
            ])
            .applyingFilter("CIColorControls", parameters: [
                kCIInputContrastKey: 1.08,
                kCIInputBrightnessKey: 0.02,
                kCIInputSaturationKey: 0.92,
            ])

        if luma < 0.12 {
            enhanced = enhanced.applyingFilter("CINoiseReduction", parameters: [
                "inputNoiseLevel": 0.02,
                "inputSharpness": 0.45,
            ])
        }

        return (enhanced.cropped(to: rawCI.extent), size, true)
    }

    private func measureCenterLuma(from pixelBuffer: CVPixelBuffer) -> Double {
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        guard width > 0, height > 0,
              CVPixelBufferGetPixelFormatType(pixelBuffer) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly) == kCVReturnSuccess else {
            return 0.5
        }
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return 0.5 }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let ptr = base.assumingMemoryBound(to: UInt8.self)

        let xStart = width / 5
        let xEnd = (width * 4) / 5
        let yStart = height / 5
        let yEnd = (height * 4) / 5
        let xStep = max(1, (xEnd - xStart) / 12)
        let yStep = max(1, (yEnd - yStart) / 12)

        var totalLuma = 0.0
        var count = 0
        var y = yStart
        while y < yEnd {
            let rowOffset = y * bytesPerRow
            var x = xStart
            while x < xEnd {
                let offset = rowOffset + x * 4
                let b = Double(ptr[offset])
                let g = Double(ptr[offset + 1])
                let r = Double(ptr[offset + 2])
                totalLuma += (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0
                count += 1
                x += xStep
            }
            y += yStep
        }

        return count > 0 ? (totalLuma / Double(count)) : 0.5
    }

    private func cgImage(from pixelBuffer: CVPixelBuffer) -> CGImage? {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        return ciContext.createCGImage(ciImage, from: ciImage.extent)
    }

    /// Crop tightly to the inner face region and compensate for in-plane head roll.
    private func cropAlignedFace(from baseCI: CIImage, face: VNFaceObservation) -> CGImage? {
        let extent = baseCI.extent
        let imgW = extent.width
        let imgH = extent.height

        // Vision boundingBox uses bottom-left origin matching CIImage coordinates.
        let box = face.boundingBox
        let faceRect = CGRect(
            x: box.origin.x * imgW,
            y: box.origin.y * imgH,
            width: box.width * imgW,
            height: box.height * imgH
        )

        // Tight inner face crop: 4% margin preserves eye/glasses edges while excluding background walls.
        let padX = faceRect.width * 0.04
        let padTop = faceRect.height * 0.08
        let padBottom = faceRect.height * 0.04
        let tightRect = CGRect(
            x: faceRect.minX - padX,
            y: faceRect.minY - padBottom,
            width: faceRect.width + 2 * padX,
            height: faceRect.height + padTop + padBottom
        )
        .intersection(extent)

        guard !tightRect.isEmpty, tightRect.width > 20, tightRect.height > 20 else {
            return nil
        }

        // Deskew by -roll around the center of the face crop.
        var workingCI = baseCI
        if let roll = face.roll?.doubleValue, abs(roll) > 0.01 {
            let cx = tightRect.midX
            let cy = tightRect.midY
            let transform = CGAffineTransform(translationX: cx, y: cy)
                .rotated(by: CGFloat(-roll))
                .translatedBy(x: -cx, y: -cy)
            workingCI = baseCI.transformed(by: transform)
        }

        let croppedCI = workingCI.cropped(to: tightRect)
        // Downscale oversized crops only; avoid upscaling small webcam crops so details stay sharp.
        if tightRect.width > 320.0 {
            let scale = 320.0 / tightRect.width
            let normalizedCI = croppedCI.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            return ciContext.createCGImage(normalizedCI, from: normalizedCI.extent)
        }
        return ciContext.createCGImage(croppedCI, from: croppedCI.extent)
    }

    private func cropFace(from image: CGImage, boundingBox: CGRect, padding: CGFloat) -> CGImage? {
        let imgW = CGFloat(image.width)
        let imgH = CGFloat(image.height)

        let x = boundingBox.origin.x * imgW
        let y = (1.0 - boundingBox.origin.y - boundingBox.height) * imgH
        let w = boundingBox.width * imgW
        let h = boundingBox.height * imgH

        let padX = w * padding
        let padY = h * padding
        var rect = CGRect(
            x: x - padX,
            y: y - padY,
            width: w + 2 * padX,
            height: h + 2 * padY
        )

        rect = rect.intersection(CGRect(x: 0, y: 0, width: imgW, height: imgH))

        guard !rect.isEmpty, rect.width > 1, rect.height > 1 else { return nil }
        return image.cropping(to: rect)
    }

    private func runFeaturePrintRequest(on image: CGImage) throws -> VNFeaturePrintObservation? {
        let request = VNGenerateImageFeaturePrintRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])
        return request.results?.first as? VNFeaturePrintObservation
    }

    private func centroid(of points: [CGPoint]) -> CGPoint {
        guard !points.isEmpty else { return .zero }
        var sx: CGFloat = 0
        var sy: CGFloat = 0
        for p in points {
            sx += p.x
            sy += p.y
        }
        return CGPoint(x: sx / CGFloat(points.count), y: sy / CGFloat(points.count))
    }

    private func pointDistance(_ a: CGPoint, _ b: CGPoint) -> Double {
        hypot(Double(a.x - b.x), Double(a.y - b.y))
    }

    private func spanAlongAxis(_ points: [CGPoint], ux: CGFloat, uy: CGFloat) -> Double {
        guard !points.isEmpty else { return 0 }
        var minProj = CGFloat.greatestFiniteMagnitude
        var maxProj = -CGFloat.greatestFiniteMagnitude
        for p in points {
            let proj = p.x * ux + p.y * uy
            if proj < minProj { minProj = proj }
            if proj > maxProj { maxProj = proj }
        }
        return Double(max(0, maxProj - minProj))
    }
}
