// SPDX-License-Identifier: GPL-3.0-only
//
//  NotchPanelShape.swift
//  RecognizeMe
//
//  Clean-room centered continuous rounded-rectangle sheet silhouette.
//  Replaces the upstream top-edge black notch ears with a native macOS modal card shape
//  for non-notch displays such as Xiaomi Pad 8 Pro.
//

import SwiftUI

nonisolated struct NotchPanelShape: InsettableShape {
    var bodyWidth: CGFloat
    var height: CGFloat
    var earRadius: CGFloat
    var bottomCornerRadius: CGFloat
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> some InsettableShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get {
            AnimatablePair(
                AnimatablePair(bodyWidth, height),
                AnimatablePair(earRadius, bottomCornerRadius)
            )
        }
        set {
            bodyWidth = newValue.first.first
            height = newValue.first.second
            earRadius = newValue.second.first
            bottomCornerRadius = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        _ = earRadius
        let clampedW = max(12.0, min(bodyWidth, rect.width))
        let clampedH = max(12.0, min(height, rect.height))
        let cornerR = max(0.0, min(bottomCornerRadius, min(clampedW, clampedH) * 0.5))
        let cardRect = CGRect(
            x: rect.midX - clampedW * 0.5,
            y: rect.midY - clampedH * 0.5,
            width: clampedW,
            height: clampedH
        )
        let rawInsetRect = cardRect.insetBy(dx: insetAmount, dy: insetAmount)
        let insetW = max(1.0, rawInsetRect.width)
        let insetH = max(1.0, rawInsetRect.height)
        let insetRect = CGRect(
            x: cardRect.midX - insetW * 0.5,
            y: cardRect.midY - insetH * 0.5,
            width: insetW,
            height: insetH
        )
        let insetCornerR = max(0.0, min(cornerR - insetAmount, min(insetW, insetH) * 0.5))
        return Path(roundedRect: insetRect, cornerRadius: insetCornerR, style: .continuous)
    }
}
