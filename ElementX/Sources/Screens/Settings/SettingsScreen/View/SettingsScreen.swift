//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SFSafeSymbols
import SwiftUI

struct SettingsScreen: View {
    let context: SettingsScreenViewModel.Context

    // Vault: own KYC-verified certificate card.
    @ObservedObject private var verifiedRegistry = VaultVerifiedRegistry.shared
    @State private var showVaultCertificate = false

    private var shouldHideManageAccountSection: Bool {
        context.viewState.accountProfileURL == nil &&
            !context.viewState.showBlockedUsers &&
            !context.viewState.showLinkNewDeviceButton
    }
    
    var body: some View {
        Form {
            userSection

            vaultVerifiedSection

            inviteSection

            if !shouldHideManageAccountSection {
                manageAccountSection
            }
            
            manageMyAppSection
            
            generalSection
            
            signOutSection

            // Vault: hides "Developer options" — restore by un-commenting.
            // if context.viewState.showDeveloperOptions {
            //     developerOptionsSection
            // }
        }
        .compoundList()
        .navigationTitle(L10n.commonSettings)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(context.viewState.navigationBarVisibility, for: .navigationBar)
        .toolbar { toolbar }
        .sheet(isPresented: $showVaultCertificate) {
            if let info = verifiedRegistry.info(for: context.viewState.userID) {
                VaultVerifiedCertificateSheet(userID: context.viewState.userID, info: info)
            }
        }
    }

    // Vault: gold card telling the user their own profile is KYC-verified; tap opens the certificate.
    @ViewBuilder
    private var vaultVerifiedSection: some View {
        if let info = verifiedRegistry.info(for: context.viewState.userID) {
            Section {
                ListRow(kind: .custom {
                    Button {
                        showVaultCertificate = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.title2)
                                .foregroundStyle(VaultPalette.gold)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Profilo verificato")
                                    .font(.compound.bodyLGSemibold)
                                    .foregroundColor(.compound.textPrimary)
                                Text(vaultVerifiedSubtitle(for: info))
                                    .font(.compound.bodySM)
                                    .foregroundColor(.compound.textSecondary)
                            }

                            Spacer()

                            ListRowAccessory.navigationLink
                        }
                        .padding(.horizontal, ListRowPadding.horizontal)
                        .padding(.vertical, 12)
                    }
                })
                .listRowBackground(VaultPalette.gold.opacity(0.12))
            }
        }
    }

    private func vaultVerifiedSubtitle(for info: VaultVerifiedInfo) -> String {
        guard let date = try? Date(info.verifiedAt, strategy: .iso8601) else {
            return "Identità certificata da iSwiss"
        }
        return "Identità certificata da iSwiss · \(date.formatted(date: .abbreviated, time: .omitted))"
    }
    
    private var userSection: some View {
        Section {
            ListRow(kind: .custom {
                Button {
                    context.send(viewAction: .userDetails)
                } label: {
                    HStack(spacing: 12) {
                        LoadableAvatarImage(url: context.viewState.userAvatarURL,
                                            name: context.viewState.userDisplayName,
                                            contentID: context.viewState.userID,
                                            avatarSize: .user(on: .settings),
                                            mediaProvider: context.mediaProvider)
                            .accessibilityHidden(true)
                        
                        VStack(alignment: .leading, spacing: 2) {
                            Text(context.viewState.userDisplayName ?? "")
                                .font(.compound.headingMD)
                                .foregroundColor(.compound.textPrimary)
                            Text(context.viewState.userID.withoutMatrixDomain)
                                .font(.compound.bodySM)
                                .foregroundColor(.compound.textSecondary)
                        }
                        
                        Spacer()
                        
                        ListRowAccessory.navigationLink
                    }
                    .padding(.horizontal, ListRowPadding.horizontal)
                    .padding(.vertical, 8)
                }
            })
        }
    }
    
    // Vault: invite + appearance picker grouped at the top of the menu (appearance sits right under invite).
    private var inviteSection: some View {
        Section {
            ListRow(label: .default(title: L10n.actionInviteFriends,
                                    icon: \.shareIos),
                    kind: .button {
                        context.send(viewAction: .invite)
                    })

            ListRow(label: .plain(title: L10n.commonAppearance),
                    kind: .picker(selection: appAppearanceBinding,
                                  items: AppAppearance.allCases.map { (title: appearanceTitle($0), tag: $0) }))
        }
    }

    // Vault: appearance (light/dark/system) picker right in the main menu, no need to dig into Advanced (matches Android).
    private var appAppearanceBinding: Binding<AppAppearance> {
        Binding(get: { context.viewState.appAppearance },
                set: { context.send(viewAction: .setAppearance($0)) })
    }

    private func appearanceTitle(_ appearance: AppAppearance) -> String {
        switch appearance {
        case .system: L10n.themeSystem
        case .light: L10n.themeLight
        case .dark: L10n.themeDark
        }
    }

    private var manageMyAppSection: some View {
        Section {
            ListRow(label: .default(title: L10n.screenNotificationSettingsTitle,
                                    icon: \.notifications),
                    kind: .navigationLink {
                        context.send(viewAction: .notifications)
                    })
                    .accessibilityIdentifier(A11yIdentifiers.settingsScreen.notifications)
            
            ListRow(label: .default(title: L10n.commonScreenLock,
                                    icon: \.lock),
                    kind: .navigationLink {
                        context.send(viewAction: .appLock)
                    })
                    .accessibilityIdentifier(A11yIdentifiers.settingsScreen.screenLock)
            
            switch context.viewState.securitySectionMode {
            case .secureBackup:
                ListRow(label: .default(title: L10n.commonEncryption,
                                        icon: \.key),
                        details: context.viewState.showSecuritySectionBadge ? .icon(securitySectionBadge) : nil,
                        kind: .navigationLink { context.send(viewAction: .secureBackup) })
                    .accessibilityIdentifier(A11yIdentifiers.settingsScreen.secureBackup)
            default:
                EmptyView()
            }
        }
    }
    
    private var manageAccountSection: some View {
        Section {
            if let url = context.viewState.accountProfileURL {
                ListRow(label: .default(title: L10n.actionManageAccountAndDevices,
                                        icon: \.userProfile),
                        kind: .button {
                            context.send(viewAction: .manageAccount(url: url))
                        })
                        .accessibilityIdentifier(A11yIdentifiers.settingsScreen.account)
            }
            
            if context.viewState.showLinkNewDeviceButton {
                ListRow(label: .default(title: L10n.commonLinkNewDevice,
                                        icon: \.devices),
                        kind: .navigationLink {
                            context.send(viewAction: .linkNewDevice)
                        })
            }
            
            if context.viewState.showBlockedUsers {
                ListRow(label: .default(title: L10n.commonBlockedUsers,
                                        icon: \.block),
                        kind: .navigationLink {
                            context.send(viewAction: .blockedUsers)
                        })
                        .accessibilityIdentifier(A11yIdentifiers.settingsScreen.blockedUsers)
            }
        }
    }
    
    private var generalSection: some View {
        Section {
            ListRow(label: .default(title: L10n.commonAdvancedSettings,
                                    icon: \.settings),
                    kind: .navigationLink {
                        context.send(viewAction: .advancedSettings)
                    })
                    .accessibilityIdentifier(A11yIdentifiers.settingsScreen.advancedSettings)
            
            // Vault: hides "Labs" — restore by un-commenting.
            // ListRow(label: .default(title: L10n.screenAdvancedSettingsLabs,
            //                         icon: \.labs),
            //         kind: .navigationLink {
            //             context.send(viewAction: .labs)
            //         })

            ListRow(label: .default(title: L10n.commonAbout,
                                    icon: \.info),
                    kind: .navigationLink {
                        context.send(viewAction: .about)
                    })
                    .accessibilityIdentifier(A11yIdentifiers.settingsScreen.about)

            // Vault: hides "Report a problem" — restore by un-commenting.
            // if context.viewState.isBugReportServiceEnabled {
            //     ListRow(label: .default(title: L10n.commonReportAProblem,
            //                             icon: \.chatProblem),
            //             kind: .navigationLink {
            //                 context.send(viewAction: .reportBug)
            //             })
            //             .accessibilityIdentifier(A11yIdentifiers.settingsScreen.reportBug)
            // }

            // Vault: hides "Analytics" — restore by un-commenting.
            // if context.viewState.showAnalyticsSettings {
            //     ListRow(label: .default(title: L10n.commonAnalytics,
            //                             icon: \.chart),
            //             kind: .navigationLink {
            //                 context.send(viewAction: .analytics)
            //             })
            //             .accessibilityIdentifier(A11yIdentifiers.settingsScreen.analytics)
            // }
        }
    }
    
    private var signOutSection: some View {
        Section {
            ListRow(label: .action(title: L10n.screenSignoutPreferenceItem,
                                   icon: \.close,
                                   role: .destructive),
                    kind: .button {
                        context.send(viewAction: .logout)
                    })
                    .accessibilityIdentifier(A11yIdentifiers.settingsScreen.logout)
            
            if context.viewState.showAccountDeactivation {
                ListRow(label: .action(title: L10n.actionDeleteAccount,
                                       icon: \.delete,
                                       role: .destructive),
                        kind: .navigationLink {
                            context.send(viewAction: .deactivateAccount)
                        })
            }
        } footer: {
            // Vault: footer is always here since the developer options section is hidden.
            versionSection
        }
    }

    // Vault: footer shows the version number then the iSwiss Pay brand line (no deviceID), matching Android.
    private var versionSection: some View {
        VStack(spacing: 4) {
            versionText
                .frame(maxWidth: .infinity)

            Text(L10n.tr("Localizable", "screen_root_footer_brand"))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .compoundListSectionFooter()
        .textSelection(.enabled)
        .padding(.top, 24)
        .onTapGesture(count: 7) {
            context.send(viewAction: .enableDeveloperOptions)
        }
    }
    
    private var versionText: Text {
        Text(L10n.settingsVersionNumber(InfoPlistReader.main.bundleShortVersionString, InfoPlistReader.main.bundleVersion))
    }
    
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            ToolbarButton(role: .close) { context.send(viewAction: .close) }
                .accessibilityIdentifier(A11yIdentifiers.settingsScreen.done)
        }
    }
    
    @ViewBuilder
    private var securitySectionBadge: some View {
        if context.viewState.showSecuritySectionBadge {
            BadgeView(size: 10)
        }
    }
}

// MARK: - Previews

struct SettingsScreen_Previews: PreviewProvider, TestablePreview {
    static let viewModel = makeViewModel()
    static let bugReportDisabledViewModel = makeViewModel(isBugReportServiceEnabled: false)
    
    static var previews: some View {
        ElementNavigationStack {
            SettingsScreen(context: viewModel.context)
        }
        .snapshotPreferences(expect: viewModel.context.observe(\.viewState.accountProfileURL).map { $0 != nil })
        .previewDisplayName("Default")
        
        ElementNavigationStack {
            SettingsScreen(context: bugReportDisabledViewModel.context)
        }
        .snapshotPreferences(expect: bugReportDisabledViewModel.context.observe(\.viewState.accountProfileURL).map { $0 != nil })
        .previewDisplayName("Bug report disabled")
    }
    
    static func makeViewModel(isBugReportServiceEnabled: Bool = true) -> SettingsScreenViewModel {
        let userSession = UserSessionMock(.init(clientProxy: ClientProxyMock(.init(userID: "@userid:example.com",
                                                                                   deviceID: "AAAAAAAAAAA"))))
        return SettingsScreenViewModel(userSession: userSession,
                                       appSettings: .volatile(),
                                       isBugReportServiceEnabled: isBugReportServiceEnabled,
                                       isInSecondaryWindow: false)
    }
}
