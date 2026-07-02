//
// Vault fork — auto-recovery ("Proton-style server key").
//
// After login, fetch the per-user deterministic passphrase from the backend and
// bootstrap (or recover) Secure Backup so the session auto-verifies and the user never
// sees the device-verification screen. The existing OnboardingFlowCoordinator already
// dismisses that screen once the session becomes `.verified`, so we only need to make
// recovery succeed. Mirrors the Android RustMatrixAuthenticationService.tryAutoRecovery.
//

import Foundation

final class VaultAutoRecoveryService {
    private let secureBackupController: SecureBackupControllerProtocol
    private let inviteService: VaultInviteServiceProtocol
    /// Reads the current access token at call time. The MAS token is short-lived (~5 min) and rotates,
    /// so a restored session starts with an expired one — we must re-read it on every attempt rather
    /// than capture it once at init.
    private let accessTokenProvider: @Sendable () -> String?

    init(secureBackupController: SecureBackupControllerProtocol,
         inviteService: VaultInviteServiceProtocol,
         accessTokenProvider: @escaping @Sendable () -> String?) {
        self.secureBackupController = secureBackupController
        self.inviteService = inviteService
        self.accessTokenProvider = accessTokenProvider
    }

    func run() async {
        // Act only once the recovery state has settled (disabled/enabled/incomplete);
        // unknown/settingUp means sync hasn't reported it yet. Bounded so we never hang.
        guard let recoveryState = await waitForSettledRecoveryState(timeout: .seconds(60)) else {
            MXLog.warning("[Vault] auto-recovery: recovery state didn't settle, skipping")
            return
        }

        guard let passphrase = await fetchPassphraseWithRetry() else {
            return
        }

        MXLog.info("[Vault] auto-recovery: recoveryState=\(recoveryState), dispatching")
        switch recoveryState {
        case .disabled:
            await bootstrap(passphrase: passphrase)
        case .incomplete, .enabled:
            await recover(passphrase: passphrase)
        case .unknown, .settingUp:
            MXLog.info("[Vault] auto-recovery: state \(recoveryState) too early, skipping")
        }
    }

    // MARK: - Private

    /// Fetch the passphrase, retrying while the backend rejects the token (401) or the request fails.
    /// On a restored session the persisted MAS token is expired until the SDK refreshes it via sync,
    /// so we re-read the token and retry for up to ~60s before giving up.
    private func fetchPassphraseWithRetry() async -> String? {
        let maxAttempts = 12
        for attempt in 1...maxAttempts {
            guard let token = accessTokenProvider() else {
                guard (try? await Task.sleep(for: .seconds(5))) != nil else { return nil } // cancelled
                continue
            }

            switch await inviteService.fetchBackupPassphrase(accessToken: token) {
            case .success(let value):
                MXLog.info("[Vault] auto-recovery: passphrase fetch OK")
                return value
            case .unauthorized:
                MXLog.info("[Vault] auto-recovery: token rejected (401) on attempt \(attempt), retrying")
            case .failure(let error):
                MXLog.warning("[Vault] auto-recovery: passphrase fetch error on attempt \(attempt) (\(error)), retrying")
            }

            if attempt < maxAttempts {
                guard (try? await Task.sleep(for: .seconds(5))) != nil else { return nil } // cancelled
            }
        }

        MXLog.warning("[Vault] auto-recovery: passphrase fetch never succeeded, skipping")
        return nil
    }

    /// Fresh account: create the SSSS from the deterministic passphrase. If a key backup
    /// already exists on the server we can't re-create it, so fall back to recovering; and if
    /// recovery fails (orphan backup with no SSSS) reset recovery and bootstrap cleanly.
    private func bootstrap(passphrase: String) async {
        switch await secureBackupController.generateRecoveryKey(withPassphrase: passphrase) {
        case .success:
            MXLog.info("[Vault] auto-recovery: bootstrap SUCCESS")
        case .failure:
            MXLog.info("[Vault] auto-recovery: bootstrap failed, trying recover")
            if await attemptRecover(passphrase: passphrase) {
                return
            }
            MXLog.info("[Vault] auto-recovery: recover failed, resetting recovery and re-bootstrapping")
            _ = await secureBackupController.disable()
            switch await secureBackupController.generateRecoveryKey(withPassphrase: passphrase) {
            case .success:
                MXLog.info("[Vault] auto-recovery: re-bootstrap SUCCESS")
            case .failure(let error):
                MXLog.warning("[Vault] auto-recovery: re-bootstrap failed (\(error))")
            }
        }
    }

    /// Existing SSSS on the server: restore the secrets, then enable backups on this device
    /// so recoveryState reaches `.enabled` (clears the "key storage out of sync" banner).
    private func recover(passphrase: String) async {
        if await attemptRecover(passphrase: passphrase) {
            _ = await secureBackupController.enable()
        }
    }

    private func attemptRecover(passphrase: String) async -> Bool {
        switch await secureBackupController.confirmRecoveryKey(passphrase) {
        case .success:
            MXLog.info("[Vault] auto-recovery: recover SUCCESS")
            return true
        case .failure(let error):
            MXLog.warning("[Vault] auto-recovery: recover failed (\(error))")
            return false
        }
    }

    private func waitForSettledRecoveryState(timeout: Duration) async -> SecureBackupRecoveryState? {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while ContinuousClock.now < deadline {
            if let settled = Self.settled(secureBackupController.recoveryState.value) {
                return settled
            }
            guard (try? await Task.sleep(for: .milliseconds(500))) != nil else { return nil } // cancelled
        }
        return Self.settled(secureBackupController.recoveryState.value)
    }

    private static func settled(_ state: SecureBackupRecoveryState) -> SecureBackupRecoveryState? {
        switch state {
        case .disabled, .enabled, .incomplete: state
        case .unknown, .settingUp: nil
        }
    }
}
