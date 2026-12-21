//
//  SILRangeTestAppContainerViewController.swift
//  SiliconLabsApp
//
//  Created by Michał Lenart on 26/11/2020.
//  Copyright © 2020 SiliconLabs. All rights reserved.
//

import UIKit
import SVProgressHUD
import CoreBluetooth

struct SILSetTabDeviceName {
    let invoke: (String) -> Void
}

protocol SILRangeTestBluetoothConnectionsHandler: class {
    func addConnectedPeripheral(_ peripheral: CBPeripheral)
    func deviceDidDisconnect()
    func bluetoothIsDisabled()
    var filter: DiscoveredPeripheralFilter { get }
}

class SILRangeTestAppContainerViewController: UIViewController, UITabBarControllerDelegate, CBCentralManagerDelegate {
    
    @IBOutlet weak var tabSelection: UISegmentedControl!
    
    var tabController: UITabBarController!
    var connectedPeripherals: [CBPeripheral] = []
    var manager: CBCentralManager!
    private let activityLogHelper = SILRangeTestActivityLogHelper()
    private var didTearDown = false

    override func viewDidLoad() {
        super.viewDidLoad()
        setLeftAlignedTitle("Range Test")
        self.navigationController?.navigationBar.tintColor = .white
        manager = CBCentralManager()
        manager.delegate = self
        activityLogHelper.startSession()
        activityLogHelper.logDemoStarted()
        setupActivityLogBarButton()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isMovingFromParent || isBeingDismissed {
            tearDown(endReason: "user_exit")
        }
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        addLineBelowNavigationBar(color: .white)
        self.navigationController?.navigationBar.tintColor = .white
        self.navigationController?.tabBarController?.hideTabBarAndUpdateFrames()
        hideEmbeddedTabBar()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        hideEmbeddedTabBar()
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        self.navigationController?.tabBarController?.showTabBarAndUpdateFrames()
    }
    
    @IBAction func didSelectTab(_ sender: Any) {
        tabController?.selectedIndex = tabSelection.selectedSegmentIndex
    }
    
    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        if (segue.identifier == "ShowTabBarController") {
            tabController = (segue.destination as! UITabBarController)
            configureIndependentModeTabs()
            hideEmbeddedTabBar()
        }
    }

    private func configureIndependentModeTabs() {
        let tabs = [makeRangeTestTab(), makeRangeTestTab()]
        tabController.viewControllers = tabs

        for (index, navigationController) in tabs.enumerated() {
            if let selectedDeviceVC = navigationController.viewControllers.first as? SILRangeTestSelectDeviceViewController {
                selectedDeviceVC.bluetoothConnectionsHandler = self
            }

            let context = SILSetTabDeviceName(invoke: { [weak self] (name: String) in
                self?.tabSelection.setTitle(name, forSegmentAt: index)
            })
            navigationController.sil_provideContext(type: SILSetTabDeviceName.self, value: context)
            navigationController.sil_provideContext(type: SILRangeTestActivityLogContext.self,
                                                    value: SILRangeTestActivityLogContext(helper: activityLogHelper))
        }
    }

    private func makeRangeTestTab() -> UINavigationController {
        let storyboard = UIStoryboard(name: "SILAppTypeRangeTest", bundle: nil)
        let selectViewController = storyboard.instantiateViewController(withIdentifier: "SILRangeTestSelectDeviceViewController")
        let navigationController = UINavigationController(rootViewController: selectViewController)
        navigationController.isNavigationBarHidden = true
        navigationController.setNavigationBarHidden(true, animated: false)
        return navigationController
    }

    private func hideEmbeddedTabBar() {
        guard let tabController = tabController else { return }
        tabController.tabBar.isHidden = true
        tabController.tabBar.alpha = 0
        tabController.tabBar.isUserInteractionEnabled = false
        if #available(iOS 18.0, *) {
            tabController.isTabBarHidden = true
        }
    }

    private func setupActivityLogBarButton() {
        let barButton = UIBarButtonItem(image: UIImage(named: "logsIcon"),
                                        style: .plain,
                                        target: self,
                                        action: #selector(activityLogBarButtonTapped(_:)))
        navigationItem.rightBarButtonItem = barButton
    }

    @objc private func activityLogBarButtonTapped(_ sender: UIBarButtonItem) {
        openActivityLog()
    }

    private func openActivityLog() {
        let logViewController = SILRangeTestActivityLogViewController(source: .currentSession, helper: activityLogHelper)
        navigationController?.pushViewController(logViewController, animated: true)
    }

    private func tearDown(endReason: String) {
        guard !didTearDown else { return }
        didTearDown = true
        activityLogHelper.endSession(reason: endReason)
    }
    
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer.isEqual(navigationController?.interactivePopGestureRecognizer) {
            navigationController?.popViewController(animated: true)
            return true
        }
        return false
    }
}

extension SILRangeTestAppContainerViewController: SILRangeTestBluetoothConnectionsHandler {
    var filter: DiscoveredPeripheralFilter {
        return { discoveredPeripheral in
            guard let discoveredPeripheral = discoveredPeripheral, let peripheral = discoveredPeripheral.peripheral else {
                return false
            }
            
            return discoveredPeripheral.isRangeTest && !self.connectedPeripherals.contains(peripheral)
        }
    }
    
    func bluetoothIsDisabled() {
        activityLogHelper.logBluetoothDisabled()
        tearDown(endReason: "bluetooth_disabled")
        let bluetoothDisabledAlert = SILBluetoothDisabledAlert.rangeTest
        self.alertWithOKButton(title: bluetoothDisabledAlert.title,
                               message: bluetoothDisabledAlert.message,
                               completion: { [weak self] _ in self?.navigationController?.popToRootViewController(animated: true)
                               })
    }
    
    func deviceDidDisconnect() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            SVProgressHUD.showError(withStatus: "Device unexpectedly disconnected.")
            self.connectedPeripherals.removeAll { $0.state != .connected }
            self.resetTabsForDisconnectedDevices()
        }
    }

    private func resetTabsForDisconnectedDevices() {
        guard let navigationControllers = tabController?.viewControllers as? [UINavigationController] else {
            return
        }

        for (index, navigationController) in navigationControllers.enumerated() {
            guard let appViewController = navigationController.topViewController as? SILRangeTestAppViewController,
                  appViewController.viewModel.peripheral.state != .connected else {
                continue
            }
            tabSelection.setTitle("No Device", forSegmentAt: index)
            navigationController.popToRootViewController(animated: true)
        }
    }
    
    func addConnectedPeripheral(_ peripheral: CBPeripheral) {
        if !connectedPeripherals.contains(peripheral) {
            connectedPeripherals.append(peripheral)
        }
    }
    
    // MARK: - centralManagerDidUpdateState delegate
    @objc func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            break
        case .poweredOff:
            self.bluetoothIsDisabled()
            break
        case .resetting:
            break
        case .unauthorized:
            break
        case .unsupported:
            break
        case .unknown:
            break
        default:
            break
        }
    }
}
