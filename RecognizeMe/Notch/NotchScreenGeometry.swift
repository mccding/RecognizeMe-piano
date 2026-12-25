// SPDX-License-Identifier: GPL-3.0-only
//
//  NotchScreenGeometry.swift
//  RecognizeMe
//
//  Computes centered frosted modal sheet geometry (440x380 pt, r = 24 pt) matching
//  the native macOS Face ID enrollment dialog layout.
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
        let expandedHeight: CGFloat = 380.0
        let expandedEarRadius: CGFloat = 0.0
        let expandedBottomCornerRadius: CGFloat = 24.0

        // 48-tick ring has radius ~84 pt (outer ~180 pt); circular preview nests cleanly inside.
        let previewSize: CGFloat = 188.0
        let previewCornerRadius: CGFloat = 94.0
        let topCameraClearance: CGFloat = 34.0
        let guidanceAreaHeight: CGFloat = 86.0

        let shadowHorizontalPadding: CGFloat = 34.0
        let shadowBottomPadding: CGFloat = 34.0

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
