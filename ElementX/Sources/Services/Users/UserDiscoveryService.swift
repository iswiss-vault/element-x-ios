//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

final class UserDiscoveryService: UserDiscoveryServiceProtocol {
    private let clientProxy: ClientProxyProtocol
    
    init(clientProxy: ClientProxyProtocol) {
        self.clientProxy = clientProxy
    }
    
    func searchProfiles(with searchQuery: String) async -> Result<[UserProfileProxy], UserDiscoveryErrorType> {
        async let queriedProfile = profileIfPossible(with: searchQuery)
        
        do {
            let searchedUsers = try await clientProxy.searchUsers(searchTerm: searchQuery, limit: 10).get()
            let users = await merge(queriedProfile: queriedProfile, searchResults: searchedUsers)
            return .success(filterAccountOwner(users))
        } catch {
            // we want to show the profile (if any) even if the search fails
            if let queriedProfile = await queriedProfile {
                return .success([queriedProfile])
            } else {
                return .failure(.failedSearchingUsers)
            }
        }
    }
    
    private func merge(queriedProfile: UserProfileProxy?, searchResults: SearchUsersResultsProxy) -> [UserProfileProxy] {
        let searchResults = searchResults.results
        
        guard let queriedProfile else {
            return searchResults
        }
        
        let filteredSearchResult = searchResults.filter {
            $0.userID != queriedProfile.userID
        }
        
        return [queriedProfile] + filteredSearchResult
    }
    
    private func profileIfPossible(with searchQuery: String) async -> UserProfileProxy? {
        if searchQuery.isMatrixIdentifier {
            guard searchQuery != clientProxy.userID else { return nil }
            let getProfileResult = try? await clientProxy.profile(for: searchQuery).get()
            // A full ID was typed explicitly, so show it even if the profile lookup fails.
            return getProfileResult ?? .init(userID: searchQuery)
        } else if searchQuery.isPlausibleLocalpart,
                  let homeserver = clientProxy.userID.components(separatedBy: ":").last {
            // Vault: also let users search by bare localpart (e.g. "sergio12"), building
            // "@sergio12:iswiss.ch" against our homeserver so exact users appear even when they aren't
            // returned by the directory search. Only surface it if the user ACTUALLY exists — no
            // placeholder for partial/non-existent localparts (matches Vault Android).
            let candidateUserID = "@\(searchQuery):\(homeserver)"
            guard candidateUserID != clientProxy.userID else { return nil }
            return try? await clientProxy.profile(for: candidateUserID).get()
        } else {
            return nil
        }
    }
    
    private func filterAccountOwner(_ profiles: [UserProfileProxy]) -> [UserProfileProxy] {
        let accountOwnerID = clientProxy.userID
        return profiles.filter { $0.userID != accountOwnerID }
    }
}

private extension String {
    var isMatrixIdentifier: Bool {
        MatrixEntityRegex.isMatrixUserIdentifier(self)
    }

    /// Vault: a bare Matrix localpart with no sigil or domain, e.g. "sergio12".
    var isPlausibleLocalpart: Bool {
        !isEmpty && !contains("@") && !contains(":") && !contains(where: \.isWhitespace)
    }
}
