//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct AppLockSetupSettingsScreen: View {
    @ObservedObject var context: AppLockSetupSettingsScreenViewModel.Context
    
    var body: some View {
        Form {
            Section {
                ListRow(label: .plain(title: L10n.screenAppLockSettingsChangePin),
                        kind: .button { context.send(viewAction: .changePINCode) })
                    .accessibilityIdentifier(A11yIdentifiers.appLockSetupSettingsScreen.changePIN)
                
                if !context.viewState.isMandatory {
                    ListRow(label: .plain(title: L10n.screenAppLockSettingsRemovePin, role: .destructive),
                            kind: .button { context.send(viewAction: .disable) })
                        .accessibilityIdentifier(A11yIdentifiers.appLockSetupSettingsScreen.removePIN)
                }
            }
            
            if context.viewState.supportsBiometrics {
                Section {
                    ListRow(label: .plain(title: context.viewState.enableBiometricsTitle),
                            kind: .toggle($context.enableBiometrics))
                        .onChange(of: context.enableBiometrics) {
                            context.send(viewAction: .enableBiometricsChanged)
                        }
                }
            }

            // iSwiss Vault — duress PIN: a second PIN that wipes the local session instead of unlocking.
            Section {
                ListRow(label: .plain(title: "Codice di coercizione"),
                        details: .title(context.viewState.hasDuressPIN ? "Attivo — digitandolo l'app si svuota" : "Non impostato"),
                        kind: .button { context.presentDuressPINAlert = true })

                if context.viewState.hasDuressPIN {
                    ListRow(label: .plain(title: "Rimuovi codice di coercizione", role: .destructive),
                            kind: .button { context.send(viewAction: .removeDuressPIN) })
                }
            } footer: {
                Text("Un secondo PIN, diverso da quello vero. Se sei costretto a sbloccare l'app, digita questo: l'app si disconnette in silenzio e cancella tutti i dati locali, mostrando una schermata di accesso pulita. Il tuo account resta e puoi recuperarlo con le credenziali.")
            }
        }
        .compoundList()
        .navigationTitle(L10n.commonScreenLock)
        .navigationBarTitleDisplayMode(.inline)
        .alert(item: $context.alertInfo)
        .alert("Codice di coercizione", isPresented: $context.presentDuressPINAlert) {
            SecureField("PIN (4 cifre)", text: $context.duressPINText)
                .keyboardType(.numberPad)
            Button(L10n.actionCancel, role: .cancel) { context.duressPINText = "" }
            Button(L10n.actionConfirm) { context.send(viewAction: .confirmDuressPIN) }
        } message: {
            Text("Scegli un secondo PIN a 4 cifre, diverso dal PIN di sblocco.")
        }
    }
}

// MARK: - Previews

struct AppLockSetupSettingsScreen_Previews: PreviewProvider, TestablePreview {
    static let faceIDViewModel = AppLockSetupSettingsScreenViewModel(appLockService: AppLockServiceMock.mock(biometryType: .faceID))
    static let touchIDViewModel = AppLockSetupSettingsScreenViewModel(appLockService: AppLockServiceMock.mock(isMandatory: true, biometryType: .touchID))
    static let biometricsUnavailableViewModel = AppLockSetupSettingsScreenViewModel(appLockService: AppLockServiceMock.mock(biometryType: .none))
    
    static var previews: some View {
        ElementNavigationStack {
            AppLockSetupSettingsScreen(context: faceIDViewModel.context)
        }
        .previewDisplayName("Face ID")
        
        ElementNavigationStack {
            AppLockSetupSettingsScreen(context: touchIDViewModel.context)
        }
        .previewDisplayName("Touch ID (Mandatory)")
        
        ElementNavigationStack {
            AppLockSetupSettingsScreen(context: biometricsUnavailableViewModel.context)
        }
        .previewDisplayName("PIN only")
    }
}
