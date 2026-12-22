//
//  SILAppTypeBlinkyViewController.swift
//  BlueGecko
//
//  Created by Vasyl Haievyi on 31/05/2021.
//  Copyright © 2021 SiliconLabs. All rights reserved.
//

import UIKit
import SVProgressHUD

class SILAppTypeBlinkyViewController: UIViewController, ConnectedDeviceDelegate, SILThunderboardConnectedDeviceBar {
    
    var connectedDeviceView: ConnectedDeviceBarView?
    var connectedDeviceBarHeight: CGFloat = 70.0
    
    @IBOutlet var lightBulbButton: UIButton!
    @IBOutlet var virtualButtonImage: UIImageView!
    
    public var deviceConnector: DeviceConnection?
    public var connectedPeripheral: CBPeripheral?
    public var deviceName: String!
    
    private var viewModel: SILBlinkyViewModel?
    
    private var disposeBag = SILObservableTokenBag()
    
    // Guards against tearing down the BLE connection more than once and ensures we
    // only tear down when actually leaving the demo (not when pushing the Activity Log).
    private var didTearDown = false
    private var demoLogger: SILDemoLogger?
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        setupLightBulbButton()
        demoLogger = SILDemoActivityLogService.shared.startSession(demoName: SILBlinkyDemoConfiguration.demoName,
                                                                   demoLabel: SILBlinkyDemoConfiguration.demoLabel)
        viewModel = SILBlinkyViewModel(deviceConnector: self.deviceConnector!,
                                       connectedPeripheral: self.connectedPeripheral!,
                                       name: deviceName,
                                       logger: demoLogger!)
        subscribeToViewModel()
        viewModel?.viewDidLoad()
        setLeftAlignedTitle("Blinky")
        setupActivityLogBarButton()
    }
    
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // Only disconnect when the demo is actually being left. Pushing the Activity
        // Log onto the stack must NOT disconnect the device or tear down subscriptions.
        if isMovingFromParent || isBeingDismissed {
            tearDown()
        }
    }
    
    private func tearDown(endReason: String = "user_exit", disconnectDevice: Bool = true) {
        guard !didTearDown else { return }
        didTearDown = true
        viewModel?.stopDemo(disconnectDevice: disconnectDevice)
        UserDefaults.standard.removeObject(forKey: "initialBatteryLevel")
        self.disposeBag.invalidateTokens()
        SILDemoActivityLogService.shared.endCurrentSession(reason: endReason)
    }
    
    private func exitToHomeAfterDisconnect() {
        let name = deviceName ?? "Device"
        exitToHomeAfterUnexpectedEvent(
            message: "\(name) disconnected. Returning to home.",
            endReason: "device_disconnected",
            toastType: .disconnectionError
        )
    }
    
    private func exitToHomeAfterBluetoothDisabled() {
        exitToHomeAfterUnexpectedEvent(
            message: SILBluetoothDisabledAlert.blinky.message,
            endReason: "bluetooth_disabled",
            toastType: .info
        )
    }
    
    private func exitToHomeAfterUnexpectedEvent(message: String, endReason: String, toastType: ToastType) {
        guard !didTearDown else { return }
        lightBulbButton.isUserInteractionEnabled = false
        SVProgressHUD.dismiss()
        tearDown(endReason: endReason, disconnectDevice: false)
        popToDemoHome(andShowMessage: message, toastType: toastType)
    }
    
    private func popToDemoHome(andShowMessage message: String? = nil, toastType: ToastType = .disconnectionError) {
        guard let navigationController = navigationController else { return }
        
        if let demoHome = navigationController.viewControllers.first(where: { $0 is SILAppSelectionViewController }) {
            navigationController.popToViewController(demoHome, animated: true)
        } else if let blinkyIndex = navigationController.viewControllers.firstIndex(where: { $0 === self }) {
            let homeIndex = max(blinkyIndex - 1, 0)
            navigationController.popToViewController(navigationController.viewControllers[homeIndex], animated: true)
        } else {
            navigationController.popViewController(animated: true)
        }
        
        guard let message = message else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            navigationController.showToast(message: message, toastType: toastType) {}
        }
    }
    
    private func popToDemoHome() {
        popToDemoHome(andShowMessage: nil)
    }
    
    private func setupActivityLogBarButton() {
        let action = #selector(activityLogBarButtonTapped(_:))
        let barButton = UIBarButtonItem(image: UIImage(named: "logsIcon"),
                                        style: .plain,
                                        target: self,
                                        action: action)
        navigationItem.rightBarButtonItem = barButton
    }
    
    @objc private func activityLogBarButtonTapped(_ sender: UIBarButtonItem) {
        openActivityLog()
    }
    
    private func openActivityLog() {
        let logViewController = SILDemoActivityLogViewController(source: .currentSession)
        navigationController?.pushViewController(logViewController, animated: true)
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        addRedLineBelowNavigationBar()
        self.navigationController?.tabBarController?.hideTabBarAndUpdateFrames()
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        self.navigationController?.tabBarController?.showTabBarAndUpdateFrames()
    }
    
    private func setupLightBulbButton() -> Void {
        let lightOffImage = UIImage(named: "lightOff")
        let lightOnImage = UIImage(named: "lightOn")
        lightBulbButton.setImage(lightOffImage, for: .normal)
        lightBulbButton.setImage(lightOffImage, for: .highlighted)
        lightBulbButton.setImage(lightOnImage, for: .selected)
        lightBulbButton.setImage(lightOnImage, for: [.selected, .highlighted])
    }
    
    private func subscribeToViewModel() {
        let blinkyStateSubscription = viewModel?.BlinkyState.observe({ state in
            switch state {
            case .unknown:
                SVProgressHUD.show(withStatus: "Setting up Blinky")
            case .initiated:
                SVProgressHUD.dismiss()
            case .failure(let reason):
                if reason == "Bluetooth disabled" {
                    DispatchQueue.main.async { [weak self] in
                        self?.exitToHomeAfterBluetoothDisabled()
                    }
                } else if reason == "Device disconnected" {
                    DispatchQueue.main.async { [weak self] in
                        self?.exitToHomeAfterDisconnect()
                    }
                } else {
                    SVProgressHUD.showError(withStatus: "Error: \(reason)")
                    DispatchQueue.main.async { [weak self] in
                        self?.tearDown()
                        self?.popToDemoHome()
                    }
                }
            default:
                return
            }
        })
        disposeBag.add(token: blinkyStateSubscription!)
        
        let lightStateSubscription = viewModel?.LightState.observe({ lightState in
            DispatchQueue.main.async {
                switch lightState{
                case .On:
                    self.setLightBulbOn()
                case .Off:
                    self.setLightBulbOff()
                }
            }
        })
        disposeBag.add(token: lightStateSubscription!)
        
        let reportButtonStateSubscription = viewModel?.ReportButtonState.observe({ buttonState in
            DispatchQueue.main.async {
                switch buttonState{
                case .Pressed:
                    self.setVirtualButtonOn()
                case .Released:
                    self.setVirtualButtonOff()
                }
            }
        })
        disposeBag.add(token: reportButtonStateSubscription!)
        
        let connectedDeviceDataSubscription = viewModel?.connectedDeviceDataState.observe { data in
            if let data = data {
                self.connectedDeviceUpdated(data.deviceName, RSSI: nil, power: data.powerSource, identifier: nil, firmwareVersion: data.firmwareVersion)
            }
        }
        disposeBag.add(token: connectedDeviceDataSubscription!)
    }
    
    @IBAction func onLightBulbButtonTapped() -> Void {
        // Prevent rapid re-taps while the BLE write is in flight, which can make
        // a single tap feel like it was clicked twice (state toggling back and forth).
        lightBulbButton.isUserInteractionEnabled = false
        viewModel?.changeLightState()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.lightBulbButton.isUserInteractionEnabled = true
        }
    }
    
    @IBAction func backButtonTapped() -> Void {
        tearDown()
        popToDemoHome()
    }
    
    private func setLightBulbOff() {
        lightBulbButton.isSelected = false;
    }
    
    private func setLightBulbOn() {
        lightBulbButton.isSelected = true;
    }
    
    private func setVirtualButtonOff() {
        virtualButtonImage.image = UIImage(named: "graphic - blinky - button -  off")
    }
    
    private func setVirtualButtonOn() {
        virtualButtonImage.image = UIImage(named: "graphic - blinky - button - on")
    }
    
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer.isEqual(navigationController?.interactivePopGestureRecognizer) {
            tearDown()
            DispatchQueue.main.async { [weak self] in
                self?.popToDemoHome()
            }
            return true
        }
        return false
    }
}
