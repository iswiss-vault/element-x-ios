//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

typealias AppLockScreenViewModelType = StateStoreViewModel<AppLockScreenViewState, AppLockScreenViewAction>

class AppLockScreenViewModel: AppLockScreenViewModelType, AppLockScreenViewModelProtocol {
    private let appLockService: AppLockServiceProtocol
    private let duressPINStore: DuressPINStore
    private var actionsSubject: PassthroughSubject<AppLockScreenViewModelAction, Never> = .init()

    var actions: AnyPublisher<AppLockScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }

    init(appLockService: AppLockServiceProtocol, duressPINStore: DuressPINStore = DuressPINStore()) {
        self.appLockService = appLockService
        self.duressPINStore = duressPINStore
        
        super.init(initialViewState: AppLockScreenViewState(bindings: .init()))
        
        appLockService.numberOfPINAttempts
            .weakAssign(to: \.state.numberOfPINAttempts, on: self)
            .store(in: &cancellables)
        
        context.$viewState
            .map(\.bindings.pinCode)
            .removeDuplicates()
            .debounce(for: 0.05, scheduler: DispatchQueue.main) // Allow the last digit to be briefly shown
            .sink { [weak self] pinCode in
                guard pinCode.count == 4 else { return }
                self?.submit(pinCode)
            }
            .store(in: &cancellables)
        
        showForceLogoutAlertIfNeeded()
    }
    
    // MARK: - Public
    
    override func process(viewAction: AppLockScreenViewAction) {
        MXLog.info("View model: received view action: \(viewAction)")
        
        switch viewAction {
        case .clearPINCode:
            state.bindings.pinCode = ""
        case .forgotPIN:
            handleForgotPIN()
        }
    }
    
    // MARK: - Private
    
    private func submit(_ pinCode: String) {
        if appLockService.unlock(with: pinCode) {
            actionsSubject.send(.appUnlocked)
            return
        }
        // Vault — duress PIN: a valid-looking alternative that, instead of unlocking, wipes the
        // local session and lands on a clean login screen. Checked after the real PIN fails and
        // triggered silently, so coercion reveals nothing.
        if duressPINStore.isDuressPINCode(pinCode) {
            state.bindings.pinCode = ""
            forceLogout()
            return
        }
        handleInvalidPIN()
    }
    
    private func handleForgotPIN() {
        state.bindings.alertInfo = .init(id: .confirmResetPIN,
                                         title: L10n.screenAppLockSignoutAlertTitle,
                                         message: L10n.screenAppLockSignoutAlertMessage,
                                         primaryButton: .init(title: L10n.actionOk) { self.forceLogout() },
                                         secondaryButton: .init(title: L10n.actionCancel, role: .cancel, action: nil))
    }
    
    private func handleInvalidPIN() {
        MXLog.warning("Invalid PIN code entered.")
        showForceLogoutAlertIfNeeded()
    }
    
    private func showForceLogoutAlertIfNeeded() {
        if state.numberOfPINAttempts >= state.maximumAttempts {
            state.bindings.alertInfo = .init(id: .forcedLogout,
                                             title: L10n.screenAppLockSignoutAlertTitle,
                                             message: L10n.screenAppLockSignoutAlertMessage,
                                             primaryButton: .init(title: L10n.actionOk) { self.forceLogout() })
        }
    }
    
    private func forceLogout() {
        state.forcedLogoutIndicator = UserIndicator(type: .modal, title: L10n.commonSigningOut, persistent: true)
        actionsSubject.send(.forceLogout)
    }
}
