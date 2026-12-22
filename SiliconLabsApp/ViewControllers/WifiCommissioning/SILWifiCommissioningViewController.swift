//
//  SILWifiCommissioningViewController.swift
//  BlueGecko
//
//  Created by Grzegorz Janosz on 16/09/2021.
//  Copyright © 2021 SiliconLabs. All rights reserved.
//

import Foundation
import SVProgressHUD

protocol SILWifiCommissioningViewControllerDelegate {
    func onceDeviceIsConnect(isConnectedDevice: Bool, demoType: String, connectedPeripheral: CBPeripheral?, CentralManager: SILCentralManager)
}

class SILWifiCommissioningViewController: UIViewController, SILWifiCommissioningPasswordPopupDelegate, SILWifiCommissioningViewModelDelegate, SILWifiCommissioningDisconnectPopupDelegate, WYPopoverControllerDelegate, UIGestureRecognizerDelegate {
    
    @IBOutlet weak var onStartDisconnectView: UIView!
    @IBOutlet weak var tableView: UITableView!
    @IBOutlet weak var firmwareVersionLabel: UILabel!
    @IBOutlet weak var firmwareVersionBar: UIView!
    private let refreshControl = UIRefreshControl()
    
    var centralManager: SILCentralManager!
    var connectedPeripheral: CBPeripheral!
    
    private var popover: WYPopoverController?
    private var pendingPasswordAccessPoint: SILWifiCommissioningAccessPoint?
    private var viewModel: SILWifiCommissioningViewModel!
    private var cellModels = [SILWifiCommissioningAPCellViewModel]()
    
    private var disposeBag = SILObservableTokenBag()
    var demoScreenName: String = ""
    var delegateWifiCommissioning:SILWifiCommissioningViewControllerDelegate?
    
    var isBleDisconnectFlow: Bool = false
    private var loaderTimer: Timer?

    private let commissioningActivityLogHelper = SILWifiCommissioningActivityLogHelper()
    private let sensorsActivityLogHelper = SILWifiSensorsActivityLogHelper()
    private let awsIoTActivityLogHelper = SILAWSIoTActivityLogHelper()
    private let smartLockActivityLogHelper = SILSmartLockActivityLogHelper()
    private(set) var sensorsActivityLogHelperForHandoff: SILWifiSensorsActivityLogHelper?
    private(set) var awsIoTActivityLogHelperForHandoff: SILAWSIoTActivityLogHelper?
    private(set) var smartLockActivityLogHelperForHandoff: SILSmartLockActivityLogHelper?
    private var didTearDown = false
    private var isExitingIntentionally = false
    private var isHandingOffToGatewayDemo = false

    private var isStandaloneActivityLoggingEnabled: Bool {
        demoScreenName == "typeWifiCommissioning"
    }

    private var isWifiSensorsActivityLoggingEnabled: Bool {
        demoScreenName == "typeWifiSensor"
    }

    private var isAWSIoTActivityLoggingEnabled: Bool {
        demoScreenName == "typeAWSIoT"
    }

    private var isSmartLockActivityLoggingEnabled: Bool {
        demoScreenName == "typeSmartLock"
    }

    private var isActivityLoggingEnabled: Bool {
        isStandaloneActivityLoggingEnabled || isWifiSensorsActivityLoggingEnabled || isAWSIoTActivityLoggingEnabled || isSmartLockActivityLoggingEnabled
    }

    private var activeActivityLogHelper: SILWifiCommissioningActivityLogging? {
        if isStandaloneActivityLoggingEnabled {
            return commissioningActivityLogHelper
        }
        if isWifiSensorsActivityLoggingEnabled {
            return sensorsActivityLogHelper
        }
        if isAWSIoTActivityLoggingEnabled {
            return awsIoTActivityLogHelper
        }
        if isSmartLockActivityLoggingEnabled {
            return smartLockActivityLogHelper
        }
        return nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        viewModel = SILWifiCommissioningViewModel(centralManager: centralManager, connectedPeripheral: connectedPeripheral)
        if isStandaloneActivityLoggingEnabled {
            commissioningActivityLogHelper.startSession()
            commissioningActivityLogHelper.logDemoStarted(deviceName: connectedPeripheral.name ?? "Device")
            viewModel.activityLogHelper = commissioningActivityLogHelper
        } else if isWifiSensorsActivityLoggingEnabled {
            sensorsActivityLogHelper.startSession()
            sensorsActivityLogHelper.logDemoStarted(deviceName: connectedPeripheral.name ?? "Device")
            viewModel.activityLogHelper = sensorsActivityLogHelper
        } else if isAWSIoTActivityLoggingEnabled {
            awsIoTActivityLogHelper.startSession()
            awsIoTActivityLogHelper.logDemoStarted(deviceName: connectedPeripheral.name ?? "Device")
            viewModel.activityLogHelper = awsIoTActivityLogHelper
        } else if isSmartLockActivityLoggingEnabled {
            smartLockActivityLogHelper.startSession()
            smartLockActivityLogHelper.logDemoStarted(deviceName: connectedPeripheral.name ?? "Device")
            viewModel.activityLogHelper = smartLockActivityLogHelper
        }
        viewModel.delegate = self
        viewModel.viewDidLoad()
        subscribeToViewModel()
        viewModel.viewWillAppear()
        setupTableRefreshControl()
        setupNavigationBar()
    }
    
    private func setupNavigationBar() {
        self.navigationItem.hidesBackButton = true

        let backImage = UIImage(systemName: "chevron.backward")?
            .withConfiguration(UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold))
            .withTintColor(.white, renderingMode: .alwaysOriginal)
        let backButton = UIBarButtonItem(image: backImage,
                                         style: .plain,
                                         target: self,
                                         action: #selector(backButtonTapped))

        let titleLabel = UILabel()
        titleLabel.text = "Wifi Commissioning"
        titleLabel.textAlignment = .center
        titleLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 21)
        let titleItem = UIBarButtonItem(customView: titleLabel)

        self.navigationItem.leftBarButtonItems = [backButton, titleItem]
        self.navigationItem.title = ""

        if isActivityLoggingEnabled {
            let activityLogButton = UIBarButtonItem(image: UIImage(named: "logsIcon"),
                                                    style: .plain,
                                                    target: self,
                                                    action: #selector(activityLogBarButtonTapped(_:)))
            navigationItem.rightBarButtonItem = activityLogButton
        }
    }

    @objc private func activityLogBarButtonTapped(_ sender: UIBarButtonItem) {
        openActivityLog()
    }

    private func openActivityLog() {
        let logViewController = SILDemoActivityLogViewController(source: .currentSession)
        navigationController?.pushViewController(logViewController, animated: true)
    }
    
    @objc private func backButtonTapped() {
        if isStandaloneActivityLoggingEnabled {
            exitDemoFromUserBackAction()
        } else if isWifiSensorsActivityLoggingEnabled {
            exitWifiSensorsCommissioningFromUserBackAction()
        } else if isAWSIoTActivityLoggingEnabled {
            exitAWSIoTCommissioningFromUserBackAction()
        } else if isSmartLockActivityLoggingEnabled {
            exitSmartLockCommissioningFromUserBackAction()
        } else {
            self.navigationController?.popViewController(animated: true)
        }
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        addRedLineBelowNavigationBar()
        setupShadows()
        self.navigationController?.tabBarController?.hideTabBarAndUpdateFrames()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        navigationController?.interactivePopGestureRecognizer?.delegate = self
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        
        if isStandaloneActivityLoggingEnabled || isWifiSensorsActivityLoggingEnabled || isAWSIoTActivityLoggingEnabled || isSmartLockActivityLoggingEnabled {
            // Keep BLE connected and subscriptions active while Activity Log is pushed.
        } else if isHandingOffToGatewayDemo || isBleDisconnectFlow {
            disposeBag.invalidateTokens()
        } else {
            viewModel.viewWillDisappear()
            disposeBag.invalidateTokens()
        }
        self.navigationController?.tabBarController?.showTabBarAndUpdateFrames()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        isHandingOffToGatewayDemo = false
    }
    
    // MARK: Setup methods
    
    private func setupShadows() {
        self.firmwareVersionBar.superview?.bringSubviewToFront(firmwareVersionBar)
        self.firmwareVersionBar.addShadow()
    }
    
    private func setupTableRefreshControl() {
        refreshControl.attributedTitle = NSAttributedString(string: "Pull to refresh")
        refreshControl.addTarget(self, action: #selector(self.refresh), for: .valueChanged)
        tableView.addSubview(refreshControl)
    }
    
    private func subscribeToViewModel() {
        viewModel.newState().observe { state in
            switch state {
            case .bluetoothDisabled:
                if self.isActivityLoggingEnabled {
                    self.showBluetoothDisabledWarningWithActivityLog()
                } else {
                    self.showBluetoothDisabledWarning()
                }
                
            case .failure(let reason):
                SVProgressHUD.showError(withStatus: reason)
                self.dismissLoaderTimer()
                if self.isActivityLoggingEnabled {
                    if reason.contains("unexpectedly disconnected") {
                        self.handleUnexpectedDisconnect()
                    } else if reason.contains("Timeout expired") {
                        self.activeActivityLogHelper?.logTimeoutExpired(context: reason)
                        self.tearDown(endReason: "timeout", disconnectDevice: false)
                    } else {
                        self.tearDown(endReason: "failure", disconnectDevice: false)
                    }
                    self.popToDemoHome()
                } else {
                    self.navigationController?.popViewController(animated: true)
                }
                
            case .discoveringServicesAndCharacteristicsStarted:
                SVProgressHUD.show(withStatus: "Connecting to device...")
                self.loaderTimer?.invalidate()
                self.loaderTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: false) { [weak self] _ in
                    guard let self = self else { return }
                    SVProgressHUD.dismiss()
                    if self.isActivityLoggingEnabled {
                        self.activeActivityLogHelper?.logLoaderTimeout()
                    }
                    self.showToast(message: "Access Point connection failed. Please ensure your APs are powered on and within range.", toastType: .disconnectionError, shouldHasSizeOfText: false, position: .bottom, completion: {})
                    self.loaderTimer = nil
                }
                
            case .firmwareVersionRead(let version):
                self.firmwareVersionLabel.text = version
                
            case .checkingStatusFinished(let isConnected):
                SVProgressHUD.dismiss()
                self.dismissLoaderTimer()

                if !isConnected {
                    self.viewModel.scan()
                } else {
                    //self.showOnStartDisconnectView()
                    if self.demoScreenName == "typeWifiSensor" {
                        self.handOffToGatewayDemo(demoType: self.demoScreenName)
                    } else if self.demoScreenName == "typeAWSIoT" {
                        self.handOffToGatewayDemo(demoType: self.demoScreenName)
                    } else if self.demoScreenName == "typeSmartLock" {
                        self.handOffToGatewayDemo(demoType: self.demoScreenName,
                                                  connectedPeripheral: self.connectedPeripheral)
                    } else if self.demoScreenName == "typeSmartLockDMP" {
                        self.handOffToGatewayDemo(demoType: self.demoScreenName,
                                                  connectedPeripheral: self.connectedPeripheral)
                    } else {
                        self.showOnStartDisconnectView()
                        if self.isStandaloneActivityLoggingEnabled {
                            self.commissioningActivityLogHelper.logAlreadyConnectedOverlayShown()
                        }
                    }
                    
                }
            case .disconnectingStarted:
                SVProgressHUD.show(withStatus: "Disconnecting from access point...")
                
            case .disconnectingFinished:
                SVProgressHUD.dismiss()
                self.dismissLoaderTimer()
                if self.isActivityLoggingEnabled {
                    self.activeActivityLogHelper?.logWifiDisconnectSuccess()
                }
                self.hideOnStartDisconnectView()
                self.showToast(message: "Access Point disconnected successfuly", toastType: .info, completion: {})
                self.viewModel.scan()
                
            case .unexpectedlyDisconnected:
                if self.isActivityLoggingEnabled {
                    self.activeActivityLogHelper?.logWifiUnexpectedDisconnect()
                }
                self.showToast(message: "Access Point disconnected enexpectedly", toastType: .info, completion: {})
                self.viewModel.scan()
                
            case .scanning:
                if self.isActivityLoggingEnabled {
                    self.activeActivityLogHelper?.logScanStarted(refresh: self.refreshControl.isRefreshing)
                }
                SVProgressHUD.show(withStatus: "Scanning for access points...")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    SVProgressHUD.dismiss()
                    self.dismissLoaderTimer()
                }
                
            case .connectingStarted:
                SVProgressHUD.show(withStatus: "Connecting to access point...")
                
            case .connected:
                SVProgressHUD.dismiss()
                self.dismissLoaderTimer()

                self.showToast(message: "Access Point connected successfuly", toastType: .info, completion: {})
                if self.demoScreenName == "typeWifiSensor" {
                    self.handOffToGatewayDemo(demoType: self.demoScreenName)
                } else if self.demoScreenName == "typeAWSIoT" {
                    self.handOffToGatewayDemo(demoType: self.demoScreenName)
                } else if self.demoScreenName == "typeSmartLock" {
                    self.handOffToGatewayDemo(demoType: self.demoScreenName,
                                              connectedPeripheral: self.connectedPeripheral)
                } else if self.demoScreenName == "typeSmartLockDMP" {
                    self.handOffToGatewayDemo(demoType: self.demoScreenName,
                                              connectedPeripheral: self.connectedPeripheral)
                }
                
            case .connectionFailed:
                SVProgressHUD.dismiss()
                if self.isActivityLoggingEnabled {
                    self.activeActivityLogHelper?.logWifiConnectFailed()
                }
                self.showToast(message: "Access Point connection failed. Please check the password and try again.",
                               toastType: .disconnectionError,
                               shouldHasSizeOfText: false,
                               position: .top,
                               completion: {})
                self.dismissLoaderTimer()
            default:
                break
            }
        }.putIn(bag: disposeBag)
        
        viewModel.accessPointsCellModels.observe { cellModels in
            self.cellModels = cellModels
            print("ALL AP LIST ******** : \(self.cellModels)")
            self.refreshControl.endRefreshing()
            self.tableView.reloadData()
        }.putIn(bag: disposeBag)
    }
    
    private func dismissLoaderTimer() {
        self.loaderTimer?.invalidate()
        self.loaderTimer = nil
    }

    private func handOffToGatewayDemo(demoType: String,
                                      connectedPeripheral: CBPeripheral? = nil) {
        isHandingOffToGatewayDemo = true
        if isWifiSensorsActivityLoggingEnabled {
            sensorsActivityLogHelperForHandoff = sensorsActivityLogHelper
            viewModel.activityLogHelper = nil
        } else if isAWSIoTActivityLoggingEnabled {
            awsIoTActivityLogHelperForHandoff = awsIoTActivityLogHelper
            viewModel.activityLogHelper = nil
        } else if isSmartLockActivityLoggingEnabled {
            smartLockActivityLogHelperForHandoff = smartLockActivityLogHelper
            viewModel.activityLogHelper = nil
        }
        navigationController?.popViewController(animated: false)
        delegateWifiCommissioning?.onceDeviceIsConnect(isConnectedDevice: true,
                                                       demoType: demoType,
                                                       connectedPeripheral: connectedPeripheral,
                                                       CentralManager: centralManager)
    }
    
    // MARK: Button actions
    
    @IBAction func disconnectOnStart(_ sender: UIButton) {
        self.showDisconnectPopup()
    }
    
    @objc func refresh(_ sender: AnyObject) {
        if self.viewModel.wifiCommissioningState.value != .connected {
            self.viewModel.scan()
        } else {
            self.refreshControl.endRefreshing()
        }
    }
    
    // MARK: Show popups methods
    
    private func displayPasswordPopup(accessPoint: SILWifiCommissioningAccessPoint) {
        pendingPasswordAccessPoint = accessPoint
        let passwordPopup = SILWifiCommissioningPasswordPopup()
        passwordPopup.accessPoint = accessPoint
        passwordPopup.delegate = self
        popover = WYPopoverController.sil_presentCenterPopover(withContentViewController: passwordPopup,
                                                                                 presenting: self,
                                                                                 delegate: self,
                                                                                 animated: true)
    }
    
    private func showDisconnectPopup(description: String) {
        if isActivityLoggingEnabled {
            activeActivityLogHelper?.logDisconnectPopupShown(context: description)
        }
        let disconnectPopup = SILWifiCommissioningDisconnectPopup()
        disconnectPopup.descriptionText = description
        disconnectPopup.delegate = self
        popover = WYPopoverController.sil_presentCenterPopover(withContentViewController: disconnectPopup,
                                                                                 presenting: self,
                                                                                 delegate: self,
                                                                                 animated: true)
    }
    
    private func showBluetoothDisabledWarning() {
        let bluetoothDisabledAlert = SILBluetoothDisabledAlert.wifiCommissioning
        self.alertWithOKButton(title: bluetoothDisabledAlert.title, message: bluetoothDisabledAlert.message) { _ in
            self.navigationController?.popViewController(animated: true)
        }
    }

    private func showBluetoothDisabledWarningWithActivityLog() {
        let bluetoothDisabledAlert = SILBluetoothDisabledAlert.wifiCommissioning
        self.alertWithOKButton(title: bluetoothDisabledAlert.title, message: bluetoothDisabledAlert.message) { [weak self] _ in
            guard let self = self, !self.didTearDown else { return }
            self.activeActivityLogHelper?.logBluetoothDisabled()
            self.tearDown(endReason: "bluetooth_disabled", disconnectDevice: false)
            self.popToDemoHome()
        }
    }

    private func exitWifiSensorsCommissioningFromUserBackAction() {
        guard isWifiSensorsActivityLoggingEnabled, !didTearDown else { return }
        isExitingIntentionally = true
        let deviceName = connectedPeripheral?.name ?? "Device"
        SVProgressHUD.showError(withStatus: "Disconnecting…")
        performUserExitTeardown(deviceName: deviceName, helper: sensorsActivityLogHelper)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.popToDemoHome()
            SVProgressHUD.dismiss()
        }
    }

    private func exitAWSIoTCommissioningFromUserBackAction() {
        guard isAWSIoTActivityLoggingEnabled, !didTearDown else { return }
        isExitingIntentionally = true
        let deviceName = connectedPeripheral?.name ?? "Device"
        SVProgressHUD.showError(withStatus: "Disconnecting…")
        performUserExitTeardown(deviceName: deviceName, helper: awsIoTActivityLogHelper)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.popToDemoHome()
            SVProgressHUD.dismiss()
        }
    }

    private func exitSmartLockCommissioningFromUserBackAction() {
        guard isSmartLockActivityLoggingEnabled, !didTearDown else { return }
        isExitingIntentionally = true
        let deviceName = connectedPeripheral?.name ?? "Device"
        SVProgressHUD.showError(withStatus: "Disconnecting…")
        performUserExitTeardown(deviceName: deviceName, helper: smartLockActivityLogHelper)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.popToDemoHome()
            SVProgressHUD.dismiss()
        }
    }

    private func exitDemoFromUserBackAction(shouldNavigateHome: Bool = true) {
        guard isStandaloneActivityLoggingEnabled, !didTearDown else {
            if !isStandaloneActivityLoggingEnabled {
                navigationController?.popViewController(animated: true)
            }
            return
        }
        isExitingIntentionally = true

        let deviceName = connectedPeripheral?.name ?? "Device"
        let destinationHome = demoHomeViewController()

        SVProgressHUD.showError(withStatus: "Disconnecting…")

        performUserExitTeardown(deviceName: deviceName, helper: commissioningActivityLogHelper)

        let finishExit: () -> Void = {
            SVProgressHUD.dismiss()
            if let destinationHome = destinationHome {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    destinationHome.showToast(message: "\(deviceName) disconnected.", toastType: .disconnectionError) {}
                }
            }
        }

        guard shouldNavigateHome else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: finishExit)
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.popToDemoHome()
            finishExit()
        }
    }

    private func performUserExitTeardown(deviceName: String, helper: SILWifiCommissioningActivityLogging) {
        guard !didTearDown else { return }
        didTearDown = true

        helper.logDemoStopped(deviceName: deviceName)
        viewModel.activityLogHelper = nil
        disposeBag.invalidateTokens()
        viewModel.viewWillDisappear()
        helper.logAppDisconnected(deviceName: deviceName)
        helper.endSession(reason: "user_exit")
    }

    private func handleUnexpectedDisconnect() {
        guard !didTearDown, !isExitingIntentionally else { return }
        let deviceName = connectedPeripheral?.name ?? "Device"
        SVProgressHUD.dismiss()
        activeActivityLogHelper?.logDisconnected()
        tearDown(endReason: "device_disconnected", disconnectDevice: false)
        popToDemoHome(andShowMessage: "\(deviceName) disconnected.", toastType: .disconnectionError)
    }

    private func tearDown(endReason: String, disconnectDevice: Bool) {
        guard !didTearDown else { return }
        didTearDown = true
        viewModel.activityLogHelper = nil
        disposeBag.invalidateTokens()
        if disconnectDevice {
            viewModel.viewWillDisappear()
        }
        activeActivityLogHelper?.endSession(reason: endReason)
    }

    private func demoHomeViewController() -> UIViewController? {
        navigationController?.viewControllers.first(where: { $0 is SILAppSelectionViewController })
    }

    private func popToDemoHome(andShowMessage message: String? = nil, toastType: ToastType = .disconnectionError) {
        guard let navigationController = navigationController else { return }

        if let demoHome = demoHomeViewController() {
            navigationController.popToViewController(demoHome, animated: true)
        } else {
            navigationController.popToRootViewController(animated: true)
        }

        guard let message = message else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            navigationController.showToast(message: message, toastType: toastType) {}
        }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer == navigationController?.interactivePopGestureRecognizer {
            if navigationController?.topViewController != self {
                return true
            }
            if isActivityLoggingEnabled {
                if isStandaloneActivityLoggingEnabled {
                    exitDemoFromUserBackAction()
                } else if isWifiSensorsActivityLoggingEnabled {
                    exitWifiSensorsCommissioningFromUserBackAction()
                } else if isAWSIoTActivityLoggingEnabled {
                    exitAWSIoTCommissioningFromUserBackAction()
                } else if isSmartLockActivityLoggingEnabled {
                    exitSmartLockCommissioningFromUserBackAction()
                }
                return false
            }
        }
        return true
    }
    
    private func showOnStartDisconnectView() {
        self.onStartDisconnectView.isHidden = false
    }
    
    private func hideOnStartDisconnectView() {
        self.onStartDisconnectView.isHidden = true
    }
    
    // MARK: SILWifiCommissioningDisconnectPopupDelegate
    
    func didTappedYesButton() {
        self.popover?.dismissPopover(animated: true)
        self.navigationController?.navigationBar.tintColor = .white
        if isActivityLoggingEnabled {
            activeActivityLogHelper?.logDisconnectConfirmed()
        }
        self.viewModel.disconnectCurrentAp()
    }
    
    func didTappedNoButton() {
        self.popover?.dismissPopover(animated: true)
        self.navigationController?.navigationBar.tintColor = .white
        if isActivityLoggingEnabled {
            activeActivityLogHelper?.logDisconnectCancelled()
        }
    }
    
    // MARK: SILWifiCommissioningViewModelDelegate
    
    func showDisconnectNeededPopup() {
        if isActivityLoggingEnabled {
            activeActivityLogHelper?.logSwitchAPBlocked()
        }
        let description = "You have to disconnect with current access point to connect with another one.\nDo you want to do this?"
        showDisconnectPopup(description: description)
    }
    
    func showDisconnectPopup() {
        let description = "Do you want to disconnect the access point?"
        showDisconnectPopup(description: description)
    }
    
    func showPasswordPopup(_ ap: SILWifiCommissioningAccessPoint) {
        if isActivityLoggingEnabled {
            activeActivityLogHelper?.logAccessPointSelected(name: ap.name, security: ap.securityType)
            activeActivityLogHelper?.logPasswordPopupShown(network: ap.name)
        }
        self.displayPasswordPopup(accessPoint: ap)
    }
    
    // MARK: SILWifiCommissioningPasswordPopupDelegate
    
    func didTappedOKButton(accessPoint: SILWifiCommissioningAccessPoint, password: String) {
        if isActivityLoggingEnabled {
            activeActivityLogHelper?.logPasswordConfirmed(network: accessPoint.name, passwordLength: password.count)
        }
        popover?.dismissPopover(animated: true) {
            self.navigationController?.navigationBar.tintColor = .white
            self.viewModel.joinAP(accessPoint, password: password)
        }
    }
    
    func didTappedCancelButton() {
        if isActivityLoggingEnabled {
            let network = pendingPasswordAccessPoint?.name ?? "Network"
            activeActivityLogHelper?.logPasswordPopupCancelled(network: network)
        }
        pendingPasswordAccessPoint = nil
        popover?.dismissPopover(animated: true)
        self.navigationController?.navigationBar.tintColor = .white
    }

    func didEnterInvalidPassword(accessPoint: SILWifiCommissioningAccessPoint) {
        if isActivityLoggingEnabled {
            activeActivityLogHelper?.logInvalidPassword(network: accessPoint.name)
        }
    }
    
    func popoverControllerDidDismissPopover(_ popoverController: WYPopoverController!) {
        self.popover = nil
        self.navigationController?.navigationBar.tintColor = .white
    }
}

extension SILWifiCommissioningViewController: UITableViewDelegate, UITableViewDataSource {
    func numberOfSections(in tableView: UITableView) -> Int {
        return cellModels.count
    }
    
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return 1
    }
    
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cellViewModel = cellModels[indexPath.section]
        
        let cellView = tableView.dequeueReusableCell(withIdentifier: cellViewModel.reusableIdentifier) as! SILCellView
        cellView.setViewModel(cellViewModel)
        let cell = cellView as! UITableViewCell
        return cell
    }
    
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let selectedCellModel = cellModels[indexPath.section]
        selectedCellModel.select()
    }
    
    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        SILTableViewWithShadowCells.tableView(tableView, willDisplay: cell, forRowAt: indexPath)
        cell.layer.shouldRasterize = true
        cell.layer.rasterizationScale = UIScreen.main.scale
        DispatchQueue.main.async {
            cell.layer.zPosition = CGFloat(tableView.numberOfRows(inSection: indexPath.section) - indexPath.row)
            tableView.setNeedsLayout()
            tableView.layoutIfNeeded()
        }
    }
    
    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        if let _ = cellModels[indexPath.section] as? SILWifiCommissioningConnectedAPCellViewModel {
            return 120.0
        }
        return 100.0
    }
    
    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        return SILTableViewWithShadowCells.tableView(tableView, viewForHeaderInSection: section, withHeight: 4.0)
    }
    
    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
        return SILTableViewWithShadowCells.tableView(tableView, viewForFooterInSection: section, withHeight: 4.0)
    }
    
    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        return 4.0
    }
    
    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        return 4.0
    }
}
