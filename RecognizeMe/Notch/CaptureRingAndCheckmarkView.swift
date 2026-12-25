// SPDX-License-Identifier: GPL-3.0-only
//
//  CaptureRingAndCheckmarkView.swift
//  RecognizeMe
//
//  100% clean-room original SwiftUI Canvas + Shape 48-tick radial progress ring:
//    - Radius: 84 pt
//    - Tick count: 48 evenly spaced fine rounded radial bars
//    - Tick length: 12 pt, stroke width: 2.5 pt
//    - Idle state: soft gray-white (alpha ~0.70) around a 60x60 pt Apple blue (#0A84FF) `faceid` icon
//    - Scanning state: ticks light up clockwise in vibrant Apple green (#30D158)
//    - Completed state: all 48 ticks glow green with an animated green checkmark
//

import SwiftUI

// MARK: - Unified Overlay Stage

struct CaptureOverlayStageView: View {
    let stage: RingStage
    let fillState: RingFillState
    let showCheckmark: Bool
    var cutoutDiameter: CGFloat = 168.0
    var isPreviewBlurred: Bool = false
    var isIntroMode: Bool = false

    private static let appleBlue = Color(red: 0.039, green: 0.518, blue: 1.0)    // #0A84FF
    private static let appleGreen = Color(red: 0.188, green: 0.820, blue: 0.345) // #30D158

    var body: some View {
        let targetPresentation = RingPresentation.target(
            stage: stage,
            fillState: fillState,
            cutoutDiameter: cutoutDiameter
        )

        ZStack {
            CleanRoomFortyEightTickRingView(
                fillTop: isIntroMode ? 0.0 : targetPresentation.fillTop,
                fillRight: isIntroMode ? 0.0 : targetPresentation.fillRight,
                fillBottom: isIntroMode ? 0.0 : targetPresentation.fillBottom,
                fillLeft: isIntroMode ? 0.0 : targetPresentation.fillLeft,
                rotationDegrees: isIntroMode ? 0.0 : targetPresentation.rotationDegrees,
                radius: 84.0,
                isCompleted: !isIntroMode && showCheckmark
            )
            .animation(CaptureConstants.ringUnifiedAnimation, value: targetPresentation)
            .animation(.easeInOut(duration: 0.25), value: isIntroMode)

            if isIntroMode {
                Image(systemName: "faceid")
                    .font(.system(size: 56, weight: .regular))
                    .foregroundStyle(Self.appleBlue)
                    .frame(width: 60, height: 60)
                    .transition(.opacity.combined(with: .scale(scale: 0.86)))
            }

            if !isIntroMode {
                CaptureCheckmarkView(
                    shouldShow: showCheckmark,
                    diameter: 66.0,
                    strokeColor: Self.appleGreen
                )
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Clean-Room 48-Tick Radial Progress Ring (`Canvas`)

private struct CleanRoomFortyEightTickRingView: View, Animatable {
    var fillTop: Double
    var fillRight: Double
    var fillBottom: Double
    var fillLeft: Double
    var rotationDegrees: Double
    var radius: CGFloat = 84.0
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

    private static let tickCount = 48
    private static let tickLength: CGFloat = 12.0
    private static let tickWidth: CGFloat = 2.5
    private static let activeGreen = Color(red: 0.188, green: 0.820, blue: 0.345) // #30D158

    var body: some View {
        let canvasSize = (radius + Self.tickLength * 0.5 + 4.0) * 2.0
        Canvas(opaque: false, colorMode: .linear, rendersAsynchronously: false) { context, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let innerRadius = radius - Self.tickLength * 0.5
            let outerRadiusBase = radius + Self.tickLength * 0.5
            let rotRad = rotationDegrees * .pi / 180.0
            let style = StrokeStyle(lineWidth: Self.tickWidth, lineCap: .round)

            for index in 0..<Self.tickCount {
                let progress = isCompleted ? 1.0 : tickFillValue(forIndex: index)
                let angleDeg = (Double(index) * (360.0 / Double(Self.tickCount))) - 90.0
                let angleRad = angleDeg * .pi / 180.0 + rotRad

                let outerRadius = outerRadiusBase + CGFloat(progress) * 1.5
                let start = CGPoint(
                    x: center.x + CGFloat(cos(angleRad)) * innerRadius,
                    y: center.y + CGFloat(sin(angleRad)) * innerRadius
                )
                let end = CGPoint(
                    x: center.x + CGFloat(cos(angleRad)) * outerRadius,
                    y: center.y + CGFloat(sin(angleRad)) * outerRadius
                )

                var tickPath = Path()
                tickPath.move(to: start)
                tickPath.addLine(to: end)

                if progress > 0.02 {
                    context.stroke(
                        tickPath,
                        with: .color(Self.activeGreen.opacity(0.45 + 0.55 * progress)),
                        style: style
                    )
                } else {
                    // Idle gray-white radial tick at alpha ~0.70 (adapts subtly in light/dark context).
                    context.stroke(
                        tickPath,
                        with: .color(Color.primary.opacity(0.70)),
                        style: style
                    )
                }
            }
        }
        .frame(width: canvasSize, height: canvasSize)
    }

    private func tickFillValue(forIndex index: Int) -> Double {
        // 48 ticks distributed clockwise across 4 quadrants (12 ticks each):
        //   Top:    42..47 and 0..5
        //   Right:  6..17
        //   Bottom: 18..29
        //   Left:   30..41
        let segmentFill: Double
        if index >= 42 || index <= 5 {
            segmentFill = fillTop
        } else if index <= 17 {
            segmentFill = fillRight
        } else if index <= 29 {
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
    var diameter: CGFloat = 66.0
    var strokeColor: Color = Color(red: 0.188, green: 0.820, blue: 0.345)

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
