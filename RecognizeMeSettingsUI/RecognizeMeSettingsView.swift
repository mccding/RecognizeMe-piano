// SPDX-License-Identifier: GPL-3.0-only
//
//  RecognizeMeSettingsView.swift
//  RecognizeMeSettingsUI
//
//  Minimal Apple-native "Face ID" settings view (1:1 match to native macOS System Settings):
//    - Borderless header: transparent bright green `faceid` (40x40 pt) + bold "Face ID" + 1-line subtitle
//    - Unenrolled state: single clean row ("Face ID is not set up" + capsule "Set Up Face ID…")
//    - Enrolled state: clean Face ID slot(s) + Alternate Appearance / Reset capsules + single "Unlock Mac" toggle
//
//  Advanced settings (Launch at Login, lock-screen unlock defaults, password escrow,
//  ambient light, permissions, diagnostics) are managed automatically in the background
//  with zero clutter in the main settings pane.
//

import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class SettingsLayoutState {
    var isInnerScrollDisabled: Bool
    @ObservationIgnored var onMeasuredHeightChange: ((CGFloat) -> Void)?

    init(isInnerScrollDisabled: Bool = true) {
        self.isInnerScrollDisabled = isInnerScrollDisabled
    }
}

struct RecognizeMeSettingsView: View {
    @Bindable var model: SettingsViewModel
    let layoutState: SettingsLayoutState

    private var pendingDeleteFace: EnrolledFaceSlotSnapshot? {
        if case .deleteFace(let face) = model.pendingConfirmation {
            return face
        }
        return nil
    }

    var body: some View {
        Form {
            FaceIDHeaderSectionView()

            if let activationNotice = model.activationNotice,
               let message = model.activationNoticeMessage,
               activationNotice != .escrowReadFailed,
               activationNotice != .calibrationUnavailable,
               (activationNotice != .agentStopped || model.enrolledCount > 0) {
                ActivationNoticeSectionView(model: model, notice: activationNotice, message: message)
            }

            FaceEnrollmentSectionView(model: model)
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .scrollDisabled(layoutState.isInnerScrollDisabled)
        .onScrollGeometryChange(for: CGFloat.self) { geo in
            geo.contentSize.height
        } action: { _, newHeight in
            layoutState.onMeasuredHeightChange?(newHeight)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.clear)
        .alert(
            deleteFaceDialogTitle,
            isPresented: $model.isDeleteFaceConfirmPresented
        ) {
            if let face = pendingDeleteFace {
                Button(deleteFaceDialogButtonTitle(for: face), role: .destructive) {
                    model.deleteFace(face)
                }
            }
            Button(L10n.string("pane.dialog.cancelButton"), role: .cancel) {}
        } message: {
            Text(deleteFaceDialogMessage)
        }
    }

    private var deleteFaceDialogTitle: String {
        guard let face = pendingDeleteFace else {
            return L10n.string("pane.dialog.removeFace.fallbackTitle")
        }
        switch face.role {
        case .primary:
            return L10n.string("pane.dialog.removeFace.primaryTitle")
        case .alternate:
            return L10n.string("pane.dialog.removeFace.alternateTitle")
        }
    }

    private func deleteFaceDialogButtonTitle(for face: EnrolledFaceSlotSnapshot) -> String {
        switch face.role {
        case .primary:
            return L10n.string("pane.dialog.removeFace.primaryConfirmButton")
        case .alternate:
            return L10n.string("pane.dialog.removeFace.alternateConfirmButton")
        }
    }

    private var deleteFaceDialogMessage: String {
        guard let face = pendingDeleteFace else {
            return L10n.string("pane.dialog.removeTemplates.message")
        }
        switch face.role {
        case .alternate:
            return L10n.string("pane.dialog.removeFace.alternateMessage")
        case .primary:
            if model.enrolledCount > 1 {
                return L10n.string("pane.dialog.removeFace.primaryPromotesAlternateMessage")
            }
            return L10n.string("pane.dialog.removeTemplates.message")
        }
    }
}

// MARK: - Minimal Borderless Header (Transparent Bright Green 40x40 `faceid`)

private struct FaceIDHeaderSectionView: View {
    private static let appleGreen = Color(red: 0.188, green: 0.820, blue: 0.345) // #30D158

    var body: some View {
        Section {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: "faceid")
                    .font(.system(size: 38, weight: .regular))
                    .foregroundStyle(Self.appleGreen)
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.string("pane.header.title"))
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.primary)

                    Text(L10n.string("pane.header.securityDisclosure"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 6, leading: 2, bottom: 4, trailing: 2))
        }
    }
}

// MARK: - Minimal Recovery Notice (Hidden During Normal Operation)

private struct ActivationNoticeSectionView: View {
    let model: SettingsViewModel
    let notice: SettingsViewModel.ActivationNotice
    let message: String

    var body: some View {
        Section {
            LabeledContent {
                switch notice {
                case .agentStopped:
                    Button(L10n.string("pane.activation.startAgentButton")) {
                        model.startResidentAgent()
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .fixedSize()
                case .vaultUnavailable:
                    Button(L10n.string("enroll.action.tryAgain")) {
                        model.retryVaultLoad()
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .disabled(model.isRetryingVault)
                    .fixedSize()
                case .lockedOut:
                    Button(L10n.string("pane.security.lockoutResetButton")) {
                        model.resetLockout()
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .disabled(model.isResettingLockout)
                    .fixedSize()
                case .escrowReadFailed, .calibrationUnavailable:
                    EmptyView()
                }
            } label: {
                Label {
                    Text(message)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
        }
    }
}

// MARK: - Minimal Core Card (Unenrolled Single Row / Enrolled Actions + Unlock Toggle)

private struct FaceEnrollmentSectionView: View {
    @Bindable var model: SettingsViewModel

    private var primaryFace: EnrolledFaceSlotSnapshot? {
        model.enrolledFaces.first(where: { $0.role == .primary }) ?? model.enrolledFaces.first
    }

    private var alternateFace: EnrolledFaceSlotSnapshot? {
        model.enrolledFaces.first(where: { $0.role == .alternate })
    }

    var body: some View {
        if model.isVaultUnavailable {
            Section {
                LabeledContent {
                    Button(L10n.string("enroll.action.tryAgain")) {
                        model.retryVaultLoad()
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .disabled(model.isRetryingVault)
                    .fixedSize()
                } label: {
                    Text(L10n.string("pane.face.vaultUnavailable"))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else if model.enrolledCount == 0 {
            Section {
                LabeledContent {
                    Button(L10n.string("pane.face.setUpButtonEllipsis")) {
                        model.openSetupWindow()
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .disabled(!model.canOfferEnrollment)
                    .fixedSize()
                } label: {
                    Text(L10n.string("pane.face.notSetUp"))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else {
            Section {
                HStack(alignment: .top, spacing: 36) {
                    Spacer(minLength: 0)

                    ForEach(model.enrolledFaces.prefix(RecognizeMeSharedPaths.maxEnrolledFaces)) { face in
                        let isAlternate = (face.role == .alternate)
                        EnrolledFaceSlotView(
                            title: isAlternate
                                ? L10n.string("pane.face.alternateSlotTitle")
                                : L10n.string("pane.face.primarySlotTitle"),
                            helpText: L10n.string("pane.face.slotHelp"),
                            removeHelpText: isAlternate
                                ? L10n.string("pane.face.removeAlternateHelp")
                                : L10n.string("pane.face.removePrimaryHelp"),
                            onReenroll: { model.openReenrollFace(face) },
                            onRequestDelete: { model.pendingConfirmation = .deleteFace(face) }
                        )
                        .contextMenu {
                            Button(
                                isAlternate
                                    ? L10n.string("pane.face.reenrollAlternateMenu")
                                    : L10n.string("pane.face.reenrollPrimaryMenu")
                            ) {
                                model.openReenrollFace(face)
                            }
                            Divider()
                            Button(
                                isAlternate
                                    ? L10n.string("pane.face.removeAlternateMenu")
                                    : L10n.string("pane.face.removePrimaryMenu"),
                                role: .destructive
                            ) {
                                model.pendingConfirmation = .deleteFace(face)
                            }
                        }
                    }

                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)

                if model.canOfferEnrollment && model.canAddAlternateFace {
                    LabeledContent {
                        Button(L10n.string("pane.face.addAlternateFace")) {
                            model.openAddAlternateFace()
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .fixedSize()
                    } label: {
                        Text(L10n.string("pane.face.alternateAppearanceAction"))
                            .foregroundStyle(.primary)
                    }
                }

                if let resetTarget = alternateFace ?? primaryFace {
                    LabeledContent {
                        Button(L10n.string("pane.face.resetAction"), role: .destructive) {
                            model.pendingConfirmation = .deleteFace(resetTarget)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .fixedSize()
                    } label: {
                        Text(L10n.string("pane.face.resetRowLabel"))
                            .foregroundStyle(.primary)
                    }
                }
            }

            Section {
                Toggle(L10n.string("pane.face.unlockToggle"), isOn: $model.agentEnabledSetting)
            } footer: {
                HStack(spacing: 4) {
                    Text("Xiaomi Pad 8 Pro · by mccding")
                    Text("·")
                    if let url = URL(string: "https://github.com/mccding/Snapdragon8Elite-Hackintosh") {
                        Link("Snapdragon8Elite-Hackintosh", destination: url)
                    } else {
                        Text("Snapdragon8Elite-Hackintosh")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Isolated Leaf Hover Slot

private struct EnrolledFaceSlotView: View {
    let title: String
    let helpText: String
    let removeHelpText: String
    let onReenroll: () -> Void
    let onRequestDelete: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        VStack(spacing: 7) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "faceid")
                    .font(.system(size: 28, weight: .regular))
                    .foregroundStyle(Color(red: 0.188, green: 0.820, blue: 0.345))
                    .frame(width: 44, height: 44)
                    .background(
                        Circle()
                            .fill(Color.green.opacity(isHovered ? 0.18 : 0.11))
                    )

                if isHovered {
                    Button(action: onRequestDelete) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .offset(x: 4, y: -4)
                    .help(removeHelpText)
                }
            }

            Text(title)
                .font(.subheadline)
                .foregroundStyle(.primary.opacity(0.88))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
        }
        .onTapGesture(perform: onReenroll)
        .help(helpText)
    }
}
