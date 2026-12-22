//
//  SILWifiCommissioningActivityLogging.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import CoreBluetooth
import Foundation

enum SILWifiCommissioningReadContext {
    case afterWrite
    case polling
}

protocol SILWifiCommissioningActivityLogging: AnyObject {
    var isSessionActive: Bool { get }

    func startSession()
    func endSession(reason: String)

    func logDemoStarted(deviceName: String)
    func logConnected(deviceName: String)
    func logDisconnected()
    func logDemoStopped(deviceName: String)
    func logAppDisconnected(deviceName: String)
    func logBluetoothDisabled()
    func logTimeoutExpired(context: String)

    func logScanStarted(refresh: Bool)
    func logCharacteristicNotification(data: Data,
                                       characteristic: CBCharacteristic,
                                       valueDetails: String)
    func logAccessPointSelected(name: String, security: SILWifiCommissioningSecurityType)
    func logPasswordPopupShown(network: String)
    func logPasswordPopupCancelled(network: String)
    func logPasswordConfirmed(network: String, passwordLength: Int)
    func logInvalidPassword(network: String)
    func logDisconnectPopupShown(context: String)
    func logDisconnectConfirmed()
    func logDisconnectCancelled()
    func logSwitchAPBlocked()
    func logAlreadyConnectedOverlayShown()
    func logWifiConnectSuccess(network: String)
    func logWifiConnectFailed()
    func logWifiDisconnectSuccess()
    func logWifiUnexpectedDisconnect()
    func logLoaderTimeout()

    func logGATTDiscoverySummary(peripheral: CBPeripheral)
    func logDiscoverServicesRequest()
    func logServicesDiscovered()
    func logDiscoverServicesFailed(reason: String)
    func logDiscoverCharacteristicsRequest(service: CBService)
    func logCharacteristicsDiscovered(service: CBService, characteristics: [CBCharacteristic])
    func logCharacteristicsDiscoveryFailed(reason: String)
    func logEnableNotificationsRequest(for characteristic: CBCharacteristic)
    func logNotificationsEnabled(for characteristic: CBCharacteristic, error: Error?)
    func logReadPollingStarted(context: String)
    func logReadPollingStopped(reason: String)
    func logReadRequest(for characteristic: CBCharacteristic, context: SILWifiCommissioningReadContext)
    func logReadSkippedBecauseInFlight()
    func logReadResponse(data: Data, characteristic: CBCharacteristic, value: String?)
    func logReadResponseEmpty(for characteristic: CBCharacteristic)
    func logReadResponseIgnored(data: Data, characteristic: CBCharacteristic, reason: String)
    func logWriteRequest(for characteristic: CBCharacteristic, data: Data, command: WriteCommandType)
    func logWriteResponse(for characteristic: CBCharacteristic)
    func logPeripheralError(_ error: Error, context: String?)
}

extension SILWifiCommissioningActivityLogging {
    func logPeripheralError(_ error: Error) {
        logPeripheralError(error, context: nil)
    }

    func logNotificationsEnabled(for characteristic: CBCharacteristic) {
        logNotificationsEnabled(for: characteristic, error: nil)
    }

    func logReadRequest(for characteristic: CBCharacteristic) {
        logReadRequest(for: characteristic, context: .afterWrite)
    }

    func logReadResponse(data: Data, characteristic: CBCharacteristic) {
        logReadResponse(data: data, characteristic: characteristic, value: nil)
    }
}
