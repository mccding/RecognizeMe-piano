// SPDX-License-Identifier: GPL-3.0-only
//
//  EnrollmentSession.swift
//  RecognizeMe
//
//  Enrollment session orchestrator bridging capture, FacePrint extraction, and Adjudication Vault:
//    - Lifecycle: `start()` -> `collect(bucket:sample:)` -> `finish()` / `cancel()`
//    - Aligns each captured face crop via `FaceAligner`, runs `FacePrintModelProvider`,
//      verifies cross-crop consistency, and submits per-bucket `EnrollmentFeatureSample`s
//      to `UnlockAdjudicator` for encrypted template aggregation.
//    - Conforms to `FaceEnrollmentSampleConsumer` so `FaceCaptureEngine` hands off each
//      completed in-memory `EnrollmentSampleBatch` directly to template generation without
//      writing raw face images to disk.
//

import CoreGraphics
import Foundation
import os
import Synchronization

/// Enrollment completion metadata.
nonisolated struct EnrollmentInfo: Equatable, Sendable {
    let id: UUID
    let totalSamplesAggregated: Int
    let bucketCounts: [FacePoseDirection: Int]
    let usedFewerAngles: Bool
    let providerID: String
}

/// Outcome of an enrollment session.
nonisolated enum EnrollmentSessionResult: Equatable, Sendable {
    case success(EnrollmentInfo)
    case failure
    case atCapacityFailure
    case precheckFailure
    case cropFailure
    case cropSimilarityFailure

    var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }
}

/// Session-level enrollment orchestrator bridging Capture -> Model Provider -> Adjudication Vault.
nonisolated final class EnrollmentSession: FaceEnrollmentSampleConsumer, Sendable {
    private static let logger = Logger(subsystem: "ryo.RecognizeMe", category: "EnrollmentPipeline")

    private struct SessionState: Sendable {
        var activeUserID: UUID?
        var activeFaceRole: EnrolledFaceRole = .primary
        var isStarted = false
        var isCancelled = false
        var collectedSamples: [EnrollmentFeatureSample] = []
    }

    private let provider: any FacePrintModelProvider
    private let adjudicator: any UnlockAdjudicating
    private let aligner: FaceAligner
    private let maxEnrolledUsers: Int
    /// Minimum center-vs-crop self-similarity sanity gate during enrollment (rejects mixed-person batches).
    private let minIntraBatchConsistency: Float

    private let state = Mutex<SessionState>(SessionState())

    init(
        provider: any FacePrintModelProvider,
        adjudicator: any UnlockAdjudicating,
        aligner: FaceAligner = FaceAligner(),
        maxEnrolledUsers: Int = RecognizeMeSharedPaths.maxEnrolledFaces,
        minIntraBatchConsistency: Float = 0.40
    ) {
        self.provider = provider
        self.adjudicator = adjudicator
        self.aligner = aligner
        self.maxEnrolledUsers = maxEnrolledUsers
        self.minIntraBatchConsistency = minIntraBatchConsistency
    }

    // MARK: - Session API (`start / collect(bucket:) / finish / cancel`)

    func start(userID: UUID = UUID(), faceRole: EnrolledFaceRole = .primary) async -> EnrollmentSessionResult? {
        guard provider.isAvailable else {
            return .precheckFailure
        }
        let existingUsers = await adjudicator.enrolledUserIDs()
        if !existingUsers.contains(userID) && existingUsers.count >= maxEnrolledUsers {
            return .atCapacityFailure
        }

        state.withLock { s in
            s.activeUserID = userID
            s.activeFaceRole = faceRole
            s.isStarted = true
            s.isCancelled = false
            s.collectedSamples.removeAll()
        }
        return nil
    }

    /// Extracts a 512-dim L2-normalized FacePrint from `sample` and buffers it for `bucket`.
    @discardableResult
    func collect(bucket: FacePoseDirection, sample: FaceCropSample) -> Bool {
        let active = state.withLock { $0.isStarted && !$0.isCancelled }
        guard active else { return false }

        guard let aligned = aligner.alignAndExtractGrayscale(
            from: sample.image,
            targetSideLength: provider.inputSideLength,
            precomputedFivePoints: sample.fivePoints
        ) else {
            return false
        }

        guard let output = try? provider.extractFacePrint(from: aligned) else {
            return false
        }

        let feature = EnrollmentFeatureSample(
            direction: bucket,
            embedding: output.embedding,
            rawQualityScore: output.confidence,
            captureQuality: sample.metadata.captureQuality,
            detectionConfidence: sample.metadata.detectionConfidence
        )

        state.withLock { s in
            if s.isStarted && !s.isCancelled {
                s.collectedSamples.append(feature)
            }
        }
        return true
    }

    /// Aggregates collected per-bucket embeddings inside `UnlockAdjudicator` and persists the
    /// encrypted template strictly inside the Adjudication Vault.
    func finish(usedFewerAngles: Bool = false) async -> EnrollmentSessionResult {
        let (userID, faceRole, started, cancelled, samples) = state.withLock { s -> (UUID?, EnrolledFaceRole, Bool, Bool, [EnrollmentFeatureSample]) in
            let snapshot = (s.activeUserID, s.activeFaceRole, s.isStarted, s.isCancelled, s.collectedSamples)
            s.isStarted = false
            s.collectedSamples.removeAll()
            return snapshot
        }

        guard started, !cancelled, let uid = userID else {
            Self.logger.error("EnrollmentSession.finish rejected: started=\(started, privacy: .public) cancelled=\(cancelled, privacy: .public) hasUID=\(userID != nil, privacy: .public).")
            return .failure
        }
        guard !samples.isEmpty else {
            Self.logger.error("EnrollmentSession.finish rejected: zero extracted feature samples.")
            return .cropFailure
        }

        // Intra-batch similarity consistency check:
        // compares non-center crops against the center prototype (excluding trivial self-similarity)
        // so obvious mixed-identity enrollment batches are rejected cleanly.
        let centerEmbeddings = samples.filter { $0.direction == .center }.map(\.embedding)
        let nonCenterEmbeddings = samples.filter { $0.direction != .center }.map(\.embedding)
        if let centerMean = FacePrintVectorMath.meanAndNormalize(centerEmbeddings), !nonCenterEmbeddings.isEmpty {
            let sims = nonCenterEmbeddings.map { FacePrintVectorMath.cosineSimilarity(centerMean, $0) }
            let meanSim = sims.reduce(Float(0), +) / Float(sims.count)
            if meanSim < minIntraBatchConsistency {
                Self.logger.warning("EnrollmentSession.finish rejected cropSimilarityFailure: meanSim=\(meanSim, privacy: .public) < min=\(self.minIntraBatchConsistency, privacy: .public) (center=\(centerEmbeddings.count, privacy: .public) nonCenter=\(nonCenterEmbeddings.count, privacy: .public)).")
                return .cropSimilarityFailure
            }
        } else if samples.count >= 2 {
            // Leave-one-out consistency check when all samples fall in a single bucket.
            var looSims: [Float] = []
            for i in 0..<samples.count {
                let others = samples.enumerated().compactMap { $0.offset == i ? nil : $0.element.embedding }
                if let meanOthers = FacePrintVectorMath.meanAndNormalize(others) {
                    looSims.append(FacePrintVectorMath.cosineSimilarity(meanOthers, samples[i].embedding))
                }
            }
            if !looSims.isEmpty {
                let meanSim = looSims.reduce(Float(0), +) / Float(looSims.count)
                if meanSim < minIntraBatchConsistency {
                    Self.logger.warning("EnrollmentSession.finish rejected single-bucket cropSimilarityFailure: meanSim=\(meanSim, privacy: .public) < min=\(self.minIntraBatchConsistency, privacy: .public) (samples=\(samples.count, privacy: .public)).")
                    return .cropSimilarityFailure
                }
            }
        }

        do {
            let registeredID = try await adjudicator.registerEnrolledTemplate(
                userID: uid,
                samples: samples,
                providerID: provider.providerIdentifier,
                usedFewerAngles: usedFewerAngles,
                faceRole: faceRole
            )
            var counts: [FacePoseDirection: Int] = Dictionary(
                uniqueKeysWithValues: FacePoseDirection.allCases.map { ($0, 0) }
            )
            for s in samples {
                counts[s.direction, default: 0] += 1
            }
            return .success(EnrollmentInfo(
                id: registeredID,
                totalSamplesAggregated: samples.count,
                bucketCounts: counts,
                usedFewerAngles: usedFewerAngles,
                providerID: provider.providerIdentifier
            ))
        } catch let storageError as EnrollmentStorageError {
            Self.logger.error("registerEnrolledTemplate failed with EnrollmentStorageError: \(String(describing: storageError), privacy: .public)")
            return .failure
        } catch let vaultFailure as VaultLoadFailure {
            Self.logger.error("registerEnrolledTemplate failed with VaultLoadFailure: \(vaultFailure.diagnostic, privacy: .public)")
            return .failure
        } catch {
            let nsErr = error as NSError
            Self.logger.error("registerEnrolledTemplate failed domain=\(nsErr.domain, privacy: .public) code=\(nsErr.code, privacy: .public) desc=\(nsErr.localizedDescription, privacy: .public)")
            return .failure
        }
    }

    func cancel() {
        state.withLock { s in
            s.isCancelled = true
            s.isStarted = false
            s.activeUserID = nil
            s.collectedSamples.removeAll()
        }
    }

    // MARK: - FaceEnrollmentSampleConsumer (Bridges Directly to `FaceCaptureEngine`)

    /// Consumes a completed in-memory `EnrollmentSampleBatch` from `FaceCaptureEngine`, builds
    /// and saves the encrypted template inside `UnlockAdjudicator`, and returns `true` on success
    /// (zero raw face images touch disk, and transient `CGImage` crops are released immediately).
    /// Explicitly runs Vision alignment and CoreML inference on a detached worker task so callers
    /// on `@MainActor` (under `SWIFT_APPROACHABLE_CONCURRENCY`) never stall UI animations.
    func consumeEnrollmentBatch(_ batch: EnrollmentSampleBatch) async -> Bool {
        await consumeEnrollmentBatch(batch, target: .newPrimary)
    }

    func consumeEnrollmentBatch(
        _ batch: EnrollmentSampleBatch,
        target: FaceEnrollmentTarget
    ) async -> Bool {
        let targetUserID = target.replacingUserID ?? batch.enrollmentID
        if let precheckError = await start(userID: targetUserID, faceRole: target.role), !precheckError.isSuccess {
            Self.logger.error("EnrollmentSession.start failed: \(String(describing: precheckError), privacy: .public) (providerAvailable=\(self.provider.isAvailable, privacy: .public)).")
            return false
        }

        let orderedSamples = batch.allSamplesOrdered
        let acceptedCount: Int = await Task.detached(priority: .userInitiated) { [self] in
            guard self.state.withLock({ $0.isStarted && !$0.isCancelled }) else { return 0 }
            var alignedPairs: [(sample: FaceCropSample, crop: GrayscaleFaceCrop)] = []
            alignedPairs.reserveCapacity(orderedSamples.count)
            var alignFailures = 0
            for sample in orderedSamples {
                if let aligned = self.aligner.alignAndExtractGrayscale(
                    from: sample.image,
                    targetSideLength: self.provider.inputSideLength,
                    precomputedFivePoints: sample.fivePoints
                ) {
                    alignedPairs.append((sample, aligned))
                } else {
                    alignFailures += 1
                }
            }
            guard !alignedPairs.isEmpty else {
                Self.logger.error("EnrollmentSession alignment failed for all \(orderedSamples.count, privacy: .public) samples (alignFailures=\(alignFailures, privacy: .public)).")
                return 0
            }

            var features: [EnrollmentFeatureSample] = []
            features.reserveCapacity(alignedPairs.count)
            do {
                let outputs = try self.provider.extractFacePrints(from: alignedPairs.map(\.crop))
                if outputs.count == alignedPairs.count {
                    for (pair, output) in zip(alignedPairs, outputs) {
                        features.append(EnrollmentFeatureSample(
                            direction: pair.sample.direction,
                            embedding: output.embedding,
                            rawQualityScore: output.confidence,
                            captureQuality: pair.sample.metadata.captureQuality,
                            detectionConfidence: pair.sample.metadata.detectionConfidence
                        ))
                    }
                } else {
                    Self.logger.warning("extractFacePrints output count mismatch (\(outputs.count, privacy: .public) vs \(alignedPairs.count, privacy: .public)); retrying per-crop.")
                    throw FacePrintProviderError.predictionFailed("Batch output count mismatch.")
                }
            } catch {
                Self.logger.warning("Batch extractFacePrints failed: \(error.localizedDescription, privacy: .public); falling back to per-crop extraction.")
                var singleFailures = 0
                var lastSingleError: String = "none"
                for pair in alignedPairs {
                    do {
                        let output = try self.provider.extractFacePrint(from: pair.crop)
                        features.append(EnrollmentFeatureSample(
                            direction: pair.sample.direction,
                            embedding: output.embedding,
                            rawQualityScore: output.confidence,
                            captureQuality: pair.sample.metadata.captureQuality,
                            detectionConfidence: pair.sample.metadata.detectionConfidence
                        ))
                    } catch {
                        singleFailures += 1
                        lastSingleError = error.localizedDescription
                    }
                }
                if singleFailures > 0 {
                    Self.logger.error("Per-crop extractFacePrint had \(singleFailures, privacy: .public)/\(alignedPairs.count, privacy: .public) failures (last=\(lastSingleError, privacy: .public)).")
                }
            }

            if features.isEmpty {
                Self.logger.error("EnrollmentSession extracted zero features from \(alignedPairs.count, privacy: .public) aligned crops (alignFailures=\(alignFailures, privacy: .public)).")
            }

            return self.state.withLock { s in
                guard s.isStarted && !s.isCancelled else { return 0 }
                s.collectedSamples.append(contentsOf: features)
                return features.count
            }
        }.value

        guard acceptedCount > 0 else {
            cancel()
            return false
        }

        let result = await finish(usedFewerAngles: batch.usedFewerAngles)
        if !result.isSuccess {
            Self.logger.error("EnrollmentSession.finish failed with result=\(String(describing: result), privacy: .public).")
        }
        return result.isSuccess
    }
}
