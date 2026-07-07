//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct StartChatScreen: View {
    @ObservedObject var context: StartChatScreenViewModel.Context
    
    var body: some View {
        Form {
            if !context.viewState.isSearching {
                mainContent
            } else {
                searchContent
            }
        }
        .compoundList()
        .track(screen: .StartChat)
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle(L10n.actionStartChat)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .searchController(query: $context.searchQuery,
                          placeholder: L10n.commonSearchForSomeone,
                          showsCancelButton: false,
                          disablesInteractiveDismiss: true)
        .compoundSearchField()
        .alert(item: $context.alertInfo)
        .sheet(item: $context.selectedUserToInvite) { userToInvite in
            SendInviteConfirmationView(userToInvite: userToInvite,
                                       mediaProvider: context.mediaProvider) {
                context.send(viewAction: .createDM(user: userToInvite.user))
            }
        }
        .sheet(isPresented: $context.isJoinRoomByAddressSheetPresented) {
            context.roomAddress = ""
        } content: {
            JoinRoomByAddressView(context: context)
        }
    }
    
    // MARK: - Private
    
    /// The content shown in the form when the search query is empty.
    @ViewBuilder
    private var mainContent: some View {
        createRoomSection
        roomDirectorySearch
        inviteFriendsSection
        joinRoomByAddressSection
        usersSection
    }
    
    private var joinRoomByAddressSection: some View {
        Section {
            ListRow(label: .default(title: L10n.screenStartChatJoinRoomByAddressAction,
                                    icon: \.room),
                    kind: .button {
                        context.isJoinRoomByAddressSheetPresented = true
                    })
        }
    }
    
    private var roomDirectorySearch: some View {
        Section {
            ListRow(label: .default(title: L10n.screenRoomDirectorySearchTitle,
                                    icon: \.listBulleted),
                    kind: .navigationLink {
                        context.send(viewAction: .openRoomDirectorySearch)
                    })
        }
    }
    
    /// The content shown in the form when a search query has been entered.
    /// Vault: mirrors the dossier's new-chat effect — "Ricerca in corso…" while looking up, a
    /// "Utenti trovati" section with a green check on confirmed users, or a red "non riconosciuto"
    /// state with a fallback that starts a chat with the raw handle anyway.
    @ViewBuilder
    private var searchContent: some View {
        let query = context.viewState.bindings.searchQuery.trimmingCharacters(in: .whitespaces)
        let results = context.viewState.usersSection.users
        let isSearchResult = context.viewState.usersSection.type == .searchResult

        if context.viewState.isSearchInProgress, results.isEmpty {
            searchingRow
        } else if isSearchResult, !results.isEmpty {
            foundUsersSection(results)
        } else if isSearchResult, query.count >= 3 {
            notFoundContent(query: query)
        } else {
            usersSection
        }
    }

    private var searchingRow: some View {
        Section {
            HStack(spacing: 12) {
                ProgressView()
                Text("Ricerca in corso…")
                    .foregroundStyle(.compound.textSecondary)
            }
        }
    }

    private func foundUsersSection(_ users: [UserProfileProxy]) -> some View {
        Section {
            ForEach(users, id: \.userID) { user in
                Button { context.send(viewAction: .selectUser(user)) } label: {
                    foundUserRow(user)
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("Utenti trovati")
                .compoundListSectionHeader()
        }
    }

    /// A confirmed directory match; the green check makes it clear the user exists.
    private func foundUserRow(_ user: UserProfileProxy) -> some View {
        HStack(spacing: 12) {
            LoadableAvatarImage(url: user.avatarURL,
                                name: user.displayName,
                                contentID: user.userID,
                                avatarSize: .user(on: .startChat),
                                mediaProvider: context.mediaProvider)
                .clipShape(.circle)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(user.displayName ?? user.userID.withoutMatrixDomain)
                        .font(.compound.bodyLG)
                        .foregroundStyle(.compound.textPrimary)
                        .lineLimit(1)
                    // Vault: gold seal for KYC-verified users in search results.
                    VaultVerifiedBadge(userID: user.userID, font: .compound.bodyLG)
                }
                Text(user.userID.withoutMatrixDomain)
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textSecondary)
                    .lineLimit(1)
            }
            Spacer()
            CompoundIcon(\.checkCircleSolid, size: .small, relativeTo: .compound.bodyLG)
                .foregroundStyle(.compound.iconSuccessPrimary)
        }
        .contentShape(.rect)
    }

    private func notFoundContent(query: String) -> some View {
        Section {
            Label("Nessun utente trovato per \"\(query)\"", systemImage: "exclamationmark.circle")
                .foregroundStyle(.compound.textCriticalPrimary)
            Button { context.send(viewAction: .startChatWithHandle(query)) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Avvia una chat con \"\(query)\"", systemImage: "person.badge.plus")
                    Text("Controlla il nome utente e riprova")
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textSecondary)
                }
            }
        }
    }
    
    private var createRoomSection: some View {
        Section {
            ListRow(label: .default(title: L10n.screenCreateRoomActionCreateRoom,
                                    icon: \.plus),
                    kind: .navigationLink { context.send(viewAction: .createRoom) })
                .accessibilityIdentifier(A11yIdentifiers.startChatScreen.createRoom)
        }
    }
    
    private var inviteFriendsSection: some View {
        Section {
            ListRow(kind: .custom {
                MatrixUserShareLink(userID: context.viewState.userID) {
                    ListRowLabel.default(title: L10n.actionInvitePeopleToApp(InfoPlistReader.main.bundleDisplayName),
                                         icon: \.shareIos)
                }
            })
            .accessibilityIdentifier(A11yIdentifiers.startChatScreen.inviteFriends)
        }
    }
    
    @ViewBuilder
    private var usersSection: some View {
        if !context.viewState.usersSection.users.isEmpty {
            Section {
                ForEach(context.viewState.usersSection.users, id: \.userID) { user in
                    UserProfileListRow(user: user,
                                       membership: nil,
                                       mediaProvider: context.mediaProvider,
                                       kind: .button {
                                           context.send(viewAction: .selectUser(user))
                                       })
                }
            } header: {
                if let title = context.viewState.usersSection.title {
                    Text(title)
                        .compoundListSectionHeader()
                }
            }
        } else {
            Section.empty
        }
    }
    
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(L10n.actionCancel) {
                context.send(viewAction: .close)
            }
            .accessibilityIdentifier(A11yIdentifiers.startChatScreen.closeStartChat)
        }
    }
}

// MARK: - Previews

struct StartChatScreen_Previews: PreviewProvider, TestablePreview {
    static let viewModel = {
        let appSettings = AppSettings.volatile()
        let userSession = UserSessionMock(.init(clientProxy: ClientProxyMock(.init(userID: "@userid:example.com"))))
        let userDiscoveryService = UserDiscoveryServiceMock()
        userDiscoveryService.searchProfilesWithReturnValue = .success([.mockAlice])
        return StartChatScreenViewModel(userSession: userSession,
                                        analytics: AnalyticsServiceMock(.init()),
                                        userIndicatorController: UserIndicatorControllerMock(),
                                        userDiscoveryService: userDiscoveryService,
                                        appSettings: appSettings)
    }()
    
    static var previews: some View {
        ElementNavigationStack {
            StartChatScreen(context: viewModel.context)
        }
    }
}
