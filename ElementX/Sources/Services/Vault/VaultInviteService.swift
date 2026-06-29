//
// Vault fork — iSwiss invite backend client.
//
// Fetches the per-user, deterministic Secure Backup passphrase from the shared
// iSwiss backend (same endpoint as Vault Android: GET /api/internal/backup-passphrase,
// authenticated with the Matrix/MAS access token as a Bearer token).
//

import Foundation

enum VaultBackupPassphraseResult {
    case success(String)
    case unauthorized
    case failure(Error)
}

protocol VaultInviteServiceProtocol: Sendable {
    func fetchBackupPassphrase(accessToken: String) async -> VaultBackupPassphraseResult
}

enum VaultInviteServiceError: Error {
    case invalidResponse
    case httpError(Int)
}

nonisolated struct VaultInviteService: VaultInviteServiceProtocol {
    private static let baseURL = URL(string: "https://invite.iswissvault.com")!

    private let urlSession: URLSession

    init(urlSession: URLSession = .shared) {
        self.urlSession = urlSession
    }

    func fetchBackupPassphrase(accessToken: String) async -> VaultBackupPassphraseResult {
        let url = Self.baseURL.appending(path: "api/internal/backup-passphrase")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await urlSession.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                return .failure(VaultInviteServiceError.invalidResponse)
            }
            if httpResponse.statusCode == 401 {
                return .unauthorized
            }
            guard 200..<300 ~= httpResponse.statusCode else {
                return .failure(VaultInviteServiceError.httpError(httpResponse.statusCode))
            }
            let decoded = try JSONDecoder().decode(BackupPassphraseResponse.self, from: data)
            return .success(decoded.passphrase)
        } catch {
            return .failure(error)
        }
    }

    private struct BackupPassphraseResponse: Decodable {
        let passphrase: String
        let matrixUserID: String

        enum CodingKeys: String, CodingKey {
            case passphrase
            case matrixUserID = "matrix_user_id"
        }
    }
}
