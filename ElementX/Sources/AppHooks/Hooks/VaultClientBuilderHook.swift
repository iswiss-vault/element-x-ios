//
// Vault fork — ClientBuilder hook.
//

import MatrixRustSDK

#if IS_MAIN_APP

/// Stops the Rust SDK auto-creating a key backup on every login. Without an SSSS the
/// auto-created backup is an orphan that blocks recovery; Vault owns Secure Backup setup
/// via VaultAutoRecoveryService instead. Cross-signing auto-enable is left on upstream.
nonisolated struct VaultClientBuilderHook: ClientBuilderHookProtocol {
    func configure(_ builder: ClientBuilder) -> ClientBuilder {
        builder.autoEnableBackups(autoEnableBackups: false)
    }
}

#endif
