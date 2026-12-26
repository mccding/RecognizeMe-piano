// SPDX-License-Identifier: GPL-3.0-only
//
//  CaptureRingAndCheckmarkView.swift
//  RecognizeMe
//
//  Clean-room SwiftUI Canvas implementation inspired by classic Face ID setup geometry:
//    - Intro dynamic gradient Face ID glyph (faceGlyph, #54C7FF -> #0A84FF) with gentle gaze & blink
//    - Four white rounded corner reticle brackets fading/shrinking on alignment
//    - 72-tick radial wave progress ring (N = 72, #EBEBF0 idle -> #90FF9E glint -> #32D74B green)
//      driven by real `RingFillState` buckets + clockwise saving breath wave
//    - Completion clockwise #32D74B circle + exact two-segment checkmark
//      (-0.46, 0.015) -> (-0.144, 0.336) -> (0.502, -0.364)
//

import Darwin
import Foundation
import SwiftUI

// MARK: - Shared Palette & Math Helpers

enum ClassicFaceIDPalette {
    static let introCyan = Color(red: 0x54 / 255.0, green: 0xC7 / 255.0, blue: 0xFF / 255.0)     // #54C7FF
    static let appleBlue = Color(red: 0x0A / 255.0, green: 0x84 / 255.0, blue: 0xFF / 255.0)     // #0A84FF
    static let cancelBlue = Color(red: 0x28 / 255.0, green: 0x96 / 255.0, blue: 0xFF / 255.0)    // #2896FF
    static let appleGreen = Color(red: 0x32 / 255.0, green: 0xD7 / 255.0, blue: 0x4B / 255.0)    // #32D74B
    static let waveGlintGreen = Color(red: 0x90 / 255.0, green: 0xFF / 255.0, blue: 0x9E / 255.0) // #90FF9E
    static let idleTick = Color(red: 0xEB / 255.0, green: 0xEB / 255.0, blue: 0xF0 / 255.0)      // #EBEBF0
    static let bodySecondary = Color(red: 0xD0 / 255.0, green: 0xD0 / 255.0, blue: 0xD5 / 255.0) // #D0D0D5
    static let captionSoft = Color(red: 0xA8 / 255.0, green: 0xA8 / 255.0, blue: 0xAE / 255.0)   // #A8A8AE
}

private nonisolated enum ClassicFaceIDMath {
    static func clamp01(_ x: Double) -> Double {
        min(1.0, max(0.0, x))
    }

    static func step(_ t: Double, _ b: Double = 0.0, _ d: Double = 1.0) -> Double {
        guard d > 0 else { return t >= b ? 1.0 : 0.0 }
        return clamp01((t - b) / d)
    }

    static func ease(_ t: Double, _ b: Double = 0.0, _ d: Double = 1.0) -> Double {
        let u = step(t, b, d)
        return u * u * (3.0 - 2.0 * u)
    }

    static func easeOutQuart(_ t: Double, _ b: Double = 0.0, _ d: Double = 1.0) -> Double {
        let u = 1.0 - step(t, b, d)
        return 1.0 - u * u * u * u
    }

    static func gauss(_ x: Double) -> Double {
        exp(-x * x)
    }

    static func pop(_ t: Double, _ b: Double = 0.0, speed: Double = 1.0) -> Double {
        let d = max(0.0, t - b) * speed
        return 1.0 - (cos(15.0 * d) + 0.72 * sin(15.0 * d)) * exp(-10.8 * d)
    }

    static func wrappedUnitDistance(_ a: Double, _ b: Double) -> Double {
        let diff = abs(a - b).truncatingRemainder(dividingBy: 1.0)
        return min(diff, 1.0 - diff)
    }
}

// MARK: - Stage 1: Animated Blue Gradient Face ID Intro Glyph

struct ClassicFaceIDIntroGlyphView: View {
    var size: CGFloat = 98.0
    var reduceMotion: Bool = false

    @State private var appearedAt: Date = Date()

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let elapsed = reduceMotion ? 0.0 : max(0.0, timeline.date.timeIntervalSince(appearedAt))
            let appearScale = reduceMotion ? 1.0 : (0.87 + 0.13 * ClassicFaceIDMath.pop(elapsed + 0.02, 0.0, speed: 1.0))
            let appearAlpha = reduceMotion ? 1.0 : ClassicFaceIDMath.ease(elapsed, 0.0, 0.27)
            let yaw = reduceMotion ? 0.0 : 0.82 * sin(elapsed * 3.5)
            let tilt = reduceMotion ? 0.0 : 0.70 * cos(elapsed * 3.5)
            let blinkCycle = elapsed.truncatingRemainder(dividingBy: 2.6)
            let blink = reduceMotion ? 0.0 : ClassicFaceIDMath.gauss((blinkCycle - 1.08) / 0.057)

            Canvas(opaque: false, rendersAsynchronously: false) { context, canvasSize in
                let scale = min(canvasSize.width, canvasSize.height) / 100.0
                var root = context
                root.translateBy(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
                root.scaleBy(x: scale, y: scale)

                let gradient = GraphicsContext.Shading.linearGradient(
                    Gradient(colors: [ClassicFaceIDPalette.introCyan, ClassicFaceIDPalette.appleBlue]),
                    startPoint: CGPoint(x: 0, y: -48),
                    endPoint: CGPoint(x: 0, y: 48)
                )

                // 4 corner brackets matching §01 faceGlyph
                let cornerStyle = StrokeStyle(lineWidth: 5.9, lineCap: .round, lineJoin: .round)
                for j in 0..<4 {
                    var cornerCtx = root
                    cornerCtx.rotate(by: .radians(Double(j) * .pi * 0.5))
                    var corner = Path()
                    corner.move(to: CGPoint(x: -47, y: -25))
                    corner.addLine(to: CGPoint(x: -47, y: -33))
                    corner.addCurve(
                        to: CGPoint(x: -33, y: -47),
                        control1: CGPoint(x: -47, y: -42.2),
                        control2: CGPoint(x: -42, y: -47)
                    )
                    corner.addLine(to: CGPoint(x: -25, y: -47))
                    cornerCtx.stroke(corner, with: gradient, style: cornerStyle)
                }

                // Inner facial features with subtle gaze pan & natural blink
                var faceCtx = root
                faceCtx.translateBy(x: yaw * 12.0, y: tilt * 9.0)
                faceCtx.scaleBy(x: 1.0 - 0.11 * abs(yaw), y: 1.0 - 0.10 * abs(tilt))

                let eyeStyle = StrokeStyle(lineWidth: 6.1, lineCap: .round)
                let dh = 5.3 * (1.0 - blink)
                for side in [-1.0, 1.0] {
                    let x = side * 22.0
                    var eye = Path()
                    eye.move(to: CGPoint(x: x - 1.7 * blink, y: -14.0 - dh))
                    eye.addLine(to: CGPoint(x: x + 1.7 * blink, y: -14.0 + dh))
                    faceCtx.stroke(eye, with: gradient, style: eyeStyle)
                }

                let featureStyle = StrokeStyle(lineWidth: 5.65, lineCap: .round, lineJoin: .round)
                var nose = Path()
                nose.move(to: CGPoint(x: 2.0, y: -18.0))
                nose.addLine(to: CGPoint(x: 2.0, y: 1.1))
                nose.addQuadCurve(to: CGPoint(x: -3.4, y: 6.7), control: CGPoint(x: 2.0, y: 6.7))
                nose.addLine(to: CGPoint(x: -4.8, y: 6.7))
                faceCtx.stroke(nose, with: gradient, style: featureStyle)

                var mouth = Path()
                mouth.move(to: CGPoint(x: -20.0, y: 20.0))
                mouth.addCurve(
                    to: CGPoint(x: 20.0, y: 20.0),
                    control1: CGPoint(x: -10.0, y: 31.6),
                    control2: CGPoint(x: 10.0, y: 31.6)
                )
                faceCtx.stroke(mouth, with: gradient, style: featureStyle)
            }
            .frame(width: size, height: size)
            .scaleEffect(appearScale)
            .opacity(appearAlpha)
        }
        .onAppear {
            appearedAt = Date()
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Stage 2a: Four White Corner Reticle Brackets (fades on alignment)

struct ClassicCornerReticleView: View {
    var radius: CGFloat = 106.0
    var isAligned: Bool
    var reduceMotion: Bool = false

    var body: some View {
        let ready = isAligned ? 0.0 : 1.0
        Canvas(opaque: false, rendersAsynchronously: false) { context, size in
            let r = radius
            let edgeStart = r * 0.72
            let cornerR = r * 0.16
            let style = StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round)

            var root = context
            root.translateBy(x: size.width * 0.5, y: size.height * 0.5)

            for j in 0..<4 {
                var c = root
                c.rotate(by: .radians(Double(j) * .pi * 0.5))
                var p = Path()
                p.move(to: CGPoint(x: -r, y: -edgeStart))
                p.addArc(
                    tangent1End: CGPoint(x: -r, y: -r),
                    tangent2End: CGPoint(x: -edgeStart, y: -r),
                    radius: cornerR
                )
                p.addLine(to: CGPoint(x: -edgeStart, y: -r))
                c.stroke(p, with: .color(.white), style: style)
            }
        }
        .frame(width: radius * 2.0 + 16.0, height: radius * 2.0 + 16.0)
        .scaleEffect(isAligned ? 0.86 : 1.0)
        .opacity(ready)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.34), value: isAligned)
        .accessibilityHidden(true)
    }
}

// MARK: - Stage 2b: 72-Tick Dynamic Green Wave Progress Ring (ported from §04 N = 72)

struct ClassicSeventyTwoTickRingView: View {
    let fillState: RingFillState
    let isAligned: Bool
    let isSavingWave: Bool
    var baseRadius: CGFloat = 109.0
    var reduceMotion: Bool = false

    @State private var segmentActivatedAt: [RingSegment: Date] = [:]
    @State private var waveStartAt: Date = Date()
    @State private var isCascadeSettled: Bool = true

    private static let tickCount = 72
    private static let quadrantTicks = 18

    var body: some View {
        let hasPendingTimestamp = RingSegment.allCases.contains {
            fillState.isFilled($0) && segmentActivatedAt[$0] == nil
        }
        let shouldAnimate = !reduceMotion
            && (isSavingWave || (fillState.filledCount > 0 && (!isCascadeSettled || hasPendingTimestamp)))

        TimelineView(.animation(paused: !shouldAnimate)) { timeline in
            let now = timeline.date
            let wavePhase = isSavingWave
                ? (max(0.0, now.timeIntervalSince(waveStartAt)) / 1.55).truncatingRemainder(dividingBy: 1.0)
                : -1.0

            Canvas(opaque: false, rendersAsynchronously: false) { context, size in
                let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                let scale: Double = Double(baseRadius) / 213.0

                for j in 0..<Self.tickCount {
                    let v = Double(j) / Double(Self.tickCount)
                    let angle = v * 2.0 * .pi - .pi * 0.5
                    let (segment, localIndex) = Self.quadrantMapping(forTickIndex: j)
                    let isFilled = fillState.isFilled(segment)

                    let on: Double
                    let glint: Double
                    if isFilled {
                        if reduceMotion {
                            on = 1.0
                            glint = 0.0
                        } else if isCascadeSettled && !isSavingWave && segmentActivatedAt[segment] != nil {
                            on = 1.0
                            glint = 0.0
                        } else {
                            // Use `now` on the very first frame before `.onChange`/`.task` records
                            // `segmentActivatedAt[segment]`, avoiding a 1-frame all-green flash.
                            let activatedAt = segmentActivatedAt[segment] ?? now
                            let elapsed = max(0.0, now.timeIntervalSince(activatedAt))
                            let cascadeDuration = 0.36
                            let progress = min(1.0, elapsed / cascadeDuration)
                            let tickPos = Double(localIndex) / Double(Self.quadrantTicks)
                            let delta = progress - tickPos
                            on = ClassicFaceIDMath.ease(delta, 0.0, 0.09)
                            glint = isSavingWave
                                ? 0.0
                                : ClassicFaceIDMath.gauss((delta - 0.045) / 0.065) * (elapsed < 0.72 ? 1.0 : 0.0)
                        }
                    } else {
                        on = 0.0
                        glint = 0.0
                    }

                    let wave: Double
                    if isSavingWave && !reduceMotion && wavePhase >= 0.0 {
                        let d = ClassicFaceIDMath.wrappedUnitDistance(v, wavePhase)
                        wave = ClassicFaceIDMath.gauss(d / 0.085)
                    } else {
                        wave = 0.0
                    }

                    // Scaled directly from §04: length = 14 + 13*on + 7*glint + 6*wave
                    let length = (14.0 + 13.0 * on + 7.0 * glint + 6.0 * wave) * scale
                    let inner = Double(baseRadius) - length * 0.12
                    let lineWidth = (4.25 + on * 1.65 + glint * 0.65 + wave * 0.50) * scale

                    let cosA = cos(angle)
                    let sinA = sin(angle)
                    var tickPath = Path()
                    tickPath.move(to: CGPoint(x: center.x + inner * cosA, y: center.y + inner * sinA))
                    tickPath.addLine(
                        to: CGPoint(x: center.x + (inner + length) * cosA, y: center.y + (inner + length) * sinA)
                    )

                    let color: Color
                    if on > 0.55 {
                        color = (glint > 0.52 || wave > 0.62)
                            ? ClassicFaceIDPalette.waveGlintGreen
                            : ClassicFaceIDPalette.appleGreen
                    } else {
                        color = ClassicFaceIDPalette.idleTick
                    }

                    context.stroke(
                        tickPath,
                        with: .color(color),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                }
            }
            .frame(width: (baseRadius + 24.0) * 2.0, height: (baseRadius + 24.0) * 2.0)
        }
        .scaleEffect(isAligned ? 1.0 : 0.92)
        .opacity(isAligned ? 1.0 : 0.0)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.36), value: isAligned)
        .onAppear {
            if isSavingWave {
                waveStartAt = Date()
            }
        }
        .task(id: fillState) {
            syncFillTimestamps(for: fillState)
            guard !reduceMotion, fillState.filledCount > 0, !isSavingWave else {
                isCascadeSettled = true
                return
            }
            isCascadeSettled = false
            try? await Task.sleep(for: .milliseconds(780))
            guard !Task.isCancelled else { return }
            isCascadeSettled = true
        }
        .onChange(of: isSavingWave) { _, nowSaving in
            if nowSaving {
                waveStartAt = Date()
            }
        }
        .accessibilityHidden(true)
    }

    private func syncFillTimestamps(for state: RingFillState) {
        let now = Date()
        for segment in RingSegment.allCases {
            if state.isFilled(segment) {
                if segmentActivatedAt[segment] == nil {
                    segmentActivatedAt[segment] = now
                }
            } else {
                segmentActivatedAt.removeValue(forKey: segment)
            }
        }
    }

    /// Maps 72 clockwise ticks (index 0 at top `-π/2`) evenly across the 4 cardinal quadrants:
    ///   Top:    63..71, 0..8   (18 ticks)
    ///   Right:  9..26          (18 ticks)
    ///   Bottom: 27..44         (18 ticks)
    ///   Left:   45..62         (18 ticks)
    private static func quadrantMapping(forTickIndex j: Int) -> (RingSegment, Int) {
        if j >= 63 {
            return (.top, j - 63)
        } else if j <= 8 {
            return (.top, j + 9)
        } else if j <= 26 {
            return (.right, j - 9)
        } else if j <= 44 {
            return (.bottom, j - 27)
        } else {
            return (.left, j - 45)
        }
    }
}

// MARK: - Stage 3: Completion Clockwise Circle & Exact Two-Segment Checkmark (ported from §01 & §04)

struct ClassicCompletionCheckmarkView: View {
    var diameter: CGFloat = 116.0
    var reduceMotion: Bool = false

    @State private var startedAt: Date = Date()
    @State private var isSettled: Bool = false

    var body: some View {
        let isStatic = reduceMotion || isSettled

        TimelineView(.animation(paused: isStatic)) { timeline in
            let age = isStatic ? 2.0 : max(0.0, timeline.date.timeIntervalSince(startedAt))
            let scale = isStatic ? 1.0 : (0.73 + 0.27 * ClassicFaceIDMath.pop(age, 0.0, speed: 0.92))
            let arcProgress = isStatic ? 1.0 : ClassicFaceIDMath.easeOutQuart(age, 0.0, 0.68)
            let checkProgress = isStatic ? 1.0 : ClassicFaceIDMath.step(age, 0.225, 0.42)

            Canvas(opaque: false, rendersAsynchronously: false) { context, size in
                let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                let ringRadius = diameter * 0.5
                let ringStrokeWidth = max(3.5, diameter * (7.2 / 196.0))

                if arcProgress > 0.001 {
                    var arcPath = Path()
                    arcPath.addArc(
                        center: center,
                        radius: ringRadius,
                        startAngle: .radians(-.pi * 0.5),
                        endAngle: .radians(-.pi * 0.5 + 2.0 * .pi * arcProgress),
                        clockwise: false
                    )
                    context.stroke(
                        arcPath,
                        with: .color(ClassicFaceIDPalette.appleGreen),
                        style: StrokeStyle(lineWidth: ringStrokeWidth, lineCap: .round)
                    )
                }

                if checkProgress > 0.001 {
                    let r = ringRadius * (104.0 / 98.0)
                    let u = ClassicFaceIDMath.step(checkProgress, 0.0, 0.32)
                    let vBase = 1.0 - ClassicFaceIDMath.step(checkProgress, 0.32, 0.68)
                    let v = 1.0 - vBase * vBase

                    // Exact §01 check coordinates: (-0.46, 0.015) -> (-0.144, 0.336) -> (0.502, -0.364)
                    var checkPath = Path()
                    checkPath.move(to: CGPoint(x: center.x + (-0.46) * r, y: center.y + 0.015 * r))
                    checkPath.addLine(
                        to: CGPoint(
                            x: center.x + (-0.46 + 0.316 * u) * r,
                            y: center.y + (0.015 + 0.321 * u) * r
                        )
                    )
                    if v > 0.0 {
                        checkPath.addLine(
                            to: CGPoint(
                                x: center.x + (-0.144 + 0.646 * v) * r,
                                y: center.y + (0.336 - 0.700 * v) * r
                            )
                        )
                    }
                    context.stroke(
                        checkPath,
                        with: .color(ClassicFaceIDPalette.appleGreen),
                        style: StrokeStyle(
                            lineWidth: max(4.5, r * 0.092),
                            lineCap: .round,
                            lineJoin: .round
                        )
                    )
                }
            }
            .frame(width: diameter + 18.0, height: diameter + 18.0)
            .scaleEffect(scale)
        }
        .task(id: reduceMotion) {
            guard !reduceMotion else {
                isSettled = true
                return
            }
            startedAt = Date()
            isSettled = false
            try? await Task.sleep(for: .milliseconds(1350))
            guard !Task.isCancelled else { return }
            isSettled = true
        }
        .accessibilityHidden(true)
    }
}
