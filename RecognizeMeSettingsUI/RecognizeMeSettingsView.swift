// SPDX-License-Identifier: GPL-3.0-only
//
//  RecognizeMeSettingsView.swift
//  RecognizeMeSettingsUI
//
//  Single-source-of-truth native macOS Settings view shared by BOTH settings hosts:
//    - Host A: `RecognizeMe.prefPane` inside macOS System Settings (`500 pt` width)
//    - Host B: `/Applications/RecognizeMe Settings.app` standalone window
//
//  Minimal Apple-native "Face ID" hierarchy:
//    - Borderless header: transparent bright green `faceid` (40x40 pt) + bold "Face ID" + 1-line subtitle
//    - Enrollment card:
//        * Unenrolled: single clean row ("Face ID is not set up" + capsule "Set Up Face ID…")
//        * Enrolled: compact status slots + Alternate Appearance / Reset / Login Password rows
//    - "Use Face ID For": native toggles
//    - "Attention & Ambient Light" (collapsed by default)
//    - "Permissions & Diagnostics" (collapsed by default)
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
    @State private var isAttentionExpanded: Bool = false
    @State private var isDiagnosticsExpanded: Bool = false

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
               let message = model.activationNoticeMessage {
                ActivationNoticeSectionView(model: model, notice: activationNotice, message: message)
            }

            FaceEnrollmentSectionView(model: model)
            UseFaceIDForSectionView(model: model)
            AttentionAndLightSectionView(model: model, isExpanded: $isAttentionExpanded)
            PermissionsAndDiagnosticsSectionView(model: model, isExpanded: $isDiagnosticsExpanded)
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
            L10n.string("pane.dialog.uninstall.title"),
            isPresented: $model.isUninstallConfirmPresented
        ) {
            Button(model.uninstallConfirmButtonTitle, role: .destructive) {
                model.executeOrderedUninstall()
            }
            Button(L10n.string("pane.dialog.cancelButton"), role: .cancel) {}
        } message: {
            Text(model.uninstallConfirmMessage)
        }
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
        .alert(
            L10n.string("pane.dialog.removePassword.title"),
            isPresented: $model.isRemovePasswordConfirmPresented
        ) {
            Button(L10n.string("pane.dialog.removePassword.confirmButton"), role: .destructive) {
                model.clearEscrowSecret()
            }
            Button(L10n.string("pane.dialog.cancelButton"), role: .cancel) {}
        } message: {
            Text(L10n.string("pane.dialog.removePassword.message"))
        }
    }

    // MARK: - Confirmation Dialog Copy Helpers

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

// MARK: - Activation Notice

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
                    .fixedSize()
                case .vaultUnavailable:
                    Button(L10n.string("enroll.action.tryAgain")) {
                        model.retryVaultLoad()
                    }
                    .disabled(model.isRetryingVault)
                    .fixedSize()
                case .lockedOut:
                    Button(L10n.string("pane.security.lockoutResetButton")) {
                        model.resetLockout()
                    }
                    .disabled(model.isResettingLockout)
                    .fixedSize()
                case .escrowReadFailed:
                    Button(L10n.string("pane.password.changeButton")) {
                        model.openPasscodeSetup()
                    }
                    .fixedSize()
                case .calibrationUnavailable:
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

// MARK: - Enrollment Card (Ultra-Clean Unenrolled Row / Compact Enrolled Controls)

private struct FaceEnrollmentSectionView: View {
    let model: SettingsViewModel

    private var primaryFace: EnrolledFaceSlotSnapshot? {
        model.enrolledFaces.first(where: { $0.role == .primary }) ?? model.enrolledFaces.first
    }

    private var alternateFace: EnrolledFaceSlotSnapshot? {
        model.enrolledFaces.first(where: { $0.role == .alternate })
    }

    var body: some View {
        Section {
            if model.isVaultUnavailable {
                LabeledContent {
                    Button(L10n.string("enroll.action.tryAgain")) {
                        model.retryVaultLoad()
                    }
                    .disabled(model.isRetryingVault)
                    .fixedSize()
                } label: {
                    Text(L10n.string("pane.face.vaultUnavailable"))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if model.enrolledCount == 0 {
                // Minimal single-row unenrolled card matching native macOS Face ID layout.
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
            } else {
                // Enrolled state: clean centered Face ID slots + alternate/reset actions.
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
                            if face.hasDynamicObservations {
                                Button(L10n.string("pane.face.restoreOriginalMenu")) {
                                    model.rollbackEvolution(for: face.userID)
                                }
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

                    if model.canOfferEnrollment && model.canAddAlternateFace {
                        AddFaceSlotView(
                            title: L10n.string("pane.face.addAlternateFace"),
                            action: { model.openAddAlternateFace() }
                        )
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
                        Label(L10n.string("pane.face.alternateAppearanceAction"), systemImage: "person.badge.plus")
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
                        Label(L10n.string("pane.face.resetRowLabel"), systemImage: "arrow.counterclockwise")
                            .foregroundStyle(.primary)
                    }
                }
            }

            if model.enrolledCount > 0 || !model.hasEscrowedSecret {
                LabeledContent {
                    HStack(spacing: 8) {
                        if model.hasEscrowedSecret {
                            Button(L10n.string("pane.password.changeButton")) {
                                model.openPasscodeSetup()
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .fixedSize()
                            Button(L10n.string("pane.password.removeButton")) {
                                model.pendingConfirmation = .removePassword
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .fixedSize()
                        } else {
                            Button(L10n.string("pane.password.setUpButton")) {
                                model.openPasscodeSetup()
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .fixedSize()
                        }
                    }
                } label: {
                    if model.hasEscrowedSecret {
                        Label(L10n.string("pane.password.statusSaved"), systemImage: "key.fill")
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Label {
                            Text(L10n.string("pane.password.statusNotSaved"))
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
        } footer: {
            if model.enrolledCount > RecognizeMeSharedPaths.maxEnrolledFaces {
                Text(L10n.format("pane.face.subtitleDuplicate", Int64(model.enrolledCount)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(L10n.string("pane.face.subtitle"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Use Face ID For

private struct UseFaceIDForSectionView: View {
    @Bindable var model: SettingsViewModel

    var body: some View {
        Section {
            Toggle(isOn: $model.agentEnabledSetting) {
                Label(L10n.string("pane.face.unlockToggle"), systemImage: "lock.open.fill")
            }

            Toggle(isOn: $model.delayUnlockAfterLockSetting) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("pane.face.delayUnlockToggle"))
                    Text(L10n.string("pane.face.delayUnlockSubtitle"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .disabled(!model.settings.agentEnabled)

            if model.loginItemState == "requiresApproval" {
                LabeledContent {
                    HStack(spacing: 8) {
                        Button(L10n.string("pane.face.openLoginItemsButton")) {
                            model.openLoginItemsSettings()
                        }
                        .controlSize(.small)
                        .fixedSize()

                        Toggle(
                            L10n.string("pane.face.loginItemToggle"),
                            isOn: $model.loginItemEnabledSetting
                        )
                        .labelsHidden()
                    }
                } label: {
                    Label(L10n.string("pane.face.loginItemToggle"), systemImage: "power.circle")
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Toggle(isOn: $model.loginItemEnabledSetting) {
                    Label(L10n.string("pane.face.loginItemToggle"), systemImage: "power.circle")
                }
            }
        } header: {
            Text(L10n.string("pane.useFor.sectionTitle"))
        }
    }
}

// MARK: - Attention & Ambient Light (Collapsed by Default)

private struct AttentionAndLightSectionView: View {
    @Bindable var model: SettingsViewModel
    @Binding var isExpanded: Bool

    private func evolutionRowLabel(for face: EnrolledFaceSlotSnapshot) -> String {
        if model.enrolledFaces.count <= 1 {
            return L10n.string("pane.face.evolvedTemplateLabel")
        }
        switch face.role {
        case .primary:
            return L10n.string("pane.face.primaryEvolutionLabel")
        case .alternate:
            return L10n.string("pane.face.alternateEvolutionLabel")
        }
    }

    var body: some View {
        Section {
            DisclosureGroup(isExpanded: $isExpanded) {
                Picker(selection: $model.unlockDistanceSetting) {
                    Text(L10n.string("pane.face.unlockDistanceClose")).tag(UnlockDistancePreset.close)
                    Text(L10n.string("pane.face.unlockDistanceNormal")).tag(UnlockDistancePreset.normal)
                    Text(L10n.string("pane.face.unlockDistanceAny")).tag(UnlockDistancePreset.any)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(L10n.string("pane.face.unlockDistanceLabel"), systemImage: "eye.fill")
                        Text(L10n.string("pane.face.unlockDistanceSubtitle"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .disabled(!model.settings.agentEnabled)

                Toggle(isOn: $model.edgeLightEnabledSetting) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(L10n.string("pane.face.edgeLightToggle"), systemImage: "sun.max.fill")
                        Text(L10n.string("pane.face.edgeLightSubtitle"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .disabled(!model.settings.agentEnabled)

                Toggle(isOn: $model.templateEvolutionEnabledSetting) {
                    Label(L10n.string("pane.face.evolutionToggle"), systemImage: "sparkles")
                }

                if !model.dynamicFaces.isEmpty {
                    ForEach(model.dynamicFaces) { face in
                        LabeledContent {
                            HStack(spacing: 8) {
                                Text(verbatim: "\(face.totalDynamicCount)/\(face.maxDynamicObservations)")
                                    .foregroundStyle(Color.secondary)
                                    .fixedSize()

                                Button(L10n.string("pane.face.restoreOriginalButton")) {
                                    model.rollbackEvolution(for: face.userID)
                                }
                                .fixedSize()
                            }
                        } label: {
                            Text(evolutionRowLabel(for: face))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else if model.hasDynamicObservations {
                    LabeledContent {
                        HStack(spacing: 8) {
                            if model.totalDynamicObservationCount > 0 {
                                Text(verbatim: "\(model.totalDynamicObservationCount)/\(model.maxDynamicObservations)")
                                    .foregroundStyle(Color.secondary)
                                    .fixedSize()
                            }

                            Button(L10n.string("pane.face.restoreOriginalButton")) {
                                model.rollbackEvolution()
                            }
                            .fixedSize()
                        }
                    } label: {
                        Text(L10n.string("pane.face.evolvedTemplateLabel"))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Picker(
                    L10n.string("pane.security.maxFailuresLabel"),
                    selection: $model.maxFailedAttemptsSetting
                ) {
                    ForEach(1...10, id: \.self) { count in
                        Text(L10n.format("pane.security.maxFailuresOption", Int64(count))).tag(count)
                    }
                }

                if model.isLockedOut {
                    LabeledContent {
                        HStack(spacing: 8) {
                            Text(model.lockoutReasonText)
                                .foregroundStyle(Color.orange)
                                .multilineTextAlignment(.trailing)
                                .fixedSize(horizontal: false, vertical: true)
                            Button(L10n.string("pane.security.lockoutResetButton")) {
                                model.resetLockout()
                            }
                            .disabled(model.isResettingLockout)
                            .fixedSize()
                        }
                    } label: {
                        Text(L10n.string("pane.security.lockoutLabel"))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let message = model.lockoutResetMessage {
                    Text(message)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Picker(selection: $model.reauthTimeoutBucket) {
                    Text(L10n.string("pane.security.reauthTimeoutOff")).tag(TimeInterval(0))
                    Text(L10n.string("pane.security.reauthTimeout15Min")).tag(TimeInterval(900))
                    Text(L10n.string("pane.security.reauthTimeout30Min")).tag(TimeInterval(1800))
                    Text(L10n.string("pane.security.reauthTimeout45Min")).tag(TimeInterval(2700))
                    Text(L10n.string("pane.security.reauthTimeout1Hour")).tag(TimeInterval(3600))
                    Text(L10n.string("pane.security.reauthTimeout4Hours")).tag(TimeInterval(14400))
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.string("pane.security.reauthTimeoutLabel"))
                        Text(L10n.string("pane.security.reauthTimeoutSubtitle"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } label: {
                Label(L10n.string("pane.attention.sectionTitle"), systemImage: "eye.circle")
                    .font(.body)
            }
        }
    }
}

// MARK: - Permissions & Diagnostics (Collapsed by Default)

private struct PermissionsAndDiagnosticsSectionView: View {
    @Bindable var model: SettingsViewModel
    @Binding var isExpanded: Bool

    var body: some View {
        Section {
            DisclosureGroup(isExpanded: $isExpanded) {
                if #available(macOS 27.3, *) {
                    LabeledContent {
                        if model.cameraAuthorized {
                            Text(L10n.string("setup.permissions.statusAllowed")).foregroundStyle(.secondary)
                        } else {
                            Button(L10n.string("pane.security.cameraButton")) {
                                model.requestOrOpenCameraPermission()
                            }
                        }
                    } label: {
                        Label(L10n.string("setup.permissions.camera.title"), systemImage: "camera.fill")
                    }

                    LabeledContent {
                        if model.controlPermissionNotice == nil {
                            Text(L10n.string("setup.permissions.statusAllowed")).foregroundStyle(.secondary)
                        } else {
                            Button(L10n.string("setup.accessibility.openSettingsButton")) {
                                model.openAccessibilityPrivacySettings()
                            }
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Label(L10n.string("protectionOverride.title"), systemImage: "hand.raised.fill")
                            if let message = model.controlPermissionNotice {
                                Text(message)
                                    .font(.callout)
                                    .foregroundStyle(.orange)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(model.controlPermissionGuidance)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                } else {
                    LabeledContent {
                        HStack(spacing: 8) {
                            if model.cameraAuthorized && model.accessibilityTrusted {
                                Text(L10n.string("pane.security.permissionsGranted"))
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.trailing)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                if !model.cameraAuthorized {
                                    Button(L10n.string("pane.security.cameraButton")) {
                                        model.requestOrOpenCameraPermission()
                                    }
                                    .fixedSize()
                                }
                                if !model.accessibilityTrusted {
                                    Button(L10n.string("pane.security.accessibilityButton")) {
                                        model.openAccessibilityPrivacySettings()
                                    }
                                    .fixedSize()
                                }
                            }
                        }
                    } label: {
                        Label(L10n.string("pane.security.permissionsLabel"), systemImage: "lock.shield.fill")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let approvedCamera = model.status?.approvedExternalCamera {
                    LabeledContent {
                        Button(L10n.string("pane.password.removeButton"), role: .destructive) {
                            model.revokeExternalCameraApproval()
                        }
                        .disabled(model.isRevokingExternalCameraApproval)
                        .fixedSize()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.string("pane.face.externalCameraApproval"))
                            Text(approvedCamera.localizedName)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                LabeledContent {
                    Button(L10n.string("pane.about.exportLogsButton")) {
                        model.exportDiagnosticLogs()
                    }
                    .disabled(model.isPerformingUninstall || model.isExportingDiagnostics)
                    .fixedSize()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(L10n.string("pane.about.diagnosticsLabel"), systemImage: "stethoscope")
                        Text(L10n.string("pane.about.diagnosticsSubtitle"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                SettingsExternalLinkRow(
                    title: L10n.string("pane.about.viewProject"),
                    displayLabel: SettingsViewModel.projectRepositoryDisplayLabel,
                    destinationURL: SettingsViewModel.projectRepositoryURL,
                    copyLinkTitle: L10n.string("pane.about.copyLink"),
                    onOpen: { model.openProjectRepository() },
                    onCopyLink: { model.copyLinkToPasteboard(SettingsViewModel.projectRepositoryURL) }
                )

                SettingsExternalLinkRow(
                    title: L10n.string("pane.security.antiSpoofModelLabel"),
                    displayLabel: model.antiSpoofModelRepositoryDisplayLabel,
                    destinationURL: model.antiSpoofModelRepositoryURL,
                    copyLinkTitle: L10n.string("pane.about.copyLink"),
                    onOpen: { model.openAntiSpoofModelRepository() },
                    onCopyLink: { model.copyLinkToPasteboard(model.antiSpoofModelRepositoryURL) }
                )

                SettingsExternalLinkRow(
                    title: L10n.string("pane.about.aboutAuthor"),
                    displayLabel: SettingsViewModel.authorProfileDisplayLabel,
                    destinationURL: SettingsViewModel.authorProfileURL,
                    copyLinkTitle: L10n.string("pane.about.copyLink"),
                    onOpen: { model.openAuthorProfile() },
                    onCopyLink: { model.copyLinkToPasteboard(SettingsViewModel.authorProfileURL) }
                )
            } label: {
                Label(L10n.string("pane.permissionsDiagnostics.sectionTitle"), systemImage: "checkmark.shield")
                    .font(.body)
            }
        } footer: {
            SettingsFooterView(model: model)
        }
    }
}

private struct SettingsFooterView: View {
    let model: SettingsViewModel

    private var actionButtons: some View {
        HStack(spacing: 8) {
            Text(L10n.string("pane.footer.updatesDisabledPianoFork"))
                .font(.caption)
                .foregroundStyle(.tertiary)
                .fixedSize()

            Button(L10n.string("pane.footer.uninstallButton"), role: .destructive) {
                model.pendingConfirmation = .uninstall
            }
            .disabled(model.isPerformingUninstall)
            .fixedSize()
        }
    }

    @ViewBuilder
    private func versionMetadata(wraps: Bool) -> some View {
        let appVersion = Text(L10n.format("pane.footer.version", model.appVersionDisplay))
            .font(.caption)
            .foregroundStyle(.tertiary)
        let modelVersion = Text(L10n.format("pane.footer.antiSpoofModelVersion", model.antiSpoofModelVersionDisplay))
            .font(.caption)
            .foregroundStyle(model.isAntiSpoofModelManifestLoaded ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Color.orange))

        if wraps {
            VStack(alignment: .leading, spacing: 2) {
                appVersion.fixedSize(horizontal: false, vertical: true)
                modelVersion.fixedSize(horizontal: false, vertical: true)
            }
        } else {
            VStack(alignment: .leading, spacing: 2) {
                appVersion.lineLimit(1)
                modelVersion.lineLimit(1)
            }
            .fixedSize()
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let banner = model.statusBannerMessage {
                Text(banner)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 0) {
                    versionMetadata(wraps: false)
                    Spacer(minLength: 12)
                    actionButtons
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        actionButtons
                    }

                    versionMetadata(wraps: true)
                }
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Isolated Leaf Hover Slots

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

private struct AddFaceSlotView: View {
    let title: String
    let action: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(Color.primary.opacity(isHovered ? 0.18 : 0.10))
                        .frame(width: 44, height: 44)
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Color(red: 0.188, green: 0.820, blue: 0.345))
                }

                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(.primary.opacity(0.88))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

private struct SettingsExternalLinkRow: View {
    let title: String
    let displayLabel: String
    let destinationURL: String
    let copyLinkTitle: String
    let onOpen: () -> Void
    let onCopyLink: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 8) {
                Text(title)
                    .foregroundStyle(.primary)
                    .layoutPriority(1)

                Spacer(minLength: 12)

                HStack(spacing: 5) {
                    Text(displayLabel)
                        .foregroundStyle(isHovered ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Image(systemName: "arrow.up.forward")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isHovered ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsExternalLinkButtonStyle())
        .pointerStyle(.link)
        .onHover { hovering in
            isHovered = hovering
        }
        .contextMenu {
            Button(copyLinkTitle, action: onCopyLink)
        }
        .help(destinationURL)
        .accessibilityRemoveTraits(.isButton)
        .accessibilityAddTraits(.isLink)
    }
}

private struct SettingsExternalLinkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.55 : 1.0)
    }
}
