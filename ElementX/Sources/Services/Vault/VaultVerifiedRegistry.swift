//
// Vault fork — server-attested registry of KYC-verified users (the gold seal).
//
// Single source of truth is https://app.iswissvault.com/verified.json, managed on the
// server by vault-verify.sh; clients can only read it, so the badge cannot be spoofed.
// Same contract as Vault Android (VerifiedUsersRegistry + DefaultVerifiedUsersService).
//

import Combine
import Foundation

struct VaultVerifiedInfo: Codable, Equatable {
    let legalName: String
    let verifiedAt: String

    enum CodingKeys: String, CodingKey {
        case legalName = "legal_name"
        case verifiedAt = "verified_at"
    }
}

final class VaultVerifiedRegistry: ObservableObject {
    static let shared = VaultVerifiedRegistry()

    @Published private(set) var users: [String: VaultVerifiedInfo] = [:]

    private static let registryURL = URL(string: "https://app.iswissvault.com/verified.json")!
    private static let refreshInterval: TimeInterval = 6 * 60 * 60
    private static let retryInterval: TimeInterval = 15 * 60

    private var refreshTask: Task<Void, Never>?

    private init() {
        start()
    }

    func isVerified(_ userID: String) -> Bool {
        users[userID] != nil
    }

    func info(for userID: String) -> VaultVerifiedInfo? {
        users[userID]
    }

    /// Idempotent: the first call loads the disk cache (offline-first) and starts the polling loop.
    func start() {
        guard refreshTask == nil else { return }
        loadCache()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                let refreshed = await self?.refresh() ?? false
                try? await Task.sleep(for: .seconds(refreshed ? Self.refreshInterval : Self.retryInterval))
            }
        }
    }

    // MARK: - Private

    private struct Payload: Codable {
        let users: [String: VaultVerifiedInfo]
    }

    private var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "vault_verified_registry.json")
    }

    private func loadCache() {
        guard let data = try? Data(contentsOf: cacheURL),
              let payload = try? JSONDecoder().decode(Payload.self, from: data) else {
            return
        }
        users = payload.users
    }

    private func refresh() async -> Bool {
        do {
            let (data, response) = try await URLSession.shared.data(from: Self.registryURL)
            guard let httpResponse = response as? HTTPURLResponse, 200..<300 ~= httpResponse.statusCode else {
                return false
            }
            let payload = try JSONDecoder().decode(Payload.self, from: data)
            users = payload.users
            try? data.write(to: cacheURL)
            MXLog.info("Vault verified registry refreshed: \(payload.users.count) verified users")
            return true
        } catch {
            MXLog.error("Vault verified registry refresh failed: \(error)")
            return false
        }
    }
}
