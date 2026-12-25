// SPDX-License-Identifier: GPL-3.0-only
//
//  TutorialAnimationView.swift
//  RecognizeMe
//
//  100% clean-room SwiftUI animated Face ID tutorial icon replacing the removed
//  upstream proprietary Core Animation archive. Renders four crisp rounded corner
//  brackets, eyes, nose, and smile with gentle breathing & head-tilt motion.
//

import SwiftUI

struct TutorialAnimationView: View {
    var isAnimated: Bool = true
    var height: CGFloat = TutorialLayoutConstants.iconContainerHeight
    var dwellDuration: Duration = TutorialLayoutConstants.animationDwellDuration
    var staticPreviewState: String? = nil
    var packageURL: URL? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse: Bool = false

    private var iconSize: CGFloat {
        min(height * 0.72, 92.0)
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.green.opacity(pulse ? 0.22 : 0.12),
                            Color.clear,
                        ],
                        center: .center,
                        startRadius: iconSize * 0.12,
                        endRadius: iconSize * 0.85
                    )
                )
                .frame(width: iconSize * 1.5, height: iconSize * 1.5)

            Image(systemName: "faceid")
                .font(.system(size: iconSize * 0.76, weight: .regular))
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            Color(red: 0.204, green: 0.780, blue: 0.349),
                            Color(red: 0.141, green: 0.541, blue: 0.239),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .scaleEffect(pulse ? 1.05 : 0.98)
                .rotation3DEffect(
                    .degrees(pulse ? 6.0 : -6.0),
                    axis: (x: 0.0, y: 1.0, z: 0.0),
                    perspective: 0.45
                )
        }
        .frame(height: height)
        .accessibilityHidden(true)
        .onAppear {
            guard isAnimated, staticPreviewState == nil, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}
