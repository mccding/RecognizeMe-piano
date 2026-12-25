// SPDX-License-Identifier: GPL-3.0-only
//
//  CaptureRingAndCheckmarkView.swift
//  RecognizeMe
//
//  100% clean-room original SwiftUI Canvas + Shape 60-tick green circular progress ring
//  and animated completion checkmark for Face ID enrollment.
//  Zero third-party or unlicensed animation code.
//

import SwiftUI

// MARK: - Unified Overlay Stage

struct CaptureOverlayStageView: View {
    let stage: RingStage
    let fillState: RingFillState
    let showCheckmark: Bool
    var cutoutDiameter: CGFloat = CaptureConstants.ringCutoutDiameter
    var isPreviewBlurred: Bool = false

    var body: some View {
        let targetPresentation = RingPresentation.target(
            stage: stage,
            fillState: fillState,
            cutoutDiameter: cutoutDiameter
        )
        let ringDiameter = max(140.0, min(cutoutDiameter, 236.0))
        let checkmarkDiameter = ringDiameter * 0.42

        ZStack {
            // Subtle circular framing vignette while live preview is unblurred.
            if !isPreviewBlurred {
                RadialGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .clear, location: 0.72),
                        .init(color: Color.black.opacity(0.32), location: 1.0),
                    ],
                    center: .center,
                    startRadius: ringDiameter * 0.25,
                    endRadius: ringDiameter * 0.62
                )
                .allowsHitTesting(false)
            }

            CleanRoomSixtyTickRingView(
                fillTop: targetPresentation.fillTop,
                fillRight: targetPresentation.fillRight,
                fillBottom: targetPresentation.fillBottom,
                fillLeft: targetPresentation.fillLeft,
                rotationDegrees: targetPresentation.rotationDegrees,
                diameter: ringDiameter,
                isCompleted: showCheckmark
            )
            .animation(CaptureConstants.ringUnifiedAnimation, value: targetPresentation)

            CaptureCheckmarkView(
                shouldShow: showCheckmark,
                diameter: checkmarkDiameter,
                strokeColor: Color(red: 0.204, green: 0.780, blue: 0.349)
            )
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Clean-Room 60-Tick Green Circular Progress Ring (`Canvas`)

private struct CleanRoomSixtyTickRingView: View, Animatable {
    var fillTop: Double
    var fillRight: Double
    var fillBottom: Double
    var fillLeft: Double
    var rotationDegrees: Double
    var diameter: CGFloat
    var isCompleted: Bool

    nonisolated var animatableData: AnimatablePair<
        AnimatablePair<Double, Double>,
        AnimatablePair<AnimatablePair<Double, Double>, Double>
    > {
        get {
            AnimatablePair(
                AnimatablePair(fillTop, fillRight),
                AnimatablePair(AnimatablePair(fillBottom, fillLeft), rotationDegrees)
            )
        }
        set {
            fillTop = newValue.first.first
            fillRight = newValue.first.second
            fillBottom = newValue.second.first.first
            fillLeft = newValue.second.first.second
            rotationDegrees = newValue.second.second
        }
    }

    private static let tickCount = 60
    private static let activeGreen = Color(red: 0.204, green: 0.780, blue: 0.349)   // #34C759
    private static let activeDeepGreen = Color(red: 0.188, green: 0.820, blue: 0.345) // #30D158

    var body: some View {
        let canvasSize = diameter + 28.0
        Canvas(opaque: false, colorMode: .linear, rendersAsynchronously: false) { context, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let baseRadius = min(size.width, size.height) * 0.5 - 12.0
            let rotRad = rotationDegrees * .pi / 180.0

            for index in 0..<Self.tickCount {
                // Distribute 60 ticks clockwise across the 4 cardinal quadrants (15 ticks each).
                let progress = isCompleted ? 1.0 : tickFillValue(forIndex: index)
                let angleDeg = (Double(index) * (360.0 / Double(Self.tickCount))) - 90.0
                let angleRad = angleDeg * .pi / 180.0 + rotRad

                let innerLen: CGFloat = baseRadius - 6.0
                let outerLen: CGFloat = baseRadius + 4.0 + CGFloat(progress) * 4.5
                let lineWidth: CGFloat = 2.6 + CGFloat(progress) * 1.1

                let start = CGPoint(
                    x: center.x + CGFloat(cos(angleRad)) * innerLen,
                    y: center.y + CGFloat(sin(angleRad)) * innerLen
                )
                let end = CGPoint(
                    x: center.x + CGFloat(cos(angleRad)) * outerLen,
                    y: center.y + CGFloat(sin(angleRad)) * outerLen
                )

                var tickPath = Path()
                tickPath.move(to: start)
                tickPath.addLine(to: end)

                let style = StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                if progress > 0.02 {
                    let color = isCompleted ? Self.activeDeepGreen : Self.activeGreen
                    context.stroke(
                        tickPath,
                        with: .color(color.opacity(0.35 + 0.65 * progress)),
                        style: style
                    )
                } else {
                    context.stroke(
                        tickPath,
                        with: .color(Color.white.opacity(0.28)),
                        style: style
                    )
                }
            }
        }
        .frame(width: canvasSize, height: canvasSize)
    }

    private func tickFillValue(forIndex index: Int) -> Double {
        // 0..59 clockwise starting from 12 o'clock (-90°):
        //   Top:    53..59 and 0..7
        //   Right:  8..22
        //   Bottom: 23..37
        //   Left:   38..52
        let segmentFill: Double
        if index >= 53 || index <= 7 {
            segmentFill = fillTop
        } else if index <= 22 {
            segmentFill = fillRight
        } else if index <= 37 {
            segmentFill = fillBottom
        } else {
            segmentFill = fillLeft
        }
        return max(0.0, min(1.0, segmentFill))
    }
}

// MARK: - Clean-Room Completion Checkmark

struct CaptureCheckmarkView: View {
    let shouldShow: Bool
    var diameter: CGFloat = 78.0
    var strokeColor: Color = Color(red: 0.204, green: 0.780, blue: 0.349)

    @State private var trimEnd: CGFloat = 0.0
    @State private var opacity: Double = 0.0
    @State private var scale: CGFloat = 0.86

    var body: some View {
        ZStack {
            Circle()
                .fill(strokeColor.opacity(0.18 * opacity))
                .frame(width: diameter * 1.32, height: diameter * 1.32)

            CleanRoomCheckmarkShape()
                .trim(from: 0.0, to: trimEnd)
                .stroke(
                    strokeColor,
                    style: StrokeStyle(
                        lineWidth: max(5.0, diameter * 0.125),
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
                .frame(width: diameter, height: diameter)
        }
        .scaleEffect(scale)
        .opacity(opacity)
        .onAppear {
            if shouldShow {
                animateVisible(true)
            }
        }
        .onChange(of: shouldShow) { _, newValue in
            animateVisible(newValue)
        }
    }

    private func animateVisible(_ visible: Bool) {
        if visible {
            withAnimation(.spring(duration: 0.38, bounce: 0.18)) {
                scale = 1.0
                opacity = 1.0
            }
            withAnimation(.easeOut(duration: 0.34)) {
                trimEnd = 1.0
            }
        } else {
            withAnimation(.easeIn(duration: 0.16)) {
                opacity = 0.0
                scale = 0.86
            }
            trimEnd = 0.0
        }
    }
}

private nonisolated struct CleanRoomCheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        path.move(to: CGPoint(x: rect.minX + w * 0.16, y: rect.minY + h * 0.53))
        path.addLine(to: CGPoint(x: rect.minX + w * 0.40, y: rect.minY + h * 0.77))
        path.addLine(to: CGPoint(x: rect.minX + w * 0.84, y: rect.minY + h * 0.25))
        return path
    }
}
