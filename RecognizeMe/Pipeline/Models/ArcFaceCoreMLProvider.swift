// SPDX-License-Identifier: GPL-3.0-only
//
//  ArcFaceCoreMLProvider.swift
//  RecognizeMe
//
//  Default production FacePrint provider: native Swift CoreML harness (`MLModel`, `.all` compute
//  units -> ANE + GPU + CPU on Apple Silicon; GPU + CPU on Intel) executing open-source
//  ArcFace-family `AdaFace IR-50` converted to MLProgram fp16 (`FacePrintArcFace.mlmodelc`).
//
//  FacePrint I/O contract:
//    - Input:  `facecrop`: Float32 `[1, 1, 112, 112]` in `[0, 255]` (single-channel grayscale square;
//              tiled 1->3 and normalized `(x/255 - 0.5)/0.5` inside the CoreML graph)
//    - Output: `faceprint`: fp16/fp32 `[1, 512]` L2-normalized embedding
//              `confidence`: fp16/fp32 `[1, 1]` raw feature-magnitude quality score
//
//  IMPORTANT: Always executes via native Swift `MLModel` (never Python `coremltools`) so macOS
//  Core ML compilation caches and hardware dispatch behave identically to production runtime.
//

import CoreML
import Foundation
import os
import QuartzCore

nonisolated final class ArcFaceCoreMLProvider: FacePrintModelProvider, CoreMLPrewarmable, @unchecked Sendable {
    private static let logger = Logger(subsystem: "ryo.RecognizeMe", category: "EnrollmentPipeline")

    let kind: FacePrintProviderKind = .coreMLArcFace
    let providerIdentifier: String = "coreml.adaface_ir50_webface4m_fp16"
    let inputSideLength: Int = 112

    private let runner: GrayscaleCoreMLModelRunner
    private let embeddingFeatureName: String
    private let confidenceFeatureName: String

    var isAvailable: Bool { true }

    /// Loads the compiled CoreML model (`FacePrintArcFace.mlmodelc` or `.mlpackage`) using
    /// `.all` compute units (ANE on Apple Silicon; CPU/GPU on Intel).
    init(
        modelURL: URL? = nil,
        bundle: Bundle = .main,
        computeUnits: MLComputeUnits = .all,
        inputFeatureName: String = "facecrop",
        embeddingFeatureName: String = "faceprint",
        confidenceFeatureName: String = "confidence"
    ) throws {
        let resolvedURL: URL
        if let explicit = modelURL {
            resolvedURL = explicit
        } else if let compiled = bundle.url(forResource: "FacePrintArcFace", withExtension: "mlmodelc", subdirectory: "Models")
                    ?? bundle.url(forResource: "FacePrintArcFace", withExtension: "mlmodelc") {
            resolvedURL = compiled
        } else if let pkg = bundle.url(forResource: "FacePrintArcFace", withExtension: "mlpackage", subdirectory: "Models")
                    ?? bundle.url(forResource: "FacePrintArcFace", withExtension: "mlpackage") {
            resolvedURL = pkg
        } else {
            throw FacePrintProviderError.modelResourceMissing("FacePrintArcFace.mlmodelc / .mlpackage not found in bundle.")
        }

        let loadedModel: MLModel
        let compiledURL: URL
        let activeComputeUnits: MLComputeUnits
        do {
            let loaded = try GrayscaleCoreMLModelRunner.loadModelWithCPUFallback(
                at: resolvedURL,
                preferredComputeUnits: computeUnits
            )
            loadedModel = loaded.model
            compiledURL = loaded.compiledURL
            activeComputeUnits = loaded.activeComputeUnits
        } catch {
            throw FacePrintProviderError.modelLoadFailed("\(error.localizedDescription)")
        }

        self.embeddingFeatureName = embeddingFeatureName
        self.confidenceFeatureName = confidenceFeatureName
        do {
            self.runner = try GrayscaleCoreMLModelRunner(
                model: loadedModel,
                inputFeatureName: inputFeatureName,
                inputSideLength: inputSideLength,
                modelURL: compiledURL,
                activeComputeUnits: activeComputeUnits
            )
        } catch {
            throw FacePrintProviderError.modelLoadFailed("Reusable MLMultiArray allocation failed: \(error.localizedDescription)")
        }
    }

    @discardableResult
    func prewarm() throws -> Double {
        try runner.warmUp()
    }

    func extractFacePrint(from crop: GrayscaleFaceCrop) throws -> FacePrintOutput {
        guard crop.sideLength == inputSideLength else {
            throw FacePrintProviderError.invalidInputDimensions(
                expected: inputSideLength,
                actual: crop.sideLength
            )
        }

        let startTime = CACurrentMediaTime()
        let output: MLFeatureProvider
        do {
            output = try runner.predict(grayscalePixels: crop.pixels)
        } catch {
            throw FacePrintProviderError.predictionFailed("CoreML prediction failed: \(error.localizedDescription)")
        }

        let elapsedMs = (CACurrentMediaTime() - startTime) * 1000.0
        do {
            return try decodeOutput(output, inferenceMilliseconds: elapsedMs, rejectZeroNorm: runner.activeComputeUnits != .cpuOnly)
        } catch {
            guard runner.switchToCPUFallbackIfPossible(reason: error.localizedDescription) else {
                throw error
            }
            let retryStart = CACurrentMediaTime()
            let retryOutput = try runner.predict(grayscalePixels: crop.pixels)
            let retryMs = (CACurrentMediaTime() - retryStart) * 1000.0
            return try decodeOutput(retryOutput, inferenceMilliseconds: retryMs, rejectZeroNorm: false)
        }
    }

    func extractFacePrints(from crops: [GrayscaleFaceCrop]) throws -> [FacePrintOutput] {
        guard !crops.isEmpty else { return [] }
        for crop in crops where crop.sideLength != inputSideLength {
            throw FacePrintProviderError.invalidInputDimensions(
                expected: inputSideLength,
                actual: crop.sideLength
            )
        }

        let startTime = CACurrentMediaTime()
        let outputs: [MLFeatureProvider]
        do {
            outputs = try runner.predictBatch(grayscalePixelBatches: crops.map(\.pixels))
        } catch {
            throw FacePrintProviderError.predictionFailed("CoreML batch prediction failed: \(error.localizedDescription)")
        }
        guard outputs.count == crops.count else {
            throw FacePrintProviderError.predictionFailed("CoreML batch output count mismatch (\(outputs.count) vs \(crops.count)).")
        }

        let perCropMs = ((CACurrentMediaTime() - startTime) * 1000.0) / Double(crops.count)
        do {
            return try outputs.map { try decodeOutput($0, inferenceMilliseconds: perCropMs, rejectZeroNorm: runner.activeComputeUnits != .cpuOnly) }
        } catch {
            guard runner.switchToCPUFallbackIfPossible(reason: error.localizedDescription) else {
                throw error
            }
            let retryStart = CACurrentMediaTime()
            let retryOutputs = try runner.predictBatch(grayscalePixelBatches: crops.map(\.pixels))
            guard retryOutputs.count == crops.count else {
                throw FacePrintProviderError.predictionFailed("CoreML batch retry output count mismatch (\(retryOutputs.count) vs \(crops.count)).")
            }
            let retryPerCropMs = ((CACurrentMediaTime() - retryStart) * 1000.0) / Double(crops.count)
            return try retryOutputs.map { try decodeOutput($0, inferenceMilliseconds: retryPerCropMs, rejectZeroNorm: false) }
        }
    }

    private func decodeOutput(
        _ output: MLFeatureProvider,
        inferenceMilliseconds: Double,
        rejectZeroNorm: Bool
    ) throws -> FacePrintOutput {
        guard let embArray = output.featureValue(for: embeddingFeatureName)?.multiArrayValue else {
            throw FacePrintProviderError.predictionFailed("Missing output tensor '\(embeddingFeatureName)'.")
        }

        let rawEmbedding = CoreMLMultiArrayBuffer.readFloatArray(embArray)
        guard rawEmbedding.count == FacePrintOutput.embeddingDimension else {
            throw FacePrintProviderError.invalidEmbeddingDimension(
                expected: FacePrintOutput.embeddingDimension,
                actual: rawEmbedding.count
            )
        }

        // Guarantee strict L2 normalization (`||v||_2 == 1.0`, `eps = 1e-4`).
        let (normalizedEmbedding, rawNorm) = FacePrintVectorMath.l2Normalize(rawEmbedding)
        if rejectZeroNorm && (!rawNorm.isFinite || rawNorm <= FacePrintVectorMath.l2NormEpsilon) {
            Self.logger.warning("CoreML non-CPU backend returned degenerate embedding norm=\(rawNorm, privacy: .public); requesting .cpuOnly fallback.")
            throw FacePrintProviderError.predictionFailed("Degenerate zero-norm embedding produced by non-CPU backend.")
        }

        let confidence: Float
        if let confArray = output.featureValue(for: confidenceFeatureName)?.multiArrayValue,
           let firstConf = CoreMLMultiArrayBuffer.readScalarFloat(confArray),
           firstConf.isFinite {
            confidence = firstConf
        } else {
            confidence = rawNorm
        }

        return FacePrintOutput(
            embedding: normalizedEmbedding,
            confidence: confidence,
            inferenceMilliseconds: inferenceMilliseconds,
            providerID: providerIdentifier
        )
    }

}
