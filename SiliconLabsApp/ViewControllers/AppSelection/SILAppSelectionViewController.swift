//
//  SILAppSelectionViewController.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 22.3.2021.
//  Copyright © 2021 SiliconLabs. All rights reserved.
//

import Foundation
import SVProgressHUD
import SwiftUI

@objcMembers
class SILAppSelectionViewController : UIViewController, UICollectionViewDataSource, UICollectionViewDelegate, UICollectionViewDelegateFlowLayout, SILDeviceSelectionViewControllerDelegate, WYPopoverControllerDelegate, SILThunderboardDeviceSelectionViewControllerDelegate, SILWifiOTAConfigViewControllerDelegate, SILWifiCommissioningViewControllerDelegate, NetServiceBrowserDelegate {
    var appsArray: [SILApp] = SILApp.demoApps()
    var isDisconnectedIntentionally: Bool = false

    @IBOutlet var allSpace: UIView!
    @IBOutlet weak var tilesSpace: UIStackView!
    @IBOutlet weak var appsView: UIView!
    @IBOutlet weak var appCollectionView: UICollectionView!
    private var devicePopoverController: WYPopoverController?
    private weak var wifiOTAConfigViewController: SILWifiOTAConfigViewController?
    private weak var wifiSensorsCommissioningViewController: SILWifiCommissioningViewController?
    private weak var awsIoTCommissioningViewController: SILWifiCommissioningViewController?
    private weak var smartLockCommissioningViewController: SILWifiCommissioningViewController?

    private var peripheralManagerSubscription: SILObservableToken?
    private var disposeBag = SILObservableTokenBag()
    private var peripheralManager: SILThroughputPeripheralManager!

    private var viewModel: SILWifiCommissioningViewModel!
    
    private var appSelection: SILApp?

    func checkLocalNetworkPermission()  {
        let serviceBrowser = NetServiceBrowser()
        serviceBrowser.delegate = self
        serviceBrowser.searchForServices(ofType: "_http._tcp.", inDomain: "local.")
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        self.setupAppCollectionView()
        self.setupBackground()
        self.addObserverForNonIntentionallyBackFromThermometer()
        self.isDisconnectedIntentionally = false
        SILBluetoothModelManager.shared()?.populateModels()
        self.checkLocalNetworkPermission()
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.navigationController?.tabBarController?.showTabBarAndUpdateFrames()
        self.navigationController?.view.tintAdjustmentMode = .automatic
        self.view.tintAdjustmentMode = .automatic
        self.appCollectionView?.reloadData()
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if self.isDisconnectedIntentionally {
            self.showThermometerPopover()
        }
    }
    
    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        self.appCollectionView.collectionViewLayout.invalidateLayout()
    }

    private func setupAppCollectionView() {
        self.registerNibs()
        self.setupAppCollectionViewDelegates()
        self.setupAppCollectionViewAppearance()
    }
    
    private func registerNibs() {
        self.appCollectionView.register(UINib(nibName: String(describing: SILAppSelectionCollectionViewCell.self), bundle:nil), forCellWithReuseIdentifier:String(describing: SILAppSelectionCollectionViewCell.self))
    }
    
    private func setupAppCollectionViewDelegates() {
        self.appCollectionView.dataSource = self
        self.appCollectionView.delegate = self
    }
    
    private func setupAppCollectionViewAppearance() {
        self.appCollectionView.backgroundColor = .clear
        self.appCollectionView.alwaysBounceVertical = true
    }
    
    private func setupBackground() {
        // Make all views transparent so background image shows through
        self.allSpace.backgroundColor = .clear
        self.tilesSpace.backgroundColor = .clear
        self.appsView.backgroundColor = .clear
        self.appCollectionView.backgroundColor = .clear
    }

    private func addObserverForNonIntentionallyBackFromThermometer() {
        NotificationCenter.default.addObserver(self, selector: #selector(setIsDisconnectedIntentionallyFlag), name: NSNotification.Name(rawValue: "NotIntentionallyBackFromThermometer"), object:nil)
    }
    
    private func presentDeviceSelectionViewController(app: SILApp!, shouldConnectWithPeripheral shouldConnect: Bool = true, animated: Bool,
                                                      filter: DiscoveredPeripheralFilter? = nil) {
        var viewModel: SILDeviceSelectionViewModel?
        if let filter = filter {
            viewModel = SILDeviceSelectionViewModel(appType: app, withFilter: filter)
        }
        else {
            viewModel = SILDeviceSelectionViewModel(appType: app)
        }
        let selectionViewController = SILDeviceSelectionViewController(deviceSelectionViewModel: viewModel!, shouldConnect: shouldConnect)
        selectionViewController.centralManager = SILBrowserConnectionsViewModel.sharedInstance()!.centralManager!
        selectionViewController.delegate = self
        self.devicePopoverController = WYPopoverController.sil_presentCenterPopover(withContentViewController: selectionViewController, presenting: self, delegate: self, animated: true)
    }
    
    private func presentThunderboardDeviceSelection(app: SILApp!, animated: Bool, filter: ((Device) -> Bool)? = nil) {
        var viewModel = SILDeviceSelectionViewModel(appType: app)
        let thunderboardCentralManager = BleManager()
        let interaction = DeviceSelectionInteraction(scanner: thunderboardCentralManager, connector: thunderboardCentralManager, appType: app.appType, filter: filter)
        let selectionViewController = SILThunderboardDeviceSelectionViewController(interaction: interaction, appType: app.appType, deviceSelectionViewModel: viewModel!)
        selectionViewController.delegate = self
        
        self.devicePopoverController = WYPopoverController.sil_presentCenterPopover(withContentViewController: selectionViewController, presenting: self, delegate: self, animated: true)
    }

    private func showRangeTest(app: SILApp!, animated: Bool) {
        let storyboard = UIStoryboard(name: "SILAppTypeRangeTest", bundle: nil)
        if let viewController = storyboard.instantiateInitialViewController() {
            self.navigationController?.pushViewController(viewController, animated: animated)
        }

    }
    
    private func showRSSIGraph(app: SILApp!, animated: Bool) {
        let storyboard = UIStoryboard(name: "SILAppRSSIGraph", bundle: nil)
        if let viewController = storyboard.instantiateInitialViewController() {
            self.navigationController?.pushViewController(viewController, animated: animated)
        }
    }
    
    private func moveToMatterDemoView() {
        let storyBoard : UIStoryboard = UIStoryboard(name: "SILMatterDemo", bundle:nil)
        let nextViewController = storyBoard.instantiateViewController(withIdentifier: "MatterHomeViewController")
        self.navigationController?.pushViewController(nextViewController, animated: true)
    }
    private func moveToSILWifiSensorsDemoView(activityLogHelper: SILWifiSensorsActivityLogHelper?,
                                              deviceName: String?) {
        let storyBoard: UIStoryboard = UIStoryboard(name: "SILWifiSensors", bundle: nil)
        guard let nextViewController = storyBoard.instantiateViewController(withIdentifier: "SILWifiSensorsHomeView") as? SILWifiSensorsHomeView else { return }
        nextViewController.activityLogHelper = activityLogHelper
        nextViewController.connectedDeviceName = deviceName
        self.navigationController?.pushViewController(nextViewController, animated: false)
    }
    private func moveToSILAWSIoTDemoView(activityLogHelper: SILAWSIoTActivityLogHelper?,
                                         deviceName: String?) {
        let storyBoard : UIStoryboard = UIStoryboard(name: "SILAWSIoT", bundle:nil)
        guard let nextViewController = storyBoard.instantiateViewController(withIdentifier: "SILAWSIoTHomeViewController") as? SILAWSIoTHomeViewController else { return }
        nextViewController.activityLogHelper = activityLogHelper
        nextViewController.connectedDeviceName = deviceName
        self.navigationController?.pushViewController(nextViewController, animated: false)
    }
    private func moveToSILWifiThroughputDemoView() {
        let storyBoard : UIStoryboard = UIStoryboard(name: "WifiThroughputStoryboard", bundle:nil)
        let nextViewController = storyBoard.instantiateViewController(withIdentifier: "SILThroughputMainScreenVC")
        self.navigationController?.pushViewController(nextViewController, animated: true)
    }
    
    private func moveToSILWifiProvisiningDemoView() {
        let storyBoard : UIStoryboard = UIStoryboard(name: "WiFiProvisioning", bundle:nil)
        let nextViewController = storyBoard.instantiateViewController(withIdentifier: "SILWifiProvisioningAPViewController")
        self.navigationController?.pushViewController(nextViewController, animated: true)
    }
    
    private func moveToCBAPDemoView() {
        let hostingController = CBAPDemoHostingController()
        navigationController?.pushViewController(hostingController, animated: true)
    }

    private func moveToSILEnergyHarvestingDemoView() {
        SVProgressHUD.dismiss()
        let storyBoard : UIStoryboard = UIStoryboard(name: "SILEnergyHarvesting", bundle:nil)
        let nextViewController = storyBoard.instantiateViewController(withIdentifier: "SILEnergyHarvestingViewController") as! SILEnergyHarvestingViewController
        self.navigationController?.pushViewController(nextViewController, animated: true)
    }
    
    private func showWifiDisabledAlert() {
        let message = "Please check your Wi-Fi connection to use Wi-Fi OTA Demo"
        self.alertWithOKButton(title: "Wi-Fi Disabled", message: message, completion: { _ in
            self.navigationController?.popViewController(animated: true)
        })
    }
    
    private func showWiFiOTAScreen() {
        let configViewController = SILWifiOTAConfigViewController()
        configViewController.delegate = self
        wifiOTAConfigViewController = configViewController
        let popoverNavigationController = UINavigationController(rootViewController: configViewController)
        popoverNavigationController.preferredContentSize = SILWifiOTAConfigViewController.popoverNavigationContentSize
        self.devicePopoverController = WYPopoverController.sil_presentCenterPopover(
            withContentViewController: popoverNavigationController,
            presenting: self,
            delegate: self,
            animated: true
        )
    }
    
    //Add 25q4 GA...
    private func moveToSILSmartLockDemoView(_ connectionOption: SILSmartLockConnectionOption,
                                          device: Device?,
                                          deviceConnector: DeviceConnection?,
                                          connectedPeripheral: CBPeripheral?,
                                          activityLogHelper: SILSmartLockActivityLogHelper? = nil,
                                          deviceName: String? = nil) {

        let storyBoard : UIStoryboard = UIStoryboard(name: "SILSmartLock", bundle:nil)
        if let nextViewController = storyBoard.instantiateViewController(withIdentifier: "SILSmartLockViewController") as? SILSmartLockViewController {
           nextViewController.connectionType = connectionOption
           nextViewController.connectedPeripheral = connectedPeripheral
           nextViewController.activityLogHelper = activityLogHelper
           nextViewController.connectedDeviceName = deviceName

           self.navigationController?.pushViewController(nextViewController, animated: false)
        }
    }
    
    //  Device Select App
    private func didSelectApp(app: SILApp!) {
        debugPrint("didSelectItem \(String(describing: app.title))")
        switch app.appType {
        case .typeConnectedDevice,
             .typeHealthThermometer:
            self.presentDeviceSelectionViewController(app: app, animated: true)
        
        case .typeBlinky:
            self.presentThunderboardDeviceSelection(app: app, animated: true) { $0.isThunderboardDevice() || $0.name!.hasPrefix("Blinky") }
        
        case .typeMotion:
            self.presentThunderboardDeviceSelection(app: app, animated: true) { $0.isThunderboardDevice() }
            
        case .typeEnvironment:
            self.presentThunderboardDeviceSelection(app: app, animated: true) { $0.isThunderboardDevice() }
            
        case .typeThroughput:
            peripheralManager = SILThroughputPeripheralManager()
            
            weak var weakSelf = self
            peripheralManagerSubscription = peripheralManager.state.observe({ state in
                guard let weakSelf = weakSelf else { return }
                switch state {
                case .poweredOn:
                    weakSelf.peripheralManager.startAdveritising()
                    weakSelf.peripheralManagerSubscription?.invalidate()
                    
                default:
                    break
                }
            })
            self.disposeBag.add(token: peripheralManagerSubscription!)
            
            self.presentDeviceSelectionViewController(app: app, animated: true) { $0!.advertisedLocalName == "Throughput Test" }
            
        case .typeRangeTest:
            self.showRangeTest(app: app, animated: true)

        case .iopTest:
            self.presentDeviceSelectionViewController(app: app, shouldConnectWithPeripheral: false, animated: true) { $0!.advertisedLocalName?.contains("IOP") ?? false }
            
        case .typeWifiCommissioning:
        //self.presentDeviceSelectionViewController(app: app, animated: true) { $0!.advertisedLocalName == "BLE_CONFIGURATOR" }
            self.presentDeviceSelectionViewController(app: app, animated: true) {
                if let advName = $0!.advertisedLocalName {
                    return advName.hasPrefix("BLE_CONFIG")
                }
                return false
            }
                //$0!.advertisedLocalName!.hasPrefix("BLE_CONFIG") }
            
            
        case .typeESLDemo:
            self.presentDeviceSelectionViewController(app: app, animated: true)
            
        case .typeMatterDemo:
            moveToMatterDemoView()
            
        case .typeWifiOTA:
            let status = Reachability().connectionStatus()
            switch status {
            case .unknown, .offline:
                showWifiDisabledAlert()
            case .online(.wwan):
                showWiFiOTAScreen()
            case .online(.wiFi):
                showWiFiOTAScreen()
            }
        case .typeWifiSensor:
//           self.presentDeviceSelectionViewController(app: app, animated: true) { $0!.advertisedLocalName == "WIFI_SENSOR" }
            self.presentDeviceSelectionViewController(app: app, animated: true) {
                if let advName = $0!.advertisedLocalName {
                    return advName.hasPrefix("WIFI_SENSOR")
                }
                return false
            }
        case .typeWifiThroughput:
            moveToSILWifiThroughputDemoView()
        case .typeWifiProvision:
            moveToSILWifiProvisiningDemoView()
        case .typeAWSIOT:
            self.presentDeviceSelectionViewController(app: app, animated: true) { $0!.advertisedLocalName == "BLE_CONFIGURATOR" }
        case .typeSmartLock:
            self.presentDeviceSelectionViewController(app: app, animated: true) { $0!.advertisedLocalName == "BLE_CONFIGURATOR" }
            //self.presentThunderboardDeviceSelection(app: app, animated: true) { $0.isThunderboardDevice() || $0.name!.hasPrefix("BLE_CONFIGURATOR") }
//            appSelection = app
//            self.presentSmartLockConnection()

        case .typeEnergyHarvestingDevices:
            //moveToSILEnergyHarvestingDemoView()
            //self.presentDeviceSelectionViewController(app: app, animated: true) { $0!.advertisedLocalName == "BLE_CONFIGURATOR" }
            moveToSILEnergyHarvestingDemoView()
        case .typeCBAPDemo:
            moveToCBAPDemoView()
        default:
            return
        }
    }
//    func localNetworkCheck() {
//        let networkOb = SILNetworkCheck()
//        networkOb.requestAuthorization { val in
//            print(val)
//        }
//    }
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return self.appsArray.count
    }
    
    func numberOfSections(in collectionView: UICollectionView) -> Int {
        return 1
    }
    
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: String(describing: SILAppSelectionCollectionViewCell.self), for: indexPath) as? SILAppSelectionCollectionViewCell
        let app = self.appsArray[indexPath.row]
        cell?.setFieldsIn(app)
        return cell!
    }
    
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let cellsInRow = 2.0
        let minimumLineSpacing = 16.0
        let width = floor(Double((self.appCollectionView.frame.size.width - self.appCollectionView.contentInset.left - self.appCollectionView.contentInset.right - self.appCollectionView.alignmentRectInsets.left - self.appCollectionView.alignmentRectInsets.right)) / cellsInRow) - minimumLineSpacing
        
        let height = 168.0
        
        return CGSize(width: width, height: height)
    }
    
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        let app = self.appsArray[indexPath.row]
        self.didSelectApp(app: app)
    }
    
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, insetForSectionAt section: Int) -> UIEdgeInsets {
        return .zero
    }
    
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, minimumLineSpacingForSectionAt section: Int) -> CGFloat {
        return 8.0
    }
    
    //SILDeviceSelectionViewControllerDelegate
    func deviceSelectionViewController(_ viewController: SILDeviceSelectionViewController!, didSelect peripheral: SILDiscoveredPeripheral!) {
        self.devicePopoverController?.dismissPopover(animated: true) { [self] in
            self.devicePopoverController = nil
            let appType = viewController.viewModel.app.appType
            
            switch appType {
            case .typeHealthThermometer:
                guard let peripheral = peripheral.peripheral else { return }
                self.runHealthThermometer(viewController: viewController, peripheral: peripheral)
            
            case .typeConnectedDevice:
              let isDMPAWSIoT = peripheral.isDMPConnectedDeviceAWSIoT;
                if isDMPAWSIoT {
                    if let wifiCommissioningController = UIStoryboard(name: "SILAppTypeWifiCommissioning", bundle: nil).instantiateInitialViewController() as? SILWifiCommissioningViewController {
                        wifiCommissioningController.centralManager = viewController.centralManager
                        wifiCommissioningController.connectedPeripheral = peripheral.peripheral
                        wifiCommissioningController.demoScreenName = "typeSmartLockDMP"
                        wifiCommissioningController.delegateWifiCommissioning = self
                        wifiCommissioningController.isBleDisconnectFlow = true
                        self.navigationController?.pushViewController(wifiCommissioningController, animated: true)
                    }

                }else {
                    if let connectedLightingController = UIStoryboard(name: "SILAppTypeConnectedLighting", bundle: nil).instantiateInitialViewController() as? SILConnectedLightingViewController {
                        connectedLightingController.centralManager = viewController.centralManager
                        connectedLightingController.connectedPeripheral = peripheral.peripheral
                        self.navigationController?.pushViewController(connectedLightingController, animated: true)
                    }
                }
 
            case .typeThroughput:
                if let throughputController = UIStoryboard(name: "SILAppTypeThroughput", bundle: nil).instantiateInitialViewController() as? SILThroughputViewController {
                    throughputController.peripheralManager = peripheralManager
                    throughputController.centralManager = viewController.centralManager
                    throughputController.connectedPeripheral = peripheral.peripheral
                    self.navigationController?.pushViewController(throughputController, animated: true)
                }
                
            case .typeWifiCommissioning:
                if let wifiCommissioningController = UIStoryboard(name: "SILAppTypeWifiCommissioning", bundle: nil).instantiateInitialViewController() as? SILWifiCommissioningViewController {
                    wifiCommissioningController.centralManager = viewController.centralManager
                    wifiCommissioningController.connectedPeripheral = peripheral.peripheral
                    wifiCommissioningController.demoScreenName = "typeWifiCommissioning"
                    wifiCommissioningController.isBleDisconnectFlow = false
                    self.navigationController?.pushViewController(wifiCommissioningController, animated: true)
                }
                
            case .typeESLDemo:
                if let eslDemoController = UIStoryboard(name: "SILAppTypeESLDemo", bundle: nil).instantiateInitialViewController() as? SILESLDemoViewController, let peripheral = peripheral.peripheral {
                    let eslPeripheralDelegate = SILESLPeripheralDelegate(peripheral: peripheral,
                                                                         peripheralReferences: SILESLPeripheralGATTReferences())
                    eslDemoController.viewModel = SILESLDemoViewModel(centralManager: viewController.centralManager!,
                                                                      peripheralDelegate: eslPeripheralDelegate)
                    self.navigationController?.pushViewController(eslDemoController, animated: true)
                }
            case .typeWifiSensor:
                if let wifiCommissioningController = UIStoryboard(name: "SILAppTypeWifiCommissioning", bundle: nil).instantiateInitialViewController() as? SILWifiCommissioningViewController {
                    wifiCommissioningController.centralManager = viewController.centralManager
                    wifiCommissioningController.connectedPeripheral = peripheral.peripheral
                    wifiCommissioningController.demoScreenName = "typeWifiSensor"
                    wifiCommissioningController.delegateWifiCommissioning = self
                    wifiCommissioningController.isBleDisconnectFlow = false
                    self.wifiSensorsCommissioningViewController = wifiCommissioningController
                    self.navigationController?.pushViewController(wifiCommissioningController, animated: true)
                }
            case .typeAWSIOT:
                if let wifiCommissioningController = UIStoryboard(name: "SILAppTypeWifiCommissioning", bundle: nil).instantiateInitialViewController() as? SILWifiCommissioningViewController {
                    wifiCommissioningController.centralManager = viewController.centralManager
                    wifiCommissioningController.connectedPeripheral = peripheral.peripheral
                    wifiCommissioningController.demoScreenName = "typeAWSIoT"
                    wifiCommissioningController.delegateWifiCommissioning = self
                    wifiCommissioningController.isBleDisconnectFlow = false
                    self.awsIoTCommissioningViewController = wifiCommissioningController
                    self.navigationController?.pushViewController(wifiCommissioningController, animated: true)
                }
            case .typeSmartLock:
                if let wifiCommissioningController = UIStoryboard(name: "SILAppTypeWifiCommissioning", bundle: nil).instantiateInitialViewController() as? SILWifiCommissioningViewController {
                    wifiCommissioningController.centralManager = viewController.centralManager
                    wifiCommissioningController.connectedPeripheral = peripheral.peripheral
                    wifiCommissioningController.demoScreenName = "typeSmartLock"
                    wifiCommissioningController.delegateWifiCommissioning = self
                    wifiCommissioningController.isBleDisconnectFlow = true
                    self.smartLockCommissioningViewController = wifiCommissioningController
                    self.navigationController?.pushViewController(wifiCommissioningController, animated: true)
                }
            case .typeEnergyHarvestingDevices:
//                let storyBoard: UIStoryboard = UIStoryboard(name: "SILEnergyHarvesting", bundle:nil)
//                let energyHarvestingVC = storyBoard.instantiateViewController(withIdentifier: "SILEnergyHarvestingViewController") as! SILEnergyHarvestingViewController
//                energyHarvestingVC.peripheralManager = peripheralManager
//                energyHarvestingVC.centralManager = viewController.centralManager
//                energyHarvestingVC.connectedPeripheral = peripheral.peripheral
//                self.navigationController?.pushViewController(energyHarvestingVC, animated: true)
                
                moveToSILEnergyHarvestingDemoView()
            
            default:
                break
            }
        }
    }
        
    private func showBluetoothDisabledWarningTemp() {
        let bluetoothDisabledAlert = SILBluetoothDisabledAlert.wifiCommissioning
        self.alertWithOKButton(title: bluetoothDisabledAlert.title, message: bluetoothDisabledAlert.message) { _ in
            self.navigationController?.popViewController(animated: true)
        }
    }
    func didDismissDeviceSelectionViewController() {
        if let peripheralManager = peripheralManager {
            peripheralManager.stopAdvertising()
        }
        
        self.devicePopoverController?.dismissPopover(animated: true)
    }
    func didDismissSILWifiOTAConfigViewController() {
        wifiOTAConfigViewController?.tearDownSessionIfNeeded(reason: "user_exit", logStopped: false)
        wifiOTAConfigViewController = nil
        self.devicePopoverController?.dismissPopover(animated: true)
    }

    func runHealthThermometer(viewController: SILDeviceSelectionViewController, peripheral: CBPeripheral) {
        let storyboard = UIStoryboard(name: "SILAppTypeHealthThermometer", bundle: nil)
        let controller = storyboard.instantiateInitialViewController()
        if let healthThermometerController = controller as? SILHealthThermometerAppViewController {
            healthThermometerController.centralManager = viewController.centralManager
            healthThermometerController.app = viewController.viewModel.app
            healthThermometerController.connectedPeripheral = peripheral
            self.navigationController?.pushViewController(healthThermometerController, animated: true)
        }
    }
    
    func popoverControllerDidDismissPopover(_ popoverController: WYPopoverController!) {
        wifiOTAConfigViewController?.tearDownSessionIfNeeded(reason: "user_exit")
        wifiOTAConfigViewController = nil
        self.devicePopoverController?.dismissPopover(animated: true)
        self.devicePopoverController = nil
    }
    
    @objc func setIsDisconnectedIntentionallyFlag() {
        self.isDisconnectedIntentionally = true
    }

    func showThermometerPopover() {
        let apps = SILApp.demoApps() as! [SILApp]
        self.presentDeviceSelectionViewController(app: apps[0], animated: true)
        self.isDisconnectedIntentionally = false
    }
    
    func showIOPTestList(text: String) {
        let storyboard = UIStoryboard(name: "SILIOPTest", bundle: nil)
        if let iopVC = storyboard.instantiateInitialViewController() as? SILIOPTesterViewController {
            iopVC.deviceNameToSearch = text
            iopVC.hidesBottomBarWhenPushed = true
            self.navigationController?.pushViewController(iopVC, animated: true)
        }
    }
    
    func didTappedOKButton(deviceName text: String, bluetoothState: Bool) {
        self.devicePopoverController?.dismissPopover(animated: true)
        self.devicePopoverController = nil
        if bluetoothState {
            self.showIOPTestList(text: text)
        } else {
            let bluetoothDisabledAlert = SILBluetoothDisabledAlert.interoperabilityTest
            self.alertWithOKButton(title: bluetoothDisabledAlert.title,
                                   message: bluetoothDisabledAlert.message,
                                   completion: nil)
        }
    }
    
    func didTappedCancelButton() {
        self.devicePopoverController?.dismissPopover(animated: true)
        self.devicePopoverController = nil
    }
    
    // MARK: SILThunderboardDeviceSelectionViewControllerDelegate
    
    func deviceSelectionViewControllerDidFinishThunderboardDeviceConfiguration(connection: DemoConnection, deviceConnector: DeviceConnection, appType: SILAppType) {
        SVProgressHUD.dismiss()
        self.devicePopoverController?.dismissPopover(animated: true) {
            switch appType {
            case .typeMotion:
                if let motionConnection = connection as? MotionDemoConnection {
                    self.displayMotion(connection: motionConnection, deviceConnector: deviceConnector)
                }
            case .typeEnvironment:
                if let environmentConnection = connection as? EnvironmentDemoConnection {
                    self.displayEnvironment(connection: environmentConnection, deviceConnector: deviceConnector)
                }
            case .typeBlinky:
                if let ioConnection = connection as? IoDemoConnection {
                    self.displayIO(connection: ioConnection, deviceConnector: deviceConnector)
                }
            default:
                return
            }
        }
    }
    
    func deviceSelectionViewControllerDidConnectWithBlinkyDevice(device: Device, deviceConnector: DeviceConnection, isThunderboard: Bool) {
        self.devicePopoverController?.dismissPopover(animated: true) {
            self.displayBlinky(device: device, deviceConnector: deviceConnector, shouldDisplayPower: isThunderboard)
        }
    }
    //Add 25q4 GA...
    func deviceSelectionViewControllerDidConnectWithSmartLockDevice(device: any Device, deviceConnector: any DeviceConnection, isThunderboard: Bool) {
        SVProgressHUD.dismiss()
        self.devicePopoverController?.dismissPopover(animated: true) {
            print(device)
            print(deviceConnector)
            print(isThunderboard)
            self.moveToSILSmartLockDemoView(.ble, device: device, deviceConnector: deviceConnector, connectedPeripheral: nil)
        }
    }
    private func displayBlinky(device: Device, deviceConnector: DeviceConnection, shouldDisplayPower: Bool) {
        if let blinkyController = UIStoryboard(name: "SILAppTypeBlinky", bundle: nil).instantiateInitialViewController() as? SILAppTypeBlinkyViewController, let device = device as? BleDevice {
            blinkyController.deviceConnector = deviceConnector
            blinkyController.connectedPeripheral = device.cbPeripheral
            blinkyController.deviceName = device.name!
            if shouldDisplayPower {
                blinkyController.addConnectedDeviceBar(bottomNotchHeight: 0.0)
            }
            self.navigationController?.pushViewController(blinkyController, animated: true)
        }
    }
    
    private func displayMotion(connection: MotionDemoConnection, deviceConnector: DeviceConnection) {
        if let demoViewController = UIStoryboard(name: "MotionSenseBoardDemoViewController", bundle: nil).instantiateViewController(withIdentifier: "MotionSenseBoardDemoViewController") as? MotionSenseBoardDemoViewController {
            
            let interaction = MotionDemoInteraction(output: demoViewController, demoConnection: connection)
            demoViewController.interaction = interaction
            demoViewController.deviceConnector = deviceConnector
            demoViewController.deviceModelName = connection.device.modelName
            demoViewController.addConnectedDeviceBar(bottomNotchHeight: 0.0)
            connection.device.connectedDelegate = demoViewController
            self.navigationController?.pushViewController(demoViewController, animated: true)
        }
    }
    
    private func displayEnvironment(connection: EnvironmentDemoConnection, deviceConnector: DeviceConnection) {
        if let demoViewController = UIStoryboard(name: "EnvironmentDemoViewController", bundle: nil).instantiateViewController(withIdentifier: "EnvironmentDemoViewController") as? EnvironmentDemoViewController {
            let interaction = EnvironmentDemoInteraction(output: demoViewController, demoConnection: connection)
            demoViewController.interaction = interaction
            demoViewController.deviceConnector = deviceConnector
            demoViewController.addConnectedDeviceBar(bottomNotchHeight: 0.0)
            connection.device.connectedDelegate = demoViewController
            self.navigationController?.pushViewController(demoViewController, animated: true)
            
        }
    }
    
    private func displayIO(connection: IoDemoConnection, deviceConnector: DeviceConnection) {
        if let demoViewController = UIStoryboard(name: "IoDemoViewController", bundle: nil).instantiateViewController(withIdentifier: "IoDemoViewController") as? IoDemoViewController {
            
            let interaction = IoDemoInteraction(output: demoViewController, demoConnection: connection)
            demoViewController.interaction = interaction
            
            demoViewController.deviceConnector = deviceConnector
            demoViewController.addConnectedDeviceBar(bottomNotchHeight: 0.0)
            connection.device.connectedDelegate = demoViewController
            self.navigationController?.pushViewController(demoViewController, animated: true)
        }
    }
    
    // MARK: SILWifiCommissioningViewControllerDelegate
    
    func onceDeviceIsConnect(isConnectedDevice: Bool, demoType: String, connectedPeripheral: CBPeripheral?, CentralManager: SILCentralManager) {
        if demoType == "typeWifiSensor" {
            if isConnectedDevice {
                let helper = wifiSensorsCommissioningViewController?.sensorsActivityLogHelperForHandoff
                let deviceName = connectedPeripheral?.name
                wifiSensorsCommissioningViewController = nil
                moveToSILWifiSensorsDemoView(activityLogHelper: helper, deviceName: deviceName)
            }
        }else if demoType == "typeAWSIoT" {
            if isConnectedDevice {
                let helper = awsIoTCommissioningViewController?.awsIoTActivityLogHelperForHandoff
                let deviceName = connectedPeripheral?.name
                awsIoTCommissioningViewController = nil
                moveToSILAWSIoTDemoView(activityLogHelper: helper, deviceName: deviceName)
            }
        }else if demoType == "typeSmartLock" {
            if isConnectedDevice {
                let helper = smartLockCommissioningViewController?.smartLockActivityLogHelperForHandoff
                let deviceName = connectedPeripheral?.name
                smartLockCommissioningViewController = nil
                moveToSILSmartLockDemoView(.wifi, device: nil, deviceConnector: nil, connectedPeripheral: connectedPeripheral, activityLogHelper: helper, deviceName: deviceName)
            }
        }else if demoType == "typeSmartLockDMP" {
            if isConnectedDevice {
                if let connectedLightingController = UIStoryboard(name: "SILAppTypeConnectedLighting", bundle: nil).instantiateInitialViewController() as? SILConnectedLightingViewController {
                    connectedLightingController.centralManager = CentralManager
                    connectedLightingController.connectedPeripheral = connectedPeripheral
                    connectedLightingController.enteredFromWifiCommissioning = true
                    self.navigationController?.pushViewController(connectedLightingController, animated: true)
                }
            }
        }else if demoType == "typeEnergyHarvestingDevices" {
            if isConnectedDevice {
                moveToSILEnergyHarvestingDemoView()
            }
        }
    }
    
//    func onceDeviceIsConnect(isConnectedDevice: Bool) {
//        if isConnectedDevice {
//            moveToSILWifiSensorsDemoView()
//        }
//    }
    //Add 25q4 GA...
    //MARK: presentSmartLockConnection and Delegate
//    private func presentSmartLockConnection(){
//        let selectionViewController = SILSmartLockConnection()
//        //selectionViewController.delegate = self
//        
//        self.devicePopoverController = WYPopoverController(contentViewController: selectionViewController)
//        self.devicePopoverController?.delegate = self
//        //selectionViewController.devicePopoverController = self.devicePopoverController
//        selectionViewController.smartLockConnectionDelegate = self
//        self.devicePopoverController?.presentPopoverAsDialog(animated: true)
//
//    }
    
    func didDismissWithConnectionOptionOfSmartLock(_ connectionOption: SILSmartLockConnectionOption) {
        self.devicePopoverController?.dismissPopover(animated: true)
        switch connectionOption {
        case .ble:
            self.presentThunderboardDeviceSelection(app: appSelection, animated: true) { $0.isThunderboardDevice() || $0.name!.hasPrefix("BLE_CONFIGURATOR") }
        case .wifi:
            self.presentDeviceSelectionViewController(app: appSelection, animated: true) { $0!.advertisedLocalName == "BLE_CONFIGURATOR" }
        default:
            print("default")
        }
    }
}
