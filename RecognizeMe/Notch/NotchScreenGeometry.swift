// SPDX-License-Identifier: GPL-3.0-only
//
//  NotchScreenGeometry.swift
//  RecognizeMe
//
//  Computes centered pure-black Face ID enrollment modal geometry (440x480 pt, r = 24 pt)
//  matching the classic Face ID setup layout (FaceID-Classic-Source.md §04).
//

import AppKit
import CoreGraphics

struct NotchPanelMetrics: Equatable, Sendable {
    enum DisplayAnchorKind: Equatable, Sendable {
        case physicalNotch
        case topEdgeFallback
    }

    let anchorKind: DisplayAnchorKind
    let screenFrame: CGRect

    let collapsedWidth: CGFloat
    let collapsedHeight: CGFloat
    let collapsedBottomCornerRadius: CGFloat
    let collapsedEarRadius: CGFloat

    let expandedBodyWidth: CGFloat
    let expandedHeight: CGFloat
    let expandedBottomCornerRadius: CGFloat
    let expandedEarRadius: CGFloat

    let topCameraClearance: CGFloat
    let previewSize: CGFloat
    let previewCornerRadius: CGFloat
    let guidanceAreaHeight: CGFloat

    let panelWindowFrame: CGRect
    let shadowHorizontalPadding: CGFloat
    let shadowBottomPadding: CGFloat

    @MainActor
    static func resolve(for screen: NSScreen?) -> NotchPanelMetrics {
        let targetScreen = LockScreenIslandMetrics.preferredTargetScreen(explicit: screen)
            ?? screen
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let screenFrame = targetScreen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)

        let expandedBodyWidth: CGFloat = 440.0
        let expandedHeight: CGFloat = 480.0
        let expandedEarRadius: CGFloat = 0.0
        let expandedBottomCornerRadius: CGFloat = 24.0

        // 72-tick radial wave ring has base radius 108 pt (outer pulse ~256 pt dia);
        // circular live camera window (206 pt dia) nests cleanly inside.
        let previewSize: CGFloat = 264.0
        let previewCornerRadius: CGFloat = 103.0
        let topCameraClearance: CGFloat = 24.0
        let guidanceAreaHeight: CGFloat = 64.0

        let shadowHorizontalPadding: CGFloat = 28.0
        let shadowBottomPadding: CGFloat = 28.0

        let windowWidth = expandedBodyWidth + shadowHorizontalPadding * 2.0
        let windowHeight = expandedHeight + shadowBottomPadding * 2.0
        let windowOriginX = round(screenFrame.midX - windowWidth * 0.5)
        let windowOriginY = round(screenFrame.midY - windowHeight * 0.5)

        return NotchPanelMetrics(
            anchorKind: .topEdgeFallback,
            screenFrame: screenFrame,
            collapsedWidth: expandedBodyWidth * 0.94,
            collapsedHeight: expandedHeight * 0.94,
            collapsedBottomCornerRadius: 24.0,
            collapsedEarRadius: 0.0,
            expandedBodyWidth: expandedBodyWidth,
            expandedHeight: expandedHeight,
            expandedBottomCornerRadius: expandedBottomCornerRadius,
            expandedEarRadius: expandedEarRadius,
            topCameraClearance: topCameraClearance,
            previewSize: previewSize,
            previewCornerRadius: previewCornerRadius,
            guidanceAreaHeight: guidanceAreaHeight,
            panelWindowFrame: CGRect(x: windowOriginX, y: windowOriginY, width: windowWidth, height: windowHeight),
            shadowHorizontalPadding: shadowHorizontalPadding,
            shadowBottomPadding: shadowBottomPadding
        )
    }
}
