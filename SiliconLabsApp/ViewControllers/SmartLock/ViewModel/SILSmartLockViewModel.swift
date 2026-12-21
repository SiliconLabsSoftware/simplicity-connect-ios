//
//  SILSmartLockViewModel.swift
//  BlueGecko
//
//  Created by SovanDas Maity on 26/06/25.
//  Copyright © 2025 SiliconLabs. All rights reserved.
//

import Foundation

enum SILSmartLockState {
    case lock //on
    case unlock //off
    case unknown //unknown
}

class SILSmartLockViewModel {
    var smartLockOnOffState: SILObservable<SILSmartLockState> = SILObservable(initialValue: .unknown)
    var smartLockPeripheralState: SILObservable<SILSmartLockPeripheralDelegateState> = SILObservable(initialValue: .unknown)
    weak var activityLogHelper: SILSmartLockActivityLogHelper? {
        didSet { syncActivityLogHelper() }
    }
    
    private var deviceName: String
    private var disposeBag = SILObservableTokenBag()
    private var connectedPeripheral: CBPeripheral
    private var peripheralDelegate: SILSmartLockPeripheralDelegate
    
    init( connectedPeripheral: CBPeripheral, name: String) {
        //self.deviceConnector = deviceConnector
        self.connectedPeripheral = connectedPeripheral
        self.deviceName = name
        self.peripheralDelegate = SILSmartLockPeripheralDelegate(peripheral: self.connectedPeripheral, name: name)
        self.peripheralDelegate.activityLogHelper = activityLogHelper
    }
    
    private func syncActivityLogHelper() {
        peripheralDelegate.activityLogHelper = activityLogHelper
    }
    
    public func viewDidLoad() {
        syncActivityLogHelper()
        weak var weakSelf = self
        
        let peripheralStateSubscription = peripheralDelegate.newState().observe({ state in
            guard let weakSelf = weakSelf else {
                return
            }
            weakSelf.smartLockPeripheralState.value = state
        })
        disposeBag.add(token: peripheralStateSubscription)
        
        let reportButtonCharacteristicStateSubscription = peripheralDelegate.newLockStateCharacteristicState().observe({state in
            guard let weakSelf = weakSelf else {
                return
            }
            
            switch state {
            case .unknown:
                break
            case .updateValue(let value):
                if value.count > 0 {
                    debugPrint(value[0])
                    debugPrint(value[1])
                    debugPrint(value[2])
                    let stateLabel = SILSmartLockActivityLogHelper.lockStateLabel(from: value)
                    switch stateLabel {
                    case "Locked":
                        weakSelf.smartLockOnOffState.value = .lock
                        debugPrint(" = Lock BLE = ")
                    case "Unlocked":
                        weakSelf.smartLockOnOffState.value = .unlock
                        debugPrint(" = Unlock BLE = ")
                    default:
                        break
                    }
                    let dataValue = SILSmartLockActivityLogHelper.formatStateData(value)
                    weakSelf.activityLogHelper?.logBLEStateReceived(state: stateLabel, dataValue: dataValue)
                }
            }
        })
        disposeBag.add(token: reportButtonCharacteristicStateSubscription)
        
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleDisconnectNotification),
                                               name: .SILThunderboardDeviceDisconnect,
                                               object: nil)
        
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleBluetoothDisabledNotification),
                                               name: .SILThunderboardBluetoothDisabled,
                                               object: nil)
        
        self.peripheralDelegate.discoverSmartLockService()
    }
    
    @objc func handleDisconnectNotification() {
        debugPrint("Did disconnect peripheral")
        NotificationCenter.default.removeObserver(self)
        smartLockPeripheralState.value = .failure(reason: "Device disconnected")
    }
    
    @objc func handleBluetoothDisabledNotification() {
        debugPrint("Did disable Bluetooth")
        NotificationCenter.default.removeObserver(self)
        smartLockPeripheralState.value = .failure(reason: "Bluetooth disabled")
    }
        
    public func changeOnSmartLockState() {
        peripheralDelegate.writeOnValueToSmartLockCharacteristic()
    }
    
    public func changeOffSmartLockState() {
        peripheralDelegate.writeOffValueToSmartLockCharacteristic()
    }
    
    public func queryCurrentStatus() {
        activityLogHelper?.logBLEQueryRequested()
        peripheralDelegate.writeReadQueryValueToSmartLockCharacteristic()
    }
}
