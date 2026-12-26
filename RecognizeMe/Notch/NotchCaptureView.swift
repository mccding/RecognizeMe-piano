// SPDX-License-Identifier: GPL-3.0-only
//
//  NotchCaptureView.swift
//  RecognizeMe
//
//  The expanding pure-black Notch capture surface:
//    - Anchored seamlessly to the MacBook physical notch (or screen top bezel fallback)
//    - Rounded-rectangle live camera preview (`aspectFill`, NOT clipped to a circle,
//      sharing the single `AVCaptureSession` via `AVCaptureVideoPreviewLayer`)
//    - Circular cutout blur overlay (`VideoPreviewBlurMaskView`-style) + 4-segment circular ring
//      + completion checkmark inside the ring
//    - Guidance / feedback text centered directly below the rounded square inside the black panel
//    - Subtle top-right close button on the preview (hidden on `.saved` & snapshots) alongside Esc/⌘. cancellation
//

import AppKit
import AVFoundation
import QuartzCore
import SwiftUI

struct NotchCaptureView: View {
    let coordinator: CaptureCoordinator
    var language: AppLocaleOverride? = nil

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    var body: some View {
        let metrics = coordinator.notchMetrics
        let expanded = coordinator.isNotchExpanded
        let contentVisible = coordinator.isNotchContentVisible

        let currentBodyWidth = expanded ? metrics.expandedBodyWidth : metrics.collapsedWidth
        let currentHeight = expanded ? metrics.expandedHeight : metrics.collapsedHeight
        let currentEarRadius = expanded ? metrics.expandedEarRadius : metrics.collapsedEarRadius
        let currentBottomCorner = expanded ? metrics.expandedBottomCornerRadius : metrics.collapsedBottomCornerRadius

        let panelShape = NotchPanelShape(
            bodyWidth: currentBodyWidth,
            height: currentHeight,
            earRadius: currentEarRadius,
            bottomCornerRadius: currentBottomCorner
        )

        let isIntroMode = coordinator.isAwaitingSheetStart && coordinator.phase != .saved
        let isCompletedMode = (coordinator.phase == .saved)
        let isAligned = (coordinator.ringStage == .segmented
            || coordinator.ringStage == .connected
            || coordinator.ringStage == .contracted
            || coordinator.fillState.filledCount > 0)
        let isSavingWave = (coordinator.phase == .saving
            || coordinator.ringStage == .connected
            || coordinator.fillState.isAllFilled)
        let cameraCircleDiameter: CGFloat = 204.0

        // Centered pure-black #000000 continuous rounded-rectangle Face ID setup sheet (440x480 pt, r = 24 pt).
        ZStack(alignment: .center) {
            panelShape
                .fill(Color.black)
                .overlay(
                    panelShape
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75)
                )
                .shadow(
                    color: Color.black.opacity(expanded ? 0.45 : 0.0),
                    radius: 22,
                    x: 0,
                    y: 10
                )

            ZStack(alignment: .topLeading) {
                if isIntroMode {
                    // Stage 1: Intro (§04 `intro`)
                    VStack(spacing: 0) {
                        Spacer(minLength: 56)

                        ClassicFaceIDIntroGlyphView(
                            size: 98.0,
                            reduceMotion: accessibilityReduceMotion
                        )

                        Spacer(minLength: 28)

                        Text(L10n.string("enroll.sheet.introTitle", localeOverride: language))
                            .font(.system(size: 24.0, weight: .semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)

                        Spacer().frame(height: 14)

                        Text(L10n.string("enroll.sheet.introMessage", localeOverride: language))
                            .font(.system(size: 14.0, weight: .regular))
                            .foregroundStyle(ClassicFaceIDPalette.bodySecondary)
                            .multilineTextAlignment(.center)
                            .lineSpacing(4.0)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 368)

                        Spacer(minLength: 24)

                        ClassicPrimaryActionButton(
                            title: L10n.string("enroll.sheet.startButton", localeOverride: language)
                        ) {
                            withAnimation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.28)) {
                                coordinator.confirmSheetStart()
                            }
                        }
                        .padding(.horizontal, 32)
                        .padding(.bottom, 28)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
                } else if isCompletedMode {
                    // Stage 3: Completion (§04 `finish`)
                    VStack(spacing: 0) {
                        Spacer(minLength: 64)

                        ClassicCompletionCheckmarkView(
                            diameter: 118.0,
                            reduceMotion: accessibilityReduceMotion
                        )

                        Spacer(minLength: 30)

                        Text(L10n.string("enroll.sheet.completedTitle", localeOverride: language))
                            .font(.system(size: 24.0, weight: .semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)

                        Spacer(minLength: 28)

                        ClassicPrimaryActionButton(
                            title: L10n.string("enroll.complete.doneButton", localeOverride: language)
                        ) {
                            coordinator.dismissCompletedSheet()
                        }
                        .padding(.horizontal, 32)
                        .padding(.bottom, 28)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
                } else {
                    // Stage 2: Live camera scanning (§04 `capture` + real PianoCamera preview)
                    VStack(spacing: 0) {
                        Spacer().frame(height: 44)

                        NotchGuidanceTextView(
                            content: coordinator.resolvedGuidance(language: language)
                        )
                        .frame(maxWidth: 376, minHeight: 58, maxHeight: 68)
                        .padding(.horizontal, 28)

                        Spacer(minLength: 8)

                        ZStack {
                            let showingLiveVideo = (coordinator.previewLayer != nil && coordinator.hasLiveCameraFrame)

                            ZStack {
                                if !showingLiveVideo {
                                    WarmupPreviewBackdrop(isBlurred: false)
                                }

                                if let previewLayer = coordinator.previewLayer {
                                    VideoPreviewHostView(
                                        previewLayer: previewLayer,
                                        followDriver: coordinator.previewFollowDriver,
                                        zoomScale: 1.0,
                                        cornerRadius: cameraCircleDiameter * 0.5,
                                        reduceMotion: accessibilityReduceMotion,
                                        isBlurred: false
                                    )
                                    .opacity(coordinator.hasLiveCameraFrame ? 1.0 : 0.0)
                                    .animation(.easeOut(duration: 0.22), value: coordinator.hasLiveCameraFrame)
                                }
                            }
                            .frame(width: cameraCircleDiameter, height: cameraCircleDiameter)
                            .clipShape(Circle())

                            ClassicCornerReticleView(
                                radius: 108.0,
                                isAligned: isAligned,
                                reduceMotion: accessibilityReduceMotion
                            )

                            ClassicSeventyTwoTickRingView(
                                fillState: coordinator.fillState,
                                isAligned: isAligned,
                                isSavingWave: isSavingWave,
                                baseRadius: 109.0,
                                reduceMotion: accessibilityReduceMotion
                            )
                        }
                        .frame(width: metrics.previewSize, height: metrics.previewSize)

                        Spacer(minLength: 26)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
                }

                // Top-left blue "Cancel" text button (§04 `label('取消', 53, 74, 19, 400, '#2896ff')`)
                if !isCompletedMode && !coordinator.isCancellingCapture {
                    Button {
                        coordinator.cancelCapture(source: "sheet_cancel_button")
                    } label: {
                        Text(L10n.string("pane.dialog.cancelButton", localeOverride: language))
                            .font(.system(size: 14.5, weight: .regular))
                            .foregroundStyle(ClassicFaceIDPalette.cancelBlue)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 14)
                    .padding(.leading, 14)
                }
            }
            .frame(width: metrics.expandedBodyWidth, height: metrics.expandedHeight, alignment: .center)
            .opacity(contentVisible ? 1.0 : 0.0)
            .scaleEffect(contentVisible ? 1.0 : 0.94, anchor: .center)
            .clipShape(panelShape)
        }
        .frame(
            width: metrics.panelWindowFrame.width,
            height: metrics.panelWindowFrame.height,
            alignment: .center
        )
        .animation(
            expanded
                ? .spring(duration: 0.40, bounce: 0.0)
                : .spring(duration: 0.30, bounce: 0.0),
            value: expanded
        )
        .animation(
            contentVisible
                ? .easeOut(duration: 0.20)
                : .easeIn(duration: 0.14),
            value: contentVisible
        )
        .animation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.28), value: isIntroMode)
        .animation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.30), value: isCompletedMode)
    }
}

// MARK: - Full-Width Apple Blue Action Button (ported from §04 `action`)

private struct ClassicPrimaryActionButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15.0, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 44.0)
                .contentShape(RoundedRectangle(cornerRadius: 14.0, style: .continuous))
        }
        .buttonStyle(ClassicPrimaryButtonStyle())
    }
}

private struct ClassicPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 14.0, style: .continuous)
                    .fill(
                        configuration.isPressed
                            ? Color(red: 0x08 / 255.0, green: 0x6E / 255.0, blue: 0xD1 / 255.0)
                            : ClassicFaceIDPalette.appleBlue
                    )
            )
            .scaleEffect(configuration.isPressed ? 0.962 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Isolated Leaf Cancel Control Inside Notch Preview

private struct NotchCancelButton: View {
    let helpText: String
    let action: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(Color.black.opacity(isHovered ? 0.68 : 0.44))
                    .overlay(
                        Circle()
                            .strokeBorder(Color.white.opacity(isHovered ? 0.34 : 0.18), lineWidth: 0.75)
                    )
                    .frame(width: 26, height: 26)

                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(isHovered ? 0.96 : 0.78))
            }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .help(helpText)
        .accessibilityLabel(helpText)
    }
}

// MARK: - Live Video Preview Host

/// Hosts the externally provided `AVCaptureVideoPreviewLayer` with display-only Center Stage follow
/// (clipped strictly inside the rounded preview card) and applies CoreAnimation
/// `CAFilter("gaussianBlur")` (`inputNormalizeEdges = true`) when setup completes so the live
/// camera feed smoothly blurs behind the contracted Liquid Glass ring & checkmark.
struct VideoPreviewHostView: NSViewRepresentable {
    let previewLayer: AVCaptureVideoPreviewLayer
    var followDriver: EnrollmentPreviewFollowDriver? = nil
    var zoomScale: CGFloat = 1.0
    var cornerRadius: CGFloat = 28.0
    var reduceMotion: Bool = false
    var isBlurred: Bool = false

    func makeNSView(context: Context) -> VideoPreviewNSView {
        let view = VideoPreviewNSView()
        view.attach(
            previewLayer: previewLayer,
            followDriver: followDriver,
            zoomScale: zoomScale,
            cornerRadius: cornerRadius,
            reduceMotion: reduceMotion,
            isBlurred: isBlurred
        )
        return view
    }

    func updateNSView(_ nsView: VideoPreviewNSView, context: Context) {
        nsView.attach(
            previewLayer: previewLayer,
            followDriver: followDriver,
            zoomScale: zoomScale,
            cornerRadius: cornerRadius,
            reduceMotion: reduceMotion,
            isBlurred: isBlurred
        )
    }

    static func dismantleNSView(_ nsView: VideoPreviewNSView, coordinator: ()) {
        nsView.teardown()
    }
}

@MainActor
private final class PreviewFollowDisplayLinkProxy: NSObject {
    weak var owner: VideoPreviewNSView?

    @objc func handleDisplayLinkTick(_ link: CADisplayLink) {
        owner?.handleDisplayLinkTick()
    }
}

final class VideoPreviewNSView: NSView {
    private weak var hostedLayer: AVCaptureVideoPreviewLayer?
    private weak var followDriver: EnrollmentPreviewFollowDriver?
    private var baseZoomScale: CGFloat = 1.0
    private var cornerRadius: CGFloat = 28.0
    private var swiftUIReduceMotion: Bool = false
    private var isCurrentlyBlurred: Bool = false
    private let blurTargetRadius: Double = 13.0

    nonisolated(unsafe) private var displayLink: CADisplayLink?
    private var displayLinkProxy: PreviewFollowDisplayLinkProxy?
    nonisolated(unsafe) private var accessibilityObserver: NSObjectProtocol?
    private var lastAppliedBoundsSize: CGSize = .zero
    private var lastAppliedAffineTransform: CGAffineTransform? = nil

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        clipsToBounds = true
        layer?.backgroundColor = NSColor.black.cgColor
        configureBackingLayerClipping()
        observeAccessibilityOptions()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        displayLink?.invalidate()
        if let obs = accessibilityObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
    }

    override var isFlipped: Bool { false }

    func attach(
        previewLayer: AVCaptureVideoPreviewLayer,
        followDriver: EnrollmentPreviewFollowDriver? = nil,
        zoomScale: CGFloat,
        cornerRadius: CGFloat = 28.0,
        reduceMotion: Bool = false,
        isBlurred: Bool
    ) {
        let zoomChanged = self.baseZoomScale != zoomScale
        let cornerChanged = self.cornerRadius != cornerRadius
        self.baseZoomScale = zoomScale
        self.cornerRadius = cornerRadius
        self.swiftUIReduceMotion = reduceMotion
        if cornerChanged || layer?.cornerRadius != cornerRadius {
            configureBackingLayerClipping()
        }
        if accessibilityObserver == nil {
            observeAccessibilityOptions()
        }

        let layerChanged = hostedLayer !== previewLayer
        if layerChanged {
            if let oldLayer = hostedLayer {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                oldLayer.transform = CATransform3DIdentity
                CATransaction.commit()
                oldLayer.removeFromSuperlayer()
            }
            previewLayer.removeFromSuperlayer()
            previewLayer.videoGravity = .resizeAspectFill
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            previewLayer.transform = CATransform3DIdentity
            CATransaction.commit()
            layer?.addSublayer(previewLayer)
            hostedLayer = previewLayer
            lastAppliedBoundsSize = .zero
            lastAppliedAffineTransform = nil
            isCurrentlyBlurred = false
            applyBlur(isBlurred, animated: false)
        } else if isBlurred != isCurrentlyBlurred {
            applyBlur(isBlurred, animated: true)
        }

        if self.followDriver !== followDriver {
            self.followDriver?.unbind(owner: self)
            self.followDriver = followDriver
            followDriver?.bind(owner: self) { [weak self] in
                self?.syncFollowState()
            }
        }

        syncReduceMotionState()

        if layerChanged || zoomChanged {
            needsLayout = true
        }
        syncFollowState()
    }

    func teardown() {
        stopDisplayLink()
        followDriver?.unbind(owner: self)
        followDriver = nil
        if let obs = accessibilityObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            accessibilityObserver = nil
        }
        if let hostedLayer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            hostedLayer.transform = CATransform3DIdentity
            CATransaction.commit()
        }
        hostedLayer = nil
        lastAppliedBoundsSize = .zero
        lastAppliedAffineTransform = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncFollowState()
    }

    private func observeAccessibilityOptions() {
        accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.syncReduceMotionState()
                self.syncFollowState()
            }
        }
    }

    private var effectiveReduceMotion: Bool {
        swiftUIReduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func syncReduceMotionState() {
        followDriver?.setReduceMotion(effectiveReduceMotion)
    }

    private func syncFollowState() {
        applyCurrentTransform(forceLayout: false)
        guard let driver = followDriver,
              !effectiveReduceMotion,
              window != nil,
              !driver.isSettled else {
            stopDisplayLink()
            return
        }
        startDisplayLinkIfNeeded()
    }

    private func startDisplayLinkIfNeeded() {
        guard displayLink == nil, window != nil else { return }
        followDriver?.markDisplayLinkStarted(at: CACurrentMediaTime())
        let proxy = PreviewFollowDisplayLinkProxy()
        proxy.owner = self
        let link = self.displayLink(
            target: proxy,
            selector: #selector(PreviewFollowDisplayLinkProxy.handleDisplayLinkTick(_:))
        )
        link.add(to: .main, forMode: .common)
        self.displayLinkProxy = proxy
        self.displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
        displayLinkProxy = nil
    }

    fileprivate func handleDisplayLinkTick() {
        guard let driver = followDriver, !effectiveReduceMotion else {
            stopDisplayLink()
            applyCurrentTransform(forceLayout: false)
            return
        }
        _ = driver.advance(to: CACurrentMediaTime())
        applyCurrentTransform(forceLayout: false)
        if driver.isSettled {
            stopDisplayLink()
        }
    }

    private func applyBlur(_ blurred: Bool, animated: Bool) {
        isCurrentlyBlurred = blurred
        guard let targetLayer = hostedLayer ?? layer else { return }

        let targetRadius: Double = blurred ? blurTargetRadius : 0.0
        let startRadius: Double = blurred ? 0.0 : blurTargetRadius

        // Use CoreAnimation `CAFilter("gaussianBlur")` with `inputNormalizeEdges = true`
        // for edge-artifact-free GPU blur on the live AVCaptureVideoPreviewLayer.
        if let filter = Self.makeGaussianBlurFilter(initialRadius: animated ? startRadius : targetRadius) {
            if targetLayer.filters == nil || targetLayer.filters?.isEmpty == true {
                targetLayer.filters = [filter]
            }
            if animated {
                let anim = CABasicAnimation(keyPath: "filters.gaussianBlur.inputRadius")
                anim.fromValue = startRadius
                anim.toValue = targetRadius
                anim.duration = 0.44
                anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                targetLayer.add(anim, forKey: "previewGaussianBlur")
            }
            targetLayer.setValue(targetRadius, forKeyPath: "filters.gaussianBlur.inputRadius")
            if !blurred && !animated {
                targetLayer.filters = nil
            }
        }
    }

    private static func makeGaussianBlurFilter(initialRadius: Double) -> NSObject? {
        guard let cls = NSClassFromString("CAFilter") as? NSObject.Type else { return nil }
        let selector = NSSelectorFromString("filterWithType:")
        guard cls.responds(to: selector),
              let unmanaged = cls.perform(selector, with: "gaussianBlur"),
              let filter = unmanaged.takeUnretainedValue() as? NSObject else {
            return nil
        }
        filter.setValue("gaussianBlur", forKey: "name")
        filter.setValue(initialRadius, forKey: "inputRadius")
        filter.setValue(true, forKey: "inputNormalizeEdges")
        return filter
    }

    override func layout() {
        super.layout()
        configureBackingLayerClipping()
        applyCurrentTransform(forceLayout: true)
    }

    private func configureBackingLayerClipping() {
        layer?.masksToBounds = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
    }

    private func applyCurrentTransform(forceLayout: Bool) {
        guard let previewLayer = hostedLayer else { return }
        let b = bounds
        guard b.width > 0, b.height > 0 else { return }

        let baseZoom = max(1.0, baseZoomScale)
        let followTransform: EnrollmentPreviewFollowTransform
        if effectiveReduceMotion {
            followTransform = EnrollmentPreviewFollowTransform(zoom: baseZoom, offset: .zero)
        } else if let driver = followDriver {
            let raw = driver.currentTransform
            followTransform = EnrollmentPreviewFollowTransform(
                zoom: max(baseZoom, raw.zoom),
                offset: raw.offset
            )
        } else {
            followTransform = EnrollmentPreviewFollowTransform(zoom: baseZoom, offset: .zero)
        }

        let isFlippedGeometry = layer?.isGeometryFlipped ?? false
        let affine = followTransform.layerAffineTransform(in: b, isGeometryFlipped: isFlippedGeometry)
        let needsMirrorFix = previewLayer.connection.map {
            $0.isVideoMirroringSupported && !$0.isVideoMirrored
        } ?? false

        if !forceLayout && !needsMirrorFix && b.size == lastAppliedBoundsSize && affine == lastAppliedAffineTransform {
            return
        }

        lastAppliedBoundsSize = b.size
        lastAppliedAffineTransform = affine

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if previewLayer.anchorPoint != CGPoint(x: 0.5, y: 0.5) {
            previewLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        }
        let targetBounds = CGRect(origin: .zero, size: b.size)
        if previewLayer.bounds != targetBounds {
            previewLayer.bounds = targetBounds
        }
        let targetPosition = CGPoint(x: b.midX, y: b.midY)
        if previewLayer.position != targetPosition {
            previewLayer.position = targetPosition
        }
        previewLayer.setAffineTransform(affine)
        if let connection = previewLayer.connection,
           connection.isVideoMirroringSupported,
           !connection.isVideoMirrored {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        CATransaction.commit()
    }
}

// MARK: - Guidance / Feedback Text Area

private struct NotchGuidanceTextView: View {
    let content: GuidanceDisplayContent

    var body: some View {
        VStack(alignment: .center, spacing: 5) {
            if let title = content.title {
                Text(title)
                    .font(.system(size: 19.0, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let subtitle = content.subtitle {
                Text(subtitle)
                    .font(.system(
                        size: content.title == nil ? 16.0 : 13.5,
                        weight: content.title == nil ? .medium : .regular
                    ))
                    .foregroundStyle(content.title == nil ? .white : ClassicFaceIDPalette.captionSoft)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .id(content)
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.22), value: content)
    }
}

// MARK: - Warm-up Preview Backdrop (§04 deep blue-black radial gradient, zero white/gray flash)

private struct WarmupPreviewBackdrop: View {
    let isBlurred: Bool

    var body: some View {
        RadialGradient(
            stops: [
                .init(color: Color(red: 0x16 / 255.0, green: 0x23 / 255.0, blue: 0x37 / 255.0), location: 0.0),
                .init(color: Color(red: 0x09 / 255.0, green: 0x0E / 255.0, blue: 0x17 / 255.0), location: 0.77),
                .init(color: Color(red: 0x04 / 255.0, green: 0x05 / 255.0, blue: 0x08 / 255.0), location: 1.0),
            ],
            center: .center,
            startRadius: 0,
            endRadius: 112
        )
        .blur(radius: isBlurred ? 11.5 : 0.0)
        .scaleEffect(isBlurred ? 1.07 : 1.0)
        .animation(.easeInOut(duration: 0.44), value: isBlurred)
    }
}
