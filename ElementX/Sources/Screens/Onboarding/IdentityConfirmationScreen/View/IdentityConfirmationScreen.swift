//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct IdentityConfirmationScreen: View {
    @Bindable var context: IdentityConfirmationScreenViewModel.Context

    /// Vault: while true, show only the neutral "setting up" screen. The auto-recovery hook verifies the
    /// session within a few seconds and the flow then dismisses this screen, so the user never sees the
    /// Matrix verification UI. If auto-recovery doesn't complete in time we fall back to the real screen
    /// so the user still has manual options.
    @State private var autoRecoveryGraceElapsed = false
    private let autoRecoveryGracePeriod: Duration = .seconds(15)

    var shouldShowSkipButton: Bool {
        #if DEBUG
        !ProcessInfo.isRunningTests
        #else
        false
        #endif
    }

    var body: some View {
        Group {
            if autoRecoveryGraceElapsed {
                verificationContent
            } else {
                configuringContent
            }
        }
        .task {
            guard !autoRecoveryGraceElapsed else { return }
            try? await Task.sleep(for: autoRecoveryGracePeriod)
            autoRecoveryGraceElapsed = true
        }
    }

    private var verificationContent: some View {
        FullscreenDialog(topPadding: UIConstants.startScreenBreakerScreenTopPadding) {
            screenHeader
        } bottomContent: {
            actionButtons
        }
        .toolbar { toolbar }
        .background()
        .backgroundStyle(.compound.bgCanvasDefault)
        .navigationBarBackButtonHidden(true)
        .interactiveDismissDisabled()
        .alert(item: $context.alertInfo)
    }

    // Vault: neutral, calm placeholder shown while the device is being set up automatically.
    private var configuringContent: some View {
        VStack(spacing: 20) {
            VaultConfiguringSpinner()

            Text(L10n.tr("Localizable", "screen_identity_confirmation_vault_configuring"))
                .font(.compound.bodyMD)
                .foregroundColor(.compound.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background()
        .backgroundStyle(.compound.bgCanvasDefault)
        .navigationBarBackButtonHidden(true)
        .interactiveDismissDisabled()
    }

    // MARK: - Private
    
    private var screenHeader: some View {
        VStack(spacing: 0) {
            BigIcon(icon: \.lockSolid)
                .padding(.bottom, 16)
            
            Text(L10n.screenIdentityConfirmationTitle)
                .font(.compound.headingMDBold)
                .multilineTextAlignment(.center)
                .foregroundColor(.compound.textPrimary)
                .padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)
            
            Text(L10n.screenIdentityConfirmationSubtitle)
                .font(.compound.bodyMD)
                .multilineTextAlignment(.center)
                .foregroundColor(.compound.textSecondary)
            
            Button(L10n.actionLearnMore) {
                UIApplication.shared.open(context.viewState.learnMoreURL)
            }
            .buttonStyle(.compound(.tertiary, size: .small))
            .padding(.top, 16)
        }
    }
    
    private var actionButtons: some View {
        VStack(spacing: 16) {
            if let availableActions = context.viewState.availableActions {
                if availableActions.contains(.interactiveVerification) {
                    Button(L10n.screenIdentityConfirmationUseAnotherDevice) {
                        context.send(viewAction: .otherDevice)
                    }
                    .buttonStyle(.compound(.primary))
                }
                
                if availableActions.contains(.recovery) {
                    Button(L10n.screenIdentityConfirmationUseRecoveryKey) {
                        context.send(viewAction: .recoveryKey)
                    }
                    .buttonStyle(.compound(.primary))
                }
                
                Button(L10n.screenIdentityConfirmationCannotConfirm) {
                    context.send(viewAction: .reset)
                }
                .buttonStyle(.compound(.secondary))
            } else {
                Button { /* Placeholder button, there is no action */ } label: {
                    Label {
                        Text(L10n.commonLoading)
                    } icon: {
                        ProgressView()
                            .tint(.compound.iconOnSolidPrimary)
                    }
                }
                .buttonStyle(.compound(.primary))
                .disabled(true)
            }
            
            if shouldShowSkipButton {
                Button("\(L10n.actionSkip) 🙉") {
                    context.send(viewAction: .skip)
                }
                .buttonStyle(.compound(.tertiary))
            }
        }
    }
    
    @ToolbarContentBuilder
    var toolbar: some ToolbarContent {
        ToolbarItem(placement: .destructiveAction) {
            Button(L10n.actionSignout) {
                context.send(viewAction: .logout)
            }
        }
    }
}

// Vault: an elegant continuously-rotating ring in the brand accent colour, shown while the device sets up.
private struct VaultConfiguringSpinner: View {
    @State private var isAnimating = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.3)
            .stroke(.compound.iconAccentPrimary, style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .frame(width: 44, height: 44)
            .rotationEffect(.degrees(isAnimating ? 360 : 0))
            .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: isAnimating)
            .onAppear { isAnimating = true }
    }
}

// MARK: - Previews

struct IdentityConfirmationScreen_Previews: PreviewProvider, TestablePreview {
    static var viewModel = makeViewModel()
    static var loadingViewModel = makeViewModel(recoveryState: .unknown)
    
    static var previews: some View {
        ElementNavigationStack {
            IdentityConfirmationScreen(context: viewModel.context)
        }
        .previewDisplayName("Actions")
        .snapshotPreferences(expect: viewModel.context.observe(\.viewState.availableActions).map { actions in
            actions?.contains([.interactiveVerification, .recovery]) == true
        })
        
        ElementNavigationStack {
            IdentityConfirmationScreen(context: loadingViewModel.context)
        }
        .previewDisplayName("Loading")
    }
    
    static func makeViewModel(recoveryState: SecureBackupRecoveryState = .enabled) -> IdentityConfirmationScreenViewModel {
        let clientProxy = ClientProxyMock(.init())
        let userSession = UserSessionMock(.init(clientProxy: clientProxy))
        userSession.sessionSecurityStatePublisher = CurrentValuePublisher<SessionSecurityState, Never>(.init(verificationState: .unverified, recoveryState: recoveryState))
        
        return IdentityConfirmationScreenViewModel(userSession: userSession,
                                                   appSettings: .volatile(),
                                                   userIndicatorController: UserIndicatorControllerMock())
    }
}
