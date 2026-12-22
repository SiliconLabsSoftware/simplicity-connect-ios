//
//  EnvironmentDemoViewController.swift
//  Thunderboard
//
//  Copyright © 2016 Silicon Labs. All rights reserved.
//

import UIKit
import RxSwift
import RxCocoa
import SVProgressHUD

class EnvironmentDemoViewController: DemoViewController, EnvironmentDemoInteractionOutput, UICollectionViewDelegate, SILThunderboardConnectedDeviceBar, ConnectedDeviceDelegate {
    
    var connectedDeviceView: ConnectedDeviceBarView?
    var connectedDeviceBarHeight: CGFloat = 70.0

    @IBOutlet var collectionView: UICollectionView!
    var interaction: EnvironmentDemoInteraction?
    var deviceConnector: DeviceConnection?
    
    private let activityLogHelper = SILEnvironmentActivityLogHelper()
    private var didTearDown = false
    private var isExitingIntentionally = false
    
    fileprivate var dataSource = EnvironmentDemoCollectionViewDataSource()
    
    let disposeBag = DisposeBag()
    
    override func viewDidLoad() {
        super.viewDidLoad()
        activityLogHelper.startSession()
        interaction?.configureActivityLogging(with: activityLogHelper)
        let deviceName = interaction?.connectedDeviceName ?? "Unknown"
        activityLogHelper.logDemoStarted(deviceName: deviceName)
        if let bleDevice = interaction?.connectedBleDevice {
            activityLogHelper.logGATTDiscoverySummary(from: bleDevice)
        }
        setupNavigationBar()
        
        collectionView.contentInset = UIEdgeInsets(top: 0, left: 7, bottom: 0, right: 7)
        collectionView.backgroundColor = UIColor.clear
        collectionView.delegate = self
        
        dataSource.activeViewModels.debounce(.milliseconds(500), scheduler: MainScheduler.instance).bind(to: collectionView.rx.items(cellIdentifier: EnvironmentCollectionViewCell.cellIdentifier, cellType: EnvironmentCollectionViewCell.self)){(_, element, cell) in
            cell.configureCell(with: element)
        }.disposed(by: disposeBag)
        
        collectionView.rx.itemSelected.withLatestFrom(dataSource.activeViewModels).debug().subscribe(onNext: { [weak self] viewModels in
            guard let strongSelf = self,
                let indexPath = strongSelf.collectionView.indexPathsForSelectedItems?.first,
                indexPath.item < viewModels.count else {
                    return
            }
            let viewModel = viewModels[indexPath.item]
            if viewModel.capability == .hallEffectState {
                if strongSelf.dataSource.currentHallEffectState == .tamper {
                    strongSelf.interaction?.resetTamperState()
                } else {
                    print("Current state is not tamper")
                }
            }
        }).disposed(by: disposeBag)
        
        NotificationCenter.default.addObserver(forName: SettingsViewController.temperatureSettingUpdated, object: nil, queue: nil) { (notification) in
            self.dataSource.update()
        }
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        addRedLineBelowNavigationBar()
        self.navigationController?.navigationBar.tintColor = .white
        self.interaction?.checkMissingSensors()
        self.interaction?.updateView()
        self.navigationController?.tabBarController?.hideTabBarAndUpdateFrames()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        navigationController?.interactivePopGestureRecognizer?.delegate = self
    }
    
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if (isMovingFromParent || isBeingDismissed) && !didTearDown {
            exitDemoFromUserBackAction(shouldNavigateHome: false)
        }
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        self.navigationController?.tabBarController?.showTabBarAndUpdateFrames()
    }
    
    private func setupNavigationBar() {
        setLeftAlignedTitle("Environment")

        let settingsButton = UIBarButtonItem(image: UIImage(systemName: "gearshape"),
                                              style: .plain,
                                              target: self,
                                              action: #selector(settingsBarButtonTapped(_:)))
        let activityLogButton = UIBarButtonItem(image: UIImage(named: "logsIcon"),
                                                style: .plain,
                                                target: self,
                                                action: #selector(activityLogBarButtonTapped(_:)))
        navigationItem.rightBarButtonItems = [activityLogButton, settingsButton]
    }

    @objc private func settingsBarButtonTapped(_ sender: UIBarButtonItem) {
        presentSettings()
    }

    @objc private func activityLogBarButtonTapped(_ sender: UIBarButtonItem) {
        openActivityLog()
    }
    
    private func openActivityLog() {
        let logViewController = SILDemoActivityLogViewController(source: .currentSession)
        navigationController?.pushViewController(logViewController, animated: true)
    }
    
    private func presentSettings() {
        let settings = UIStoryboard(name: "SettingsViewController", bundle: nil).instantiateViewController(withIdentifier: "SettingsViewController") as! SettingsNavigationController
        navigationController?.present(settings, animated: true, completion: nil)
    }

    override func leftAlignedTitleBackAction() {
        exitDemoFromUserBackAction()
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer == navigationController?.interactivePopGestureRecognizer {
            if navigationController?.topViewController != self {
                return true
            }
            exitDemoFromUserBackAction()
            return false
        }
        return false
    }

    private func isDeviceCurrentlyConnected() -> Bool {
        guard let bleDevice = interaction?.connectedBleDevice else { return false }
        if let connector = deviceConnector, connector.isConnectedToDevice(bleDevice) {
            return true
        }
        return bleDevice.cbPeripheral?.state == .connected
    }

    private func demoHomeViewController() -> UIViewController? {
        navigationController?.viewControllers.first(where: { $0 is SILAppSelectionViewController })
    }

    private func exitDemoFromUserBackAction(shouldNavigateHome: Bool = true) {
        guard !didTearDown else { return }
        isExitingIntentionally = true

        let deviceName = interaction?.connectedDeviceName ?? "Device"
        let wasConnected = isDeviceCurrentlyConnected()
        let destinationHome = demoHomeViewController()
        let connector = deviceConnector

        if wasConnected {
            SVProgressHUD.showError(withStatus: "Disconnecting Environment...")
        }

        performUserExitTeardown(deviceName: deviceName, shouldDisconnect: wasConnected, connector: connector)

        let finishExit: () -> Void = {
            SVProgressHUD.dismiss()
            if wasConnected, let destinationHome = destinationHome {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    destinationHome.showToast(message: "\(deviceName) disconnected.", toastType: .disconnectionError) {}
                }
            }
        }

        guard shouldNavigateHome else {
            if wasConnected {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: finishExit)
            } else {
                finishExit()
            }
            return
        }

        if wasConnected {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.popToDemoHome()
                finishExit()
            }
        } else {
            popToDemoHome()
            finishExit()
        }
    }

    private func performUserExitTeardown(deviceName: String,
                                         shouldDisconnect: Bool,
                                         connector: DeviceConnection?) {
        guard !didTearDown else { return }
        didTearDown = true

        if shouldDisconnect {
            activityLogHelper.logDemoStopped(deviceName: deviceName)
            connector?.disconnectAllDevices()
            activityLogHelper.logAppDisconnected(deviceName: deviceName)
        }

        if let bleConnection = interaction?.demoConnection as? BleEnvironmentDemoConnection {
            bleConnection.invalidatePolling()
            bleConnection.activityLogHelper = nil
        }
        if let bleDevice = interaction?.connectedBleDevice {
            bleDevice.environmentActivityLogHelper = nil
        }

        activityLogHelper.endSession(reason: "user_exit")
    }
    
    override func handleBluetoothDisabledNotification() {
        guard !didTearDown else { return }
        let bluetoothDisabledAlert = SILBluetoothDisabledAlert.environment
        self.alertWithOKButton(title: bluetoothDisabledAlert.title, message: bluetoothDisabledAlert.message) { [weak self] _ in
            guard let self = self, !self.didTearDown else { return }
            self.activityLogHelper.logBluetoothDisabled()
            self.tearDown(endReason: "bluetooth_disabled", disconnectDevice: false)
            self.popToDemoHome()
        }
    }
    
    override func handleDeviceDisconnectNotification() {
        guard !didTearDown, !isExitingIntentionally else { return }
        let deviceName = interaction?.connectedDeviceName ?? "Device"
        SVProgressHUD.dismiss()
        activityLogHelper.logDisconnected()
        tearDown(endReason: "device_disconnected", disconnectDevice: false)
        popToDemoHome(andShowMessage: "\(deviceName) disconnected.", toastType: .disconnectionError)
    }
    
    private func tearDown(endReason: String,
                          disconnectDevice: Bool,
                          logDemoStopped: Bool = false,
                          deviceName: String? = nil) {
        guard !didTearDown else { return }
        didTearDown = true

        let resolvedDeviceName = deviceName ?? interaction?.connectedDeviceName ?? "Device"
        let connector = deviceConnector
        let shouldDisconnect = disconnectDevice && isDeviceCurrentlyConnected()

        if logDemoStopped, shouldDisconnect {
            activityLogHelper.logDemoStopped(deviceName: resolvedDeviceName)
        }

        if let bleConnection = interaction?.demoConnection as? BleEnvironmentDemoConnection {
            bleConnection.invalidatePolling()
            bleConnection.activityLogHelper = nil
        }
        if let bleDevice = interaction?.connectedBleDevice {
            bleDevice.environmentActivityLogHelper = nil
        }

        if shouldDisconnect {
            connector?.disconnectAllDevices()
            if logDemoStopped {
                activityLogHelper.logAppDisconnected(deviceName: resolvedDeviceName)
            }
        }

        activityLogHelper.endSession(reason: endReason)
    }
    
    private func popToDemoHome(andShowMessage message: String? = nil, toastType: ToastType = .disconnectionError) {
        guard let navigationController = navigationController else { return }
        
        if let demoHome = navigationController.viewControllers.first(where: { $0 is SILAppSelectionViewController }) {
            navigationController.popToViewController(demoHome, animated: true)
        } else {
            navigationController.popToRootViewController(animated: true)
        }
        
        guard let message = message else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            navigationController.showToast(message: message, toastType: toastType) {}
        }
    }
    
    // MARK: - EnvironmentDemoInteractionOutput

    func updatedEnvironmentData(_ data: EnvironmentData, capabilities: Set<DeviceCapability>) {
        dataSource.updateData(data, capabilities: capabilities)
    }
    
    func displayInfoAbout(missingCapabilities: Set<DeviceCapability>, activeCapabilities: Set<DeviceCapability>) {
        if activeCapabilities.count == 0 {
            activityLogHelper.logBrokenSensors(missingCapabilities)
            let alertMessage = "No active sensors, you will be redirected to the home screen."
            self.alertWithOKButton(title: "Broken sensors", message: alertMessage) { [weak self] _ in
                guard let self = self else { return }
                self.exitDemoFromUserBackAction()
            }
        } else {
            activityLogHelper.logPartialBrokenSensors(missingCapabilities)
            let alertMessage = "The device has broken sensors: \(missingCapabilities.map { $0.name }.joined(separator: ", "))"
            self.alertWithOKButton(title: "Broken sensors", message: alertMessage)
        }
    }
}
