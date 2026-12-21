//
//  SILRangeTestSelectDeviceViewController.swift
//  SiliconLabsApp
//
//  Created by Michał Lenart on 26/11/2020.
//  Copyright © 2020 SiliconLabs. All rights reserved.
//

import UIKit

class SILRangeTestSelectDeviceViewController: UIViewController, SILDeviceSelectionViewControllerDelegate, WYPopoverControllerDelegate, SILRangeTestModeSelectionViewControllerDelegate, CBCentralManagerDelegate {
    
    @IBOutlet weak var connectButton: SILPrimaryButton!
    
    private let app = SILApp.rangeTest()!
    private let centralManager = SILBrowserConnectionsViewModel.sharedInstance()!.centralManager!
    
    private var popoverController: WYPopoverController?
    weak var bluetoothConnectionsHandler: SILRangeTestBluetoothConnectionsHandler?
    var manager: CBCentralManager!
    var bleStatus: Bool = true
    
    override func viewDidLoad() {
        super.viewDidLoad()
        connectButton.isEnabled = false
        manager = CBCentralManager()
        manager.delegate = self
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        addRedLineBelowNavigationBar()
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if bleStatus, popoverController == nil, isViewLoaded, view.window != nil {
            connect()
        }
    }
    
    @IBAction func didTapConnect(_ sender: Any) {
        connect()
    }
    
    private func connect() {
        guard popoverController == nil, view.window != nil else { return }
        guard let deviceSelectionViewModel = SILDeviceSelectionViewModel(appType: app) else { return }

        connectButton.isEnabled = false
        deviceSelectionViewModel.filter = bluetoothConnectionsHandler?.filter
        
        let selectionViewController = SILDeviceSelectionViewController(deviceSelectionViewModel: deviceSelectionViewModel)
        selectionViewController.centralManager = centralManager
        selectionViewController.delegate = self

        self.popoverController = WYPopoverController.sil_presentCenterPopover(withContentViewController: selectionViewController, presenting: self, delegate: self, animated: true)
    }
    
    // MARK: SILDeviceSelectionViewControllerDelegate
    
    func deviceSelectionViewController(_ viewController: SILDeviceSelectionViewController!, didSelect peripheral: SILDiscoveredPeripheral!) {
        self.popoverController?.dismissPopover(animated: true) {
            let storyboard = UIStoryboard(name: "SILAppTypeRangeTest", bundle: nil)
            let selectionViewController = storyboard.instantiateViewController(withIdentifier: "SILRangeTestModeSelectionViewController") as! SILRangeTestModeSelectionViewController
            
            guard let peripheral = peripheral.peripheral else {
                self.connectButton.isEnabled = true
                return
            }
            
            selectionViewController.app = self.app;
            selectionViewController.delegate = self
            selectionViewController.peripheral = SILRangeTestPeripheral(withPeripheral: peripheral,
                                                                        andCentralManager: self.centralManager,
                                                                        activityLogHelper: self.sil_useContext(type: SILRangeTestActivityLogContext.self)?.helper,
                                                                        logPartition: "")

            self.popoverController = WYPopoverController.sil_presentCenterPopover(withContentViewController: selectionViewController, presenting: self, delegate: self, animated: true)
        }
    }
    
    func didDismissDeviceSelectionViewController() {
        popoverController?.dismissPopover(animated: true) { [weak self] in
            self?.popoverController = nil
            self?.navigationController?.navigationBar.tintColor = .white
        }
        connectButton.isEnabled = true
    }
    
    // MARK: SILRangeTestModeSelectionViewControllerDelegate
    
    func didRangeTestModeSelected(forApp app: SILApp?,
                                  peripheral: SILRangeTestPeripheral?,
                                  andBoardInfo boardInfo: SILRangeTestBoardInfo?,
                                  selectedMode mode: SILRangeTestMode) {
        self.popoverController?.dismissPopover(animated: true) {
            self.popoverController = nil
            self.navigationController?.navigationBar.tintColor = .white
            let storyboard = UIStoryboard(name: "SILAppTypeRangeTest", bundle: nil)
            let viewController = storyboard.instantiateViewController(withIdentifier: "SILRangeTestAppViewController") as! SILRangeTestAppViewController
            guard let peripheral = peripheral, let boardInfo = boardInfo else {
                self.connectButton.isEnabled = true
                return
            }
            let activityLogHelper = self.sil_useContext(type: SILRangeTestActivityLogContext.self)?.helper
            let deviceName = peripheral.deviceName() ?? "Unknown"
            activityLogHelper?.logModeSelected(mode)
            activityLogHelper?.logDeviceConnected(deviceName: deviceName, mode: mode)
            let viewModel = SILRangeTestAppViewModel(withMode: mode,
                                                     peripheral: peripheral,
                                                     boardInfo: boardInfo,
                                                     bluetoothConnectionsHandler: self.bluetoothConnectionsHandler,
                                                     activityLogHelper: activityLogHelper)
                
            viewController.app = app;
            viewController.viewModel = viewModel;

            self.navigationController?.pushViewController(viewController, animated: true)
            self.connectButton.isEnabled = true
        }
    }
    
    func didDismissRangeTestModeSelectionViewController() {
        popoverController?.dismissPopover(animated: true) { [weak self] in
            self?.popoverController = nil
            self?.navigationController?.navigationBar.tintColor = .white
        }
        connectButton.isEnabled = true
    }
    
    // MARK: WYPopoverControllerDelegate
    
    func popoverControllerDidDismissPopover(_ popoverController: WYPopoverController!) {
        self.popoverController = nil
        self.navigationController?.navigationBar.tintColor = .white
    }
    
    // MARK: - centralManagerDidUpdateState delegate
    @objc func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            bleStatus = true
            break
        case .poweredOff:
            self.popoverController?.dismissPopover(animated: true)
            bleStatus = false
            break
        case .resetting:
            bleStatus = false
            break
        case .unauthorized:
            bleStatus = false
            break
        case .unsupported:
            bleStatus = false
            break
        case .unknown:
            bleStatus = false
            break
        default:
            break
        }
    }
}
