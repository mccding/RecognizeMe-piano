// SPDX-License-Identifier: GPL-3.0-only
//
//  SoundEffectPlayer.swift
//  RecognizeMe
//
//  Clean-room enrollment sound player stub.
//  Upstream proprietary enrollment WAV assets were removed from this fork;
//  all enrollment playback methods operate as silent no-ops while keeping
//  the coordinator interface intact.
//

import Foundation

enum EnrollmentSoundEffect: Hashable, Sendable {
    case capturedCardinal(CardinalFillOrder)
    case enrollmentCompleted
    case enrollmentError

    var resourceName: String {
        switch self {
        case .capturedCardinal(.first): return "cardinal_1"
        case .capturedCardinal(.second): return "cardinal_2"
        case .capturedCardinal(.third): return "cardinal_3"
        case .capturedCardinal(.fourth): return "cardinal_4"
        case .enrollmentCompleted: return "enrollment_completed"
        case .enrollmentError: return "enrollment_error"
        }
    }

    static let allEffects: [EnrollmentSoundEffect] = [
        .capturedCardinal(.first),
        .capturedCardinal(.second),
        .capturedCardinal(.third),
        .capturedCardinal(.fourth),
        .enrollmentCompleted,
        .enrollmentError,
    ]
}

@MainActor
final class SoundEffectPlayer {
    private let backend = QueuedAudioEffectBackend(queueLabel: "ryo.RecognizeMe.soundEffects")
    private let isMutedForTests: Bool

    init(muted: Bool? = nil, preloadImmediately: Bool = false) {
        self.isMutedForTests = muted ?? true
        _ = preloadImmediately
    }

    func preloadAll() {}

    func play(_ effect: EnrollmentSoundEffect) {
        _ = effect
        _ = isMutedForTests
    }

    func stopAll() {
        backend.stopAll()
    }

    func unloadAll() {
        backend.unloadAll()
    }

    func resolveURL(for effect: EnrollmentSoundEffect) -> URL? {
        _ = effect
        return nil
    }

    var loadedEffectCount: Int {
        backend.loadedEffectCount
    }
}
