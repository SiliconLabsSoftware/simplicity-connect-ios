//
//  SILEnergyHarvestingViewModel.swift
//  BlueGecko
//
//  Created by SovanDas Maity on 29/09/25.
//  Copyright © 2025 SiliconLabs. All rights reserved.
//

import UIKit
import CoreBluetooth

protocol SILEnergyHarvestingViewModelDelegate: AnyObject {
    func energyHarvestingViewModel(didReceiveVoltage value: Int, RSSI: NSNumber, peripheralName: String, peripheralUUID: String, timeStamp: String, advertisingInterval: Double)
}

class SILEnergyHarvestingViewModel: NSObject, SILEHBluetoothManagerDelegate {

    var SILEnergyHarvestingViewModelDelegate: SILEnergyHarvestingViewModelDelegate?
    var energyHarvestingBluetoothManagerOBj: SILEHBluetoothManager!
    var timeDiff: Double = 0.0
    var advertisingInterval = 0.0
    private var lastTimestamp = 0.0
    private var packetReceivedCount: Int64 = 0
    private weak var activityLogHelper: SILEnergyHarvestingActivityLogHelper?
    private static let displayTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    init(delegate: SILEnergyHarvestingViewModelDelegate,
         activityLogHelper: SILEnergyHarvestingActivityLogHelper? = nil) {
        super.init()
        SILEnergyHarvestingViewModelDelegate = delegate
        self.activityLogHelper = activityLogHelper
        self.energyHarvestingBluetoothManagerOBj = SILEHBluetoothManager(delegate: self,
                                                                         activityLogHelper: activityLogHelper)
        advertisingInterval = 0
        lastTimestamp = 0
        packetReceivedCount = 0
    }

    func stopScanning() {
        energyHarvestingBluetoothManagerOBj?.stopScanning()
    }
    
    func getEnergyHarvestingData(voltage: Data, peripheral: CBPeripheral, rssi: NSNumber, timeStamp: Double)  {
        let voltageInHex = voltage.decodeManufacturerDataForEnergyHarvesting()
        let volatgeInInt = voltageInHex.hexToMillivolts()

        calculateAdvertisingInterval(with: timeStamp)
        lastTimestamp = timeStamp

        let timeString = Self.displayTimeFormatter.string(from: Date())
        let address = peripheral.identifier.uuidString
        let advIntervalMs = Int((advertisingInterval * 1000).rounded())
        let peripheralName = peripheral.name ?? "EH"
        let peripheralUUID = peripheral.identifier.uuidString
        let capturedInterval = advertisingInterval

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.activityLogHelper?.logDeviceFound(address: address)
            self.activityLogHelper?.logAdvertisementReceived(address: address,
                                                            voltageMv: volatgeInInt,
                                                            rssi: rssi.intValue,
                                                            advIntervalMs: advIntervalMs)
            self.SILEnergyHarvestingViewModelDelegate?.energyHarvestingViewModel(
                didReceiveVoltage: volatgeInInt,
                RSSI: rssi,
                peripheralName: peripheralName,
                peripheralUUID: peripheralUUID,
                timeStamp: timeString,
                advertisingInterval: capturedInterval
            )
        }
    }
    //MARK:- SILEHBluetoothManagerDelegate
 
    func energyHarvestingBluetoothManagerIO(simpleBluetoothIO: SILEHBluetoothManager, didReceiveValue advValue: [String : Any], from peripheral: CBPeripheral, rssi: NSNumber) {
        if let manufacturerData = advValue[CBAdvertisementDataManufacturerDataKey] as? Data {
            packetReceivedCount += 1
            self.getEnergyHarvestingData(voltage: manufacturerData, peripheral: peripheral, rssi: rssi, timeStamp: advValue["kCBAdvDataTimestamp"] as? Double ?? 0.0)
        }

    }
    
    private func timeDifference(advTimeStamp: Double) -> String {
                let referenceDate = Date(timeIntervalSinceReferenceDate: advTimeStamp)
                let calendar = Calendar.current
                let components = calendar.dateComponents([.hour, .minute], from: referenceDate)
        
                if let hour = components.hour, let minute = components.minute {
                    let formattedTime = String(format: "%d:%02d", hour, minute)
                    print(formattedTime)
                    return formattedTime
                }
        return ""
    }
    private func calculateAdvertisingInterval(with currentTimestamp: Double) {
        let add3MsToInterval: Double = 0.003
        let multiplierForBegginingCalculating: Double = 0.0007
        let multiplierForAverageInterval: Double = 0.0014
        let reliableForCalculatingPacketAmount: Int64 = 29
        let minimumCount: Int64 = 10

        let currentInterval = currentTimestamp - lastTimestamp
        
        if currentInterval <= 0 {
            return
        }

        if advertisingInterval == 0 {
            advertisingInterval = currentInterval

        } else if (currentInterval < advertisingInterval * multiplierForBegginingCalculating) && packetReceivedCount < minimumCount {
            advertisingInterval = currentInterval
        } else if currentInterval < advertisingInterval + add3MsToInterval {
            let limitedCount = min(packetReceivedCount, minimumCount)
            advertisingInterval = (advertisingInterval * Double(limitedCount - 1) + currentInterval) / Double(limitedCount)
        } else if currentInterval < advertisingInterval * multiplierForAverageInterval {
            advertisingInterval = Double(advertisingInterval * Double(reliableForCalculatingPacketAmount) + currentInterval) / Double(reliableForCalculatingPacketAmount + 1)
        }
    }
}
