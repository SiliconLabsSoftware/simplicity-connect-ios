//
//  SILEHBluetoothManager.swift
//  BlueGecko
//
//  Created by SovanDas Maity on 29/09/25.
//  Copyright © 2025 SiliconLabs. All rights reserved.
//

import UIKit
import Foundation
import CoreBluetooth

protocol SILEHBluetoothManagerDelegate: AnyObject {
    func energyHarvestingBluetoothManagerIO(simpleBluetoothIO: SILEHBluetoothManager, didReceiveValue advValue: [String : Any], from peripheral: CBPeripheral, rssi: NSNumber)
}

class SILEHBluetoothManager: NSObject {
    
    weak var EHBluetoothManagerDelegate: SILEHBluetoothManagerDelegate?
    weak var activityLogHelper: SILEnergyHarvestingActivityLogHelper?
    
    var centralManager: CBCentralManager!
    var connectedPeripheral: CBPeripheral?
    var targetService: CBService?
    var writableCharacteristic: CBCharacteristic?

    init(delegate: SILEHBluetoothManagerDelegate?, activityLogHelper: SILEnergyHarvestingActivityLogHelper? = nil) {
        self.EHBluetoothManagerDelegate = delegate
        self.activityLogHelper = activityLogHelper
        super.init()
        let opts = [ CBCentralManagerOptionShowPowerAlertKey : true ]
        let queue = DispatchQueue(label: "com.silabs.EH.blequeue", attributes: [])
        centralManager = CBCentralManager(delegate: self, queue: queue, options: opts)
    }

    func stopScanning() {
        guard centralManager != nil else { return }
        if centralManager.isScanning {
            centralManager.stopScan()
        }
    }
}

extension SILEHBluetoothManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            startScanning()
        default:
            print("Central state: \(central.state.rawValue)")
        }
    }
   
    
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
        
        connectedPeripheral = peripheral
        if let name = peripheral.name {
            if name == "EH Sensor" {
                EHBluetoothManagerDelegate?.energyHarvestingBluetoothManagerIO(simpleBluetoothIO: self, didReceiveValue: advertisementData, from: peripheral, rssi: RSSI)
            }
        }
        
    }
    
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices(nil)
        if let name = peripheral.name {
            print("Connected! With \(name)")
        }
    }

    private func startScanning() {
        guard centralManager.state == .poweredOn else { return }
        centralManager.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        print("Scanning started (duplicates ON)")
        DispatchQueue.main.async { [weak self] in
            self?.activityLogHelper?.logScanStarted()
        }
    }
}
