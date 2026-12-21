//
//  SILWifiCommissioningViewModel.swift
//  BlueGecko
//
//  Created by Grzegorz Janosz on 21/09/2021.
//  Copyright © 2021 SiliconLabs. All rights reserved.
//

import Foundation
import SVProgressHUD

typealias SecurityType = SILWifiCommissioningSecurityType
typealias WriteCommandType = SILWifiCommissioningWriteCommandType
typealias ReadCommandType = SILWifiCommissioningReadCommandType
typealias NotifyState = SILWifiCommissioningNotifyState
    
struct SILWifiCommissioningAccessPoint {
    let name: String
    let securityType: SecurityType
    var connected: Bool = false
    var macAddress: String? = nil
    var ipAddres: String? = nil
}

enum SILWifiCommissioningState: Equatable {
    case discoveringServicesAndCharacteristicsStarted
    case firmwareVersionRead(version: String)
    case checkingStatusStarted
    case checkingStatusFinished(_ isConnected: Bool)
    case scanning
    case connectingStarted
    case connectionFailed
    case connected
    case disconnectingStarted
    case disconnectingFinished
    case unexpectedlyDisconnected
    case bluetoothDisabled
    case failure(reason: String)
    case unknown
}

protocol SILWifiCommissioningViewModelDelegate {
    func showDisconnectNeededPopup()
    func showDisconnectPopup()
    func showPasswordPopup(_ ap: SILWifiCommissioningAccessPoint)
}

class SILWifiCommissioningViewModel {
    
    var wifiCommissioningState: SILObservable<SILWifiCommissioningState> = SILObservable(initialValue: .unknown)
    var accessPointsCellModels: SILObservable<[SILWifiCommissioningAPCellViewModel]> = SILObservable(initialValue: [])
    var delegate: SILWifiCommissioningViewModelDelegate?
    weak var activityLogHelper: SILWifiCommissioningActivityLogging?
    
    private var centralManager: SILCentralManager
    private var connectedPeripheral: CBPeripheral
    private let peripheralDelegate: SILPeripheralDelegate!
    
    private var tokenBag = SILObservableTokenBag()
    
    private var selectedAccessPointPassword: String?
    private var readCharacteristicTimer: SILTimeoutTimer!
    
    private var wifiCommissioningService: CBService!
    private var writeCharacteristic: CBCharacteristic!
    private var readCharacteristic: CBCharacteristic!
    private var notifyCharacteristic: CBCharacteristic!
    
    private var writeCommandState: WriteCommandType = .unknown
    private var notifyState: NotifyState = .unknown
    
    private var accessPoints = [SILWifiCommissioningAccessPoint]()
    private var givenAccessPointsNumber: Int?
    
    private var selectedAccessPoint: SILWifiCommissioningAccessPoint?

    private var isReadPollingActive = false
    private var isReadInFlight = false
    private let readPollInterval: TimeInterval = 1.0
    
    init(centralManager: SILCentralManager, connectedPeripheral: CBPeripheral) {
        self.centralManager = centralManager
        self.connectedPeripheral = connectedPeripheral
        self.peripheralDelegate = SILPeripheralDelegate(peripheral: connectedPeripheral)
        self.readCharacteristicTimer = SILTimeoutTimer(action: { self.performReadPoll() },
                                                       timeoutExceedAction: { [weak self] in
            self?.handleReadPollingTimeout()
        },
                                                       interval: readPollInterval,
                                                       timeout: 60)
    }
    
    private func registerCentralManagerNotifications() {
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleDisconnectNotification(notification:)),
                                               name: .SILCentralManagerDidDisconnectPeripheral,
                                               object: self.centralManager)
        
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleBluetoothDisabledNotification(notification:)),
                                               name: .SILCentralManagerBluetoothDisabled,
                                               object: self.centralManager)
    }
    
    @objc private func handleDisconnectNotification(notification: Notification) {
        self.wifiCommissioningState.value = .failure(reason: "Device unexpectedly disconnected.")
    }
    
    @objc private func handleBluetoothDisabledNotification(notification: Notification) {
        self.wifiCommissioningState.value = .bluetoothDisabled
    }
    
    // MARK: Public methods
    
    public func viewWillAppear() {
        registerCentralManagerNotifications()
        discoverWifiCommissioningServices()
    }
    
    public func viewWillDisappear() {
        NotificationCenter.default.removeObserver(self)
        stopReadPolling(reason: "Demo screen disappeared")
        isReadInFlight = false
        centralManager.disconnect(from: self.connectedPeripheral)
        tokenBag.invalidateTokens()
    }
    
    public func viewDidLoad() {
        peripheralDelegate.newStatus().observe { status in
            switch status {
            case .successForServices(let services):
                self.activityLogHelper?.logServicesDiscovered()
                self.setWifiCommissioningService(services)
                self.discoverWifiCommissioningCharacteristics()
                
            case .successForCharacteristics(let characteristics):
                self.setWifiCommissioningCharacteristics(characteristics)
                if let service = self.wifiCommissioningService {
                    self.activityLogHelper?.logCharacteristicsDiscovered(service: service, characteristics: characteristics)
                }
                self.subscribeToNotifyCharacteristic()
                self.readFirmwareVersion()
                
            case .successWrite(let characteristic):
                self.activityLogHelper?.logWriteResponse(for: characteristic)
                self.handleWriteCharacteristicValue(characteristic)
            
            case .successGetValue(let value, let characteristic):
                if characteristic.uuid == self.readCharacteristic.uuid {
                    self.handleReadCharacteristicCompletion(value: value)
                } else if characteristic.uuid == self.notifyCharacteristic.uuid, let value = value {
                    self.handleNotifyCharacteristicValue(value)
                }
                
            case .failure(let error):
                if self.isReadInFlight {
                    self.activityLogHelper?.logPeripheralError(error, context: "Read failed on 1BB1")
                    self.completeReadInFlight()
                } else {
                    self.activityLogHelper?.logPeripheralError(error, context: nil)
                }
                SVProgressHUD.showError(withStatus: error.localizedDescription)
                
            case .updateNotificationState(let characteristic, _):
                self.activityLogHelper?.logNotificationsEnabled(for: characteristic, error: nil)
                
            default:
                break
            }
        }.putIn(bag: tokenBag)
    }
    
    public func newState() -> SILObservable<SILWifiCommissioningState> {
        self.wifiCommissioningState = SILObservable(initialValue: .unknown)
        
        return wifiCommissioningState
    }
    
    public func discoverWifiCommissioningServices() {
        self.wifiCommissioningState.value = .discoveringServicesAndCharacteristicsStarted
        activityLogHelper?.logDiscoverServicesRequest()
        let services = [SILWifiCommissioningPeripheralGATTDatabase.WifiCommissioningService.cbUUID]
        self.peripheralDelegate.discoverServices(services: services)
    }
    
    func scan() {
        if wifiCommissioningState.value != .connected {
            self.accessPoints = []
            self.wifiCommissioningState.value = .scanning
            self.notifyState = .scanning
            writeCommandState(.scan)
        }
    }
    
    func joinAP(_ ap: SILWifiCommissioningAccessPoint, password: String?) {
        self.selectedAccessPointPassword = password
        self.wifiCommissioningState.value = .connectingStarted
        writeCommandState(.join(ap.name))
    }

    func disconnectCurrentAp() {
        self.wifiCommissioningState.value = .disconnectingStarted
        writeCommandState(.disconnect)
    }
    
    // MARK: Discovering methods
    
    private func discoverWifiCommissioningCharacteristics() {
        activityLogHelper?.logDiscoverCharacteristicsRequest(service: wifiCommissioningService)
        let characteristics = [
            SILWifiCommissioningPeripheralGATTDatabase.WifiCommissioningService.WriteCharacteristic.cbUUID,
            SILWifiCommissioningPeripheralGATTDatabase.WifiCommissioningService.ReadCharacteristic.cbUUID,
            SILWifiCommissioningPeripheralGATTDatabase.WifiCommissioningService.NotifyCharacteristic.cbUUID,
        ]
        self.peripheralDelegate.discoverCharacteristics(characteristics: characteristics, for: wifiCommissioningService)
    }
    
    private func setWifiCommissioningService(_ services: [CBService]) {
        if let wifiCommissioningService = services.first(where: { $0.uuid == SILWifiCommissioningPeripheralGATTDatabase.WifiCommissioningService.cbUUID }) {
            self.wifiCommissioningService = wifiCommissioningService
        } else {
            activityLogHelper?.logDiscoverServicesFailed(reason: "Wi-Fi commissioning service not found")
            self.wifiCommissioningState.value = .failure(reason: "WiFi commissioning service not found!")
        }
    }
    
    private func setWifiCommissioningCharacteristics(_ characteristics: [CBCharacteristic]) {
        let readCharacteristicUuid = SILWifiCommissioningPeripheralGATTDatabase.WifiCommissioningService.ReadCharacteristic.cbUUID
        if let readCharacteristic = characteristics.first(where: { $0.uuid == readCharacteristicUuid }) {
            self.readCharacteristic = readCharacteristic
        } else {
            activityLogHelper?.logCharacteristicsDiscoveryFailed(reason: "Wi-Fi commissioning read characteristic not found")
            self.wifiCommissioningState.value = .failure(reason: "WiFi commissioning read characteristic not found!")
        }
        
        let writeCharacteristicUuid = SILWifiCommissioningPeripheralGATTDatabase.WifiCommissioningService.WriteCharacteristic.cbUUID
        if let writeCharacteristic = characteristics.first(where: { $0.uuid == writeCharacteristicUuid }) {
            self.writeCharacteristic = writeCharacteristic
        } else {
            activityLogHelper?.logCharacteristicsDiscoveryFailed(reason: "Wi-Fi commissioning write characteristic not found")
            self.wifiCommissioningState.value = .failure(reason: "WiFi commissioning write characteristic not found!")
        }
        
        let notifyCharacteristicUuid = SILWifiCommissioningPeripheralGATTDatabase.WifiCommissioningService.NotifyCharacteristic.cbUUID
        if let notifyCharacteristic = characteristics.first(where: { $0.uuid == notifyCharacteristicUuid }) {
            self.notifyCharacteristic = notifyCharacteristic
        } else {
            activityLogHelper?.logCharacteristicsDiscoveryFailed(reason: "Wi-Fi commissioning notify characteristic not found")
            self.wifiCommissioningState.value = .failure(reason: "WiFi commissioning notify characteristic not found!")
        }
    }
    
    // MARK: Bluetooth communication methods
    
    private func subscribeToNotifyCharacteristic() {
        activityLogHelper?.logEnableNotificationsRequest(for: notifyCharacteristic)
        self.peripheralDelegate.notifyCharacteristic(characteristic: notifyCharacteristic)
    }

    private func readWifiCommissioningCharacteristic(context: SILWifiCommissioningReadContext = .afterWrite) {
        guard !isReadInFlight else {
            activityLogHelper?.logReadSkippedBecauseInFlight()
            return
        }
        isReadInFlight = true
        activityLogHelper?.logReadRequest(for: readCharacteristic, context: context)
        peripheralDelegate.readCharacteristic(characteristic: readCharacteristic)
    }

    private func startReadPolling(context: String) {
        guard !isReadPollingActive else { return }
        isReadPollingActive = true
        activityLogHelper?.logReadPollingStarted(context: context)
        readCharacteristicTimer.start(repeating: false)
        performReadPoll()
    }

    private func stopReadPolling(reason: String) {
        let wasActive = isReadPollingActive || readCharacteristicTimer.isRunning
        isReadPollingActive = false
        isReadInFlight = false
        readCharacteristicTimer.stop()
        if wasActive {
            activityLogHelper?.logReadPollingStopped(reason: reason)
        }
    }

    private func performReadPoll() {
        guard isReadPollingActive else { return }
        readWifiCommissioningCharacteristic(context: .polling)
    }

    private func completeReadInFlight() {
        guard isReadInFlight else { return }
        isReadInFlight = false
        guard isReadPollingActive else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + readPollInterval) { [weak self] in
            self?.performReadPoll()
        }
    }

    private func handleReadPollingTimeout() {
        if wifiCommissioningState.value == .connectingStarted {
            let network = selectedAccessPoint?.name ?? "the selected network"
            activityLogHelper?.logTimeoutExpired(context: "Wi-Fi join timed out after 60 seconds for \(network). The password may be incorrect.")
            activityLogHelper?.logWifiConnectFailed()
            stopReadPolling(reason: "Timed out waiting for 1BB1 join result")
            selectedAccessPoint = nil
            selectedAccessPointPassword = nil
            writeCommandState = .unknown
            wifiCommissioningState.value = .connectionFailed
            return
        }

        activityLogHelper?.logTimeoutExpired(context: "Read characteristic polling timed out after 60 seconds")
        stopReadPolling(reason: "Timed out waiting for 1BB1 join/disconnect result")
        wifiCommissioningState.value = .failure(reason: "Timeout expired!")
    }

    private func handleReadCharacteristicCompletion(value: Data?) {
        defer { completeReadInFlight() }

        guard let value = value, !value.isEmpty else {
            activityLogHelper?.logReadResponseEmpty(for: readCharacteristic)
            return
        }

        handleReadCharacteristicValue(value)
    }

    // Handle Read Characteristic Value
    private func handleReadCharacteristicValue(_ value: Data) {
        let stringValue = String(data: value, encoding: .utf8)
        let bytes = value.bytes
        guard bytes.count >= 2 else {
            activityLogHelper?.logReadResponse(data: value,
                                               characteristic: readCharacteristic,
                                               value: "Invalid payload (too short)")
            return
        }

        let firstByte = Int(bytes[0])
        guard let command = ReadCommandType(rawValue: firstByte) else {
            activityLogHelper?.logReadResponseIgnored(data: value,
                                                      characteristic: readCharacteristic,
                                                      reason: "Unknown command byte \(firstByte) on 1BB1")
            return
        }
        
        let secondByte = Int(bytes[1])
        switch command {
        case .readFirmware:
            let firmwareVersionLength = secondByte
            guard firmwareVersionLength > 0 else {
                activityLogHelper?.logReadResponse(data: value,
                                                   characteristic: readCharacteristic,
                                                   value: "Invalid firmware length")
                self.wifiCommissioningState.value = .failure(reason: "Wrong firmware on device!")
                return
            }
            let firmwareVersion = stringValue![2..<2 + firmwareVersionLength]
            debugPrint("Firmware version", firmwareVersion)
            
            var firmareVersionString = ""
            for (index, val) in bytes[2..<11].enumerated() {
                if index < 2 {
                    let str = String(format:"%02X", val)
                    firmareVersionString =  firmareVersionString + str
                } else {
                    if index != 7 {
                        firmareVersionString = firmareVersionString + ".\(val)"
                    }
                }
            }
            print("firmareVersionString \(firmareVersionString)")
            self.wifiCommissioningState.value = .firmwareVersionRead(version: firmareVersionString)
            activityLogHelper?.logReadResponse(data: value,
                                               characteristic: readCharacteristic,
                                               value: firmareVersionString)
            self.checkConnectionStatus()
            
        case .scan:
            self.givenAccessPointsNumber = secondByte
            self.writeCommandState = .scan
            debugPrint("Given access points number:", secondByte)
            activityLogHelper?.logReadResponse(data: value,
                                               characteristic: readCharacteristic,
                                               value: "\(secondByte) networks reported")

        case .connectionStatus:
            if wifiCommissioningState.value == .disconnectingStarted {
                let apNameLength = secondByte
                if apNameLength == 0 {
                    finishDisconnect(readValue: value, logValue: "Not connected")
                    return
                } else if isReadPollingActive {
                    activityLogHelper?.logReadResponse(data: value,
                                                       characteristic: readCharacteristic,
                                                       value: "Wi-Fi disconnect still in progress")
                    return
                }
            }
            if wifiCommissioningState.value == .connectingStarted && isReadPollingActive {
                activityLogHelper?.logReadResponse(data: value,
                                                   characteristic: readCharacteristic,
                                                   value: "Wi-Fi join still in progress")
                return
            }
            guard self.writeCommandState == .connectionStatus else {
                activityLogHelper?.logReadResponseIgnored(data: value,
                                                          characteristic: readCharacteristic,
                                                          reason: "Unexpected connection status while app state is \(writeCommandState.intValue)")
                return
            }
            if let connectingAccessPoint = self.selectedAccessPoint {
                self.writeSecurityType(securityType: connectingAccessPoint.securityType)
            } else {
                let apNameLength = secondByte
                if apNameLength > 0 {
                    let apName = stringValue![2..<2 + apNameLength]
                    debugPrint("Connected AP name:", apName, value)
                    activityLogHelper?.logReadResponse(data: value,
                                                       characteristic: readCharacteristic,
                                                       value: "Connected to \(apName)")
                    self.wifiCommissioningState.value = .checkingStatusFinished(true)
                } else {
                    debugPrint("No connected AP")
                    activityLogHelper?.logReadResponse(data: value,
                                                       characteristic: readCharacteristic,
                                                       value: "Not connected")
                    self.wifiCommissioningState.value = .checkingStatusFinished(false)
                }
            }
        
        case .join:
            guard wifiCommissioningState.value == .connectingStarted else {
                activityLogHelper?.logReadResponseIgnored(data: value,
                                                          characteristic: readCharacteristic,
                                                          reason: "Join result received while app is not connecting")
                return
            }
            if secondByte == 1 {
                guard bytes.count >= 14 else {
                    activityLogHelper?.logReadResponse(data: value,
                                                       characteristic: readCharacteristic,
                                                       value: "Join reported success but payload is too short")
                    return
                }
                let macAddressArray = bytes[3...8].map { String(format:"%02X", Int($0)) }
                let macAddress = macAddressArray.joined(separator: ":")
                
                let ipAddressArray = bytes[10...13].map { "\(Int($0))" }
                let ipAddress = ipAddressArray.joined(separator: ".")
                
                guard let index = accessPoints.firstIndex(where: { $0.name == self.selectedAccessPoint?.name}) else {
                    activityLogHelper?.logReadResponseIgnored(data: value,
                                                              characteristic: readCharacteristic,
                                                              reason: "Join succeeded but selected access point was not found in the scan list")
                    return
                }
                var accessPoint = accessPoints[index]
                accessPoint.ipAddres = ipAddress
                accessPoint.macAddress = macAddress
                accessPoint.connected = true
                accessPoints[index] = accessPoint
                print("ip address", ipAddress, macAddress, value)
                UserDefaults.standard.set("\(ipAddress)", forKey: "access_point_IPA")

                self.selectedAccessPoint = accessPoint
                self.updateAccessPoints(accessPoint)
                self.wifiCommissioningState.value = .connected
                self.notifyState = .connected
                activityLogHelper?.logWifiConnectSuccess(network: accessPoint.name)
                activityLogHelper?.logReadResponse(data: value,
                                                   characteristic: readCharacteristic,
                                                   value: "Connected\nNetwork: \(accessPoint.name)\nMAC: \(macAddress)\nIP: \(ipAddress)")
                stopReadPolling(reason: "Join succeeded")
                
            } else if isReadPollingActive {
                activityLogHelper?.logReadResponse(data: value,
                                                   characteristic: readCharacteristic,
                                                   value: "Wi-Fi join still in progress (status byte \(secondByte))")
            } else {
                debugPrint("Connection with access point failed!")
                self.selectedAccessPoint = nil
                activityLogHelper?.logWifiConnectFailed()
                activityLogHelper?.logReadResponse(data: value,
                                                   characteristic: readCharacteristic,
                                                   value: "Connection failed (status byte \(secondByte))")
                self.wifiCommissioningState.value = .connectionFailed
                stopReadPolling(reason: "Join failed")
            }
            
        case .disconnect:
            guard wifiCommissioningState.value == .disconnectingStarted else {
                activityLogHelper?.logReadResponseIgnored(data: value,
                                                          characteristic: readCharacteristic,
                                                          reason: "Disconnect result received while app is not disconnecting")
                return
            }
            finishDisconnect(readValue: value, logValue: "Disconnected")
            
        default:
            activityLogHelper?.logReadResponseIgnored(data: value,
                                                      characteristic: readCharacteristic,
                                                      reason: "Unhandled command \(command) on 1BB1")
        }
    }
    
    private func finishDisconnect(readValue: Data, logValue: String) {
        stopReadPolling(reason: "Disconnect completed")
        selectedAccessPoint = nil
        accessPoints = []
        accessPointsCellModels.value = []
        notifyState = .unknown
        writeCommandState = .unknown
        activityLogHelper?.logReadResponse(data: readValue,
                                           characteristic: readCharacteristic,
                                           value: logValue)
        wifiCommissioningState.value = .disconnectingFinished
    }

    private func handleNotifyCharacteristicValue(_ value: Data) {
        let bytes = value.bytes
        let firstByte = Int(bytes[0])
        switch self.notifyState {
        case .scanning:
            let securityType = SecurityType(rawValue: firstByte) ?? .unknown
            let stringValue = String(data: value, encoding: .utf8)!
            let accessPointName = parseAccessPointName(stringValue)
            let accessPoint = SILWifiCommissioningAccessPoint(name: accessPointName, securityType: securityType)
            debugPrint("accessPoint", accessPoint)
            activityLogHelper?.logCharacteristicNotification(data: value,
                                                               characteristic: notifyCharacteristic,
                                                               valueDetails: "Value: \(accessPointName) (\(securityType.name))")
            self.updateAccessPoints(accessPoint)
            
        case .connected:
            debugPrint("Notify from selected Access Point", bytes)
            if firstByte == NotifyState.connected.rawValue {
                activityLogHelper?.logCharacteristicNotification(data: value,
                                                                   characteristic: notifyCharacteristic,
                                                                   valueDetails: "Value: Network disconnected unexpectedly")
                self.wifiCommissioningState.value = .unexpectedlyDisconnected
            }
        default:
            break
        }
    }
    
    private func handleWriteCharacteristicValue(_ characteristic: CBCharacteristic) {
        if characteristic.uuid == self.writeCharacteristic.uuid {
            switch self.writeCommandState {
            case .readFirmware:
                debugPrint("Successfully write read firmware command")
                self.readWifiCommissioningCharacteristic()
                
            case .scan:
                debugPrint("Successfully write scan command.")
                self.readWifiCommissioningCharacteristic()
                
            case .connectionStatus:
                debugPrint("Successfully write connection status command.")
                self.readWifiCommissioningCharacteristic()
            
            case .join(let name):
                debugPrint("Successfully write join command")
                let accessPoint = self.accessPoints.first(where: { $0.name == name })!
                self.selectedAccessPoint = accessPoint
                self.writeCommandState(.connectionStatus)
                
            case .security(let securityType):
                debugPrint("Successfully write security command")
                if securityType == .open {
                    self.selectedAccessPoint?.connected = true
                    self.startReadPolling(context: "Waiting for open-network join result after security write")
                } else {
                    self.writePassword()
                }
            
            case .password(password: _):
                debugPrint("Successfully write password")
                self.startReadPolling(context: "Waiting for secured-network join result after password write")

            case .disconnect:
                debugPrint("Successfully write disconnect command")
                self.selectedAccessPoint = nil
                self.startReadPolling(context: "Waiting for disconnect confirmation on 1BB1")
            default:
                break
            }
        }
    }
    
    private func parseAccessPointName(_ value: String) -> String {
        guard value.count > 2 else {
            return ""
        }
        
        let res = String(value.dropFirst(2)).filter { !$0.isWhitespace || $0 == " " }
        return res.replacingOccurrences(of: "\0", with: "", options: .literal, range: nil)
    }
    
    // MARK: Wi-Fi Commmissioning actions
    
    private func readFirmwareVersion() {
        writeCommandState(.readFirmware)
    }
    
    private func selectAP(_ ap: SILWifiCommissioningAccessPoint) {
        if ap.securityType != .open {
            self.delegate?.showPasswordPopup(ap)
        } else {
            activityLogHelper?.logAccessPointSelected(name: ap.name, security: ap.securityType)
            self.joinAP(ap, password: nil)
        }
    }
    
    private func writeSecurityType(securityType: SILWifiCommissioningSecurityType) {
        writeCommandState(.security(securityType))
    }
    
    private func checkConnectionStatus() {
        self.wifiCommissioningState.value = .checkingStatusStarted
        writeCommandState(.connectionStatus)
    }
    
    private func writePassword() {
        if let password = self.selectedAccessPointPassword {
            writeCommandState(.password(password))
        }
    }
    
    private func writeCommandState(_ command: WriteCommandType) {
        self.writeCommandState = command
        if let commandData = writeCommandState.command {
            activityLogHelper?.logWriteRequest(for: writeCharacteristic, data: commandData, command: command)
            self.peripheralDelegate.writeToCharacteristic(data: commandData, characteristic: writeCharacteristic, writeType: .withResponse)
        }
    }
    
    // MARK: CellModel helpers
    
    private func updateAccessPoints(_ accessPoint: SILWifiCommissioningAccessPoint) {
        if let index = accessPoints.firstIndex(where: { $0.name == accessPoint.name}) {
            accessPoints[index] = accessPoint
        } else {
            accessPoints.append(accessPoint)
        }
        self.accessPointsCellModels.value = createCellModels()
    }
    
    private func createCellModels() -> [SILWifiCommissioningAPCellViewModel] {
        return accessPoints.map { ap in
            if !ap.connected {
                let selectAction: () -> () = selectedAccessPoint != nil ? { self.delegate?.showDisconnectNeededPopup() } : { self.selectAP(ap) }
                return SILWifiCommissioningAPCellViewModel(accessPoint: ap, selectAction: selectAction)
            } else {
                return SILWifiCommissioningConnectedAPCellViewModel(accessPoint: ap, selectAction: { self.delegate?.showDisconnectPopup() })
            }
        }
    }
}
