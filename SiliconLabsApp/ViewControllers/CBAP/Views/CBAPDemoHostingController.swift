import SwiftUI
import UIKit
import Combine

/// UIKit host for CBAP Demo — matches other demos: hide main tab bar, white back, single nav title.
final class CBAPDemoHostingController: UIHostingController<MainTabView> {

    private let viewModel: MainViewModel
    private var cancellables = Set<AnyCancellable>()
    private var didTearDownActivityLog = false

    convenience init() {
        let viewModel = MainViewModel()
        self.init(viewModel: viewModel)
    }

    init(viewModel: MainViewModel) {
        self.viewModel = viewModel
        super.init(rootView: MainTabView(viewModel: viewModel))
        hidesBottomBarWhenPushed = true
        viewModel.openCertificateHandler = { [weak self] in
            self?.pushCertificate()
        }
        viewModel.$passkeyToShow
            .receive(on: DispatchQueue.main)
            .sink { [weak self] passkey in
                self?.applyNavigationChrome(passkey: passkey)
            }
            .store(in: &cancellables)
    }

    @MainActor required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        viewModel.activityLogHelper.startSession()
        viewModel.activityLogHelper.logDemoStarted()
        viewModel.checkLocalChainOnLaunch()
        updateRightBarButtons()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Every entry into CBAP Demo (including after Cancel with wrong certs) must re-check.
        CertificateStore.shared.refreshDemoReadiness(forceCrypto: true)
        hideMainTabBarIfNeeded()
        additionalSafeAreaInsets.bottom = 0
        applyNavigationChrome(passkey: viewModel.passkeyToShow)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hideMainTabBarIfNeeded()
        collapsePhantomTabBarBottomInset()
        applyNavigationChrome(passkey: viewModel.passkeyToShow)
        // Wrong / incomplete certs → Certificate (no “Not all certificates selected” stay).
        presentCertificateIfNeeded()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        collapsePhantomTabBarBottomInset()
        // Avoid mutating nav items while a sheet/alert is presenting — that race
        // has caused EXC_BAD_ACCESS when tapping Scan Device.
        guard presentedViewController == nil else { return }
        hideSystemBackButton()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent {
            tearDownActivityLog(reason: "user_exit")
            removeNavigationAccentLinesFromNavigationBar()
            additionalSafeAreaInsets.bottom = 0
            navigationController?.tabBarController?.showTabBarAndUpdateFrames()
        }
    }

    private func hideMainTabBarIfNeeded() {
        guard let tabBarController,
              !tabBarController.tabBar.isHidden else { return }
        tabBarController.hideTabBarAndUpdateFrames()
    }

    /// While the tab bar is hidden, UIKit can still report its height in the bottom
    /// safe area — that pushes Start Adv / Scan up. Keep only the home-indicator inset.
    private func collapsePhantomTabBarBottomInset() {
        let bottom = view.safeAreaInsets.bottom
        let maxHomeIndicator: CGFloat = 34
        guard bottom > maxHomeIndicator + 1 else { return }
        additionalSafeAreaInsets.bottom += (maxHomeIndicator - bottom)
    }

    @objc func pushCertificate() {
        guard let nav = navigationController else { return }
        // Avoid stacking duplicate Certificate screens (Home onAppear + viewDidAppear).
        if nav.viewControllers.contains(where: { $0 is CBAPCertificateHostingController }) {
            if let certVC = nav.viewControllers.last(where: { $0 is CBAPCertificateHostingController }) {
                nav.popToViewController(certVC, animated: true)
            }
            return
        }
        nav.pushViewController(CBAPCertificateHostingController(), animated: true)
    }

    /// Opens Certificate whenever CBAP Home is shown without a valid default chain
    /// (Demo list selection, or return to CBAP home with wrong/incomplete certs).
    private func presentCertificateIfNeeded() {
        guard presentedViewController == nil else { return }
        guard navigationController?.topViewController === self else { return }
        let ready = CertificateStore.shared.refreshDemoReadiness(forceCrypto: true)
        guard !ready else { return }
        // Next run-loop so nav chrome / first layout finish before the push.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard self.navigationController?.topViewController === self else { return }
            guard !CertificateStore.shared.isReadyForDemo else { return }
            self.pushCertificate()
        }
    }

    @objc private func openActivityLog() {
        let logVC = SILCBAPActivityLogViewController(source: .currentSession)
        navigationController?.pushViewController(logVC, animated: true)
    }

    private func tearDownActivityLog(reason: String) {
        guard !didTearDownActivityLog else { return }
        didTearDownActivityLog = true
        viewModel.activityLogHelper.logDemoStopped()
        viewModel.stopPeripheral(logStop: false)
        viewModel.activityLogHelper.endSession(reason: reason)
    }

    /// Nav bar stays visible above the system Bluetooth pairing dialog — show passkey there.
    private func applyNavigationChrome(passkey: Int?) {
        navigationController?.navigationBar.tintColor = .white
        if let passkey {
            let code = String(format: "%06d", passkey)
            installWhiteBackAndTitle("Passkey \(code)")
        } else {
            installWhiteBackAndTitle("CBAP Demo")
        }
        hideSystemBackButton()
        updateRightBarButtons()
        addRedLineBelowNavigationBar()
    }

    private func updateRightBarButtons() {
        // rightBarButtonItems are laid out right→left, so [cert, logs] shows Logs then Cert L→R.
        let logsImage: UIImage? = {
            if let named = UIImage(named: "logsIcon") {
                return named.withRenderingMode(.alwaysTemplate)
            }
            let config = UIImage.SymbolConfiguration(pointSize: 17, weight: .regular)
            return UIImage(systemName: "list.bullet.rectangle", withConfiguration: config)?
                .withRenderingMode(.alwaysTemplate)
        }()
        let logsItem = UIBarButtonItem(
            image: logsImage,
            style: .plain,
            target: self,
            action: #selector(openActivityLog)
        )
        logsItem.tintColor = .white

        let certConfig = UIImage.SymbolConfiguration(pointSize: 17, weight: .regular)
        let certImage = UIImage(systemName: "doc.badge.plus", withConfiguration: certConfig)?
            .withRenderingMode(.alwaysTemplate)
        let certItem = UIBarButtonItem(
            image: certImage,
            style: .plain,
            target: self,
            action: #selector(pushCertificate)
        )
        certItem.tintColor = .white

        SILNavBarChrome.hideSharedBackground(on: certItem)
        SILNavBarChrome.hideSharedBackground(on: logsItem)
        navigationItem.rightBarButtonItems = [certItem, logsItem]
        SILNavBarChrome.hideSharedBackground(on: navigationItem)
        if let navigationBar = navigationController?.navigationBar {
            SILNavBarChrome.flatten(on: navigationBar)
        }
    }

    private func hideSystemBackButton() {
        navigationItem.hidesBackButton = true
        navigationItem.leftItemsSupplementBackButton = false
    }
}

/// Certificate screen as a normal UIKit push (no nested SwiftUI tab / nav chrome).
final class CBAPCertificateHostingController: UIHostingController<CertificateView> {

    convenience init() {
        self.init(rootView: CertificateView())
        hidesBottomBarWhenPushed = true
    }

    @MainActor required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override init(rootView: CertificateView) {
        super.init(rootView: rootView)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.tabBarController?.hideTabBarAndUpdateFrames()
        applyNavigationChrome(title: "Certificate")
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        applyNavigationChrome(title: "Certificate")
        updateInteractivePopGesture()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.interactivePopGestureRecognizer?.isEnabled = true
        if isMovingFromParent {
            removeNavigationAccentLinesFromNavigationBar()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        navigationItem.hidesBackButton = true
        navigationItem.leftItemsSupplementBackButton = false
    }

    override func leftAlignedTitleBackAction() {
        // Validate current defaults before Home (no silent leave on chain errors).
        switch CertificateStore.shared.validateForLeavingHome() {
        case .ok:
            leaveToCBAPHome()
        case .failed(let message):
            presentValidationFailedAlert(message: message)
        }
    }

    private func updateInteractivePopGesture() {
        // Always route leave through the back button so validation cannot be skipped.
        navigationController?.interactivePopGestureRecognizer?.isEnabled = false
    }

    /// Title "Certificate import failed"; Cancel = exit CBAP Demo, OK = stay.
    private func presentValidationFailedAlert(message: String) {
        let alert = UIAlertController(
            title: "Certificate import failed",
            message: "\(message)\n\nPlease select proper certificate",
            preferredStyle: .alert
        )
        // Cancel left (app red), OK right (dark text).
        let cancel = UIAlertAction(title: "Cancel", style: .default) { [weak self] _ in
            self?.leaveCBAPDemoToDemoTab()
        }
        cancel.setValue(UIColor.appPrimaryBrand, forKey: "titleTextColor")
        let ok = UIAlertAction(title: "OK", style: .default)
        ok.setValue(UIColor.appPrimaryText, forKey: "titleTextColor")
        alert.addAction(cancel)
        alert.addAction(ok)
        present(alert, animated: true)
    }

    /// Valid chain → return to CBAP Demo home (Certificate → CBAP Home).
    private func leaveToCBAPHome() {
        CertificateStore.shared.refreshDemoReadiness(forceCrypto: true)
        navigationController?.popViewController(animated: true)
    }

    /// Cancel on validation failure → exit CBAP Demo entirely back to the Demo tab.
    /// Next CBAP selection opens Certificate directly (no “Not all certificates selected”).
    private func leaveCBAPDemoToDemoTab() {
        CertificateStore.shared.markDemoNotReady()
        CertificateStore.shared.hydrateFromPersistence(restoreBundled: false)
        guard let nav = navigationController else { return }
        if let cbapIndex = nav.viewControllers.firstIndex(where: { $0 is CBAPDemoHostingController }),
           cbapIndex > 0 {
            nav.popToViewController(nav.viewControllers[cbapIndex - 1], animated: true)
        } else {
            nav.popToRootViewController(animated: true)
        }
    }

    private func applyNavigationChrome(title: String) {
        navigationController?.navigationBar.tintColor = .white
        installWhiteBackAndTitle(title)
        navigationItem.hidesBackButton = true
        navigationItem.leftItemsSupplementBackButton = false
        addRedLineBelowNavigationBar()
    }
}

// MARK: - Shared chrome (single white back — no system/red duplicate)

private extension UIViewController {
    func installWhiteBackAndTitle(_ text: String) {
        // Single custom-view cluster (same idea as LeftAlignedTitle / Matter): one bar
        // item so Liquid Glass cannot wrap back + title in a shared pill.
        let backButton = UIButton(type: .system)
        backButton.frame = CGRect(x: 0, y: 0, width: 36, height: 44)
        let config = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        if let chevron = UIImage(systemName: "chevron.backward", withConfiguration: config) {
            backButton.setImage(chevron.withRenderingMode(.alwaysTemplate), for: .normal)
        }
        backButton.tintColor = .white
        backButton.addTarget(self, action: #selector(leftAlignedTitleBackAction), for: .touchUpInside)

        let titleLabel = UILabel()
        titleLabel.text = text
        titleLabel.textAlignment = .left
        titleLabel.textColor = .white
        // Slightly larger when showing a passkey so digits stay readable above the system dialog.
        let isPasskey = text.hasPrefix("Passkey ")
        if isPasskey {
            titleLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 18, weight: .semibold)
        } else {
            titleLabel.font = UIFont(name: "Stolzl-Medium", size: 17)
                ?? .systemFont(ofSize: 17, weight: .medium)
        }
        titleLabel.sizeToFit()
        titleLabel.frame = CGRect(
            x: 36,
            y: 0,
            width: ceil(titleLabel.bounds.width),
            height: 44
        )

        let width = 36 + titleLabel.bounds.width
        let container = UIView(frame: CGRect(x: 0, y: 0, width: width, height: 44))
        container.isUserInteractionEnabled = true
        container.addSubview(backButton)
        container.addSubview(titleLabel)

        let leftItem = UIBarButtonItem(customView: container)
        SILNavBarChrome.hideSharedBackground(on: leftItem)

        navigationItem.hidesBackButton = true
        navigationItem.leftItemsSupplementBackButton = false
        navigationItem.leftBarButtonItems = [leftItem]
        navigationItem.title = ""
        SILNavBarChrome.hideSharedBackground(on: navigationItem)
        if let navigationBar = navigationController?.navigationBar {
            SILNavBarChrome.flatten(on: navigationBar)
        }
    }
}
