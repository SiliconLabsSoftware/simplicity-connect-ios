//
//  SILESLDemoViewModel.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 2.2.2023.
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import Foundation
import RxSwift
import RxCocoa
import CoreBluetooth

enum SILESLDemoViewModelState: Equatable, SILESLResponseData {
    case starting
    case provisioningInProgressConfig
    case provisioningInProgressImageUpdate(tag: SILESLTag)
    case processInProgressDisplayImage(address: SILESLIdAddress, imageIndex: Int, imageFile: URL)
    case displayedImageUpdated(address: SILESLIdAddress, imageIndex: Int)
    case finishedWithError(commandName: String, error: SILESLCommandGenericError)
    case imageUpdateProgress(progress: String)
    case completed
    case completedWithPopup(text: String)
}

enum SILESLDemoTab: Int {
    case oneToOne = 0
    case group = 1
}

class SILESLDemoViewModel {
    private let centralManager: SILCentralManager
    private var peripheralDelegate: SILESLPeripheralDelegate?
    private let notificationCenter: NotificationCenter
    private let peripheral: CBPeripheral
    private var peripheralReferences: SILESLPeripheralGATTReferences!
    private let commandRunnerFactory: SILESLCommandRunnerFactory
    private var currentRunningCommand: (any SILESLCommandRunner)?
    /// Long-lived subscriptions (GATT init / notification ready). Not cleared between commands.
    private var lifecycleDisposeBag = DisposeBag()
    /// Per-command result subscriptions only.
    private var commandDisposeBag = DisposeBag()
    private var hasStartedSession = false
    private(set) var isInitialized = false
    var areGroupLedsOn = false
    /// Non-nil leave reason when the demo should pop (e.g. `device_disconnected`).
    let shouldLeaveViewController: PublishRelay<String?> = PublishRelay()
    let shouldShowPopupWithError: PublishRelay<SILESLPeripheralDelegateError?> = PublishRelay()
    let commandState: PublishRelay<SILESLDemoViewModelState> = PublishRelay()
    var tagViewModels: [SILESLDemoTagViewModel] = []
    private(set) var tags: [SILESLTag] = []
    let groupManager = SILESLDemoGroupManager()
    var selectedTab: SILESLDemoTab = .oneToOne
    private(set) var selectedGroupId: UInt = SILESLDemoGroupManager.defaultGroupId
    weak var activityLogHelper: SILESLActivityLogHelper?

    var peripheralNameForLogging: String {
        peripheral.name ?? "Access Point"
    }
    /// After a delayed / at-time LED is accepted, ping once it should have applied.
    private var pendingLedStateRefresh: DispatchWorkItem?
    private var ledRefreshQueue: [(address: SILESLIdAddress, groupId: UInt?)] = []
    /// True while a delay / at-time LED or display command is still waiting to apply on the AP.
    private var hasPendingTimedSchedule = false
    /// Human-readable pending schedule, e.g. "for 5 seconds" / "at 09:05:07".
    private var pendingTimedScheduleDescription: String?
    private var pendingTimedScheduleExpiryWork: DispatchWorkItem?
    /// Light GATT traffic so the AP does not supervision-timeout during a queued Delay / At time.
    private var linkKeepAliveTimer: Timer?
    
    init(centralManager: SILCentralManager,
         peripheralDelegate: SILESLPeripheralDelegate,
         commandRunnerFactory: SILESLCommandRunnerFactory = SILESLCommandRunnerFactory(),
         notificationCenter: NotificationCenter = .default) {
        self.centralManager = centralManager
        self.peripheralDelegate = peripheralDelegate
        self.peripheral = self.peripheralDelegate!.peripheral
        self.peripheralReferences = self.peripheralDelegate!.peripheralReferences
        self.commandRunnerFactory = commandRunnerFactory
        self.notificationCenter = notificationCenter
        // Display / upload image previews are session-only; wipe memory + disk leftovers after app kill.
        SILESLKnownImagesStore.clearSession()
    }

    func attachActivityLogHelper(_ helper: SILESLActivityLogHelper) {
        activityLogHelper = helper
        commandRunnerFactory.activityLogHelper = helper
        peripheralDelegate?.activityLogHelper = helper
    }
    
    func viewWillAppear() {
        if hasStartedSession {
            restorePeripheralDelegateIfNeeded()
            return
        }
        hasStartedSession = true
        subscribeForCentralManagerNotifications()
        subscribeToPeripheralDelegate()
        activityLogHelper?.logDiscoverServicesRequest()
        peripheralDelegate?.discoverGATTDatabase()
    }
    
    /// - Parameter isLeaving: Disconnect only when popping/dismissing this screen.
    ///   Modal presentations (QR, pickers, action sheets) must not tear down the AP link.
    func viewWillDisappear(isLeaving: Bool = true) {
        if isLeaving {
            abortActiveProcess()
            cancelPendingLedStateRefresh()
            clearPendingTimedSchedule()
            unsubscribeFromCentralManagerNotifications()
            centralManager.disconnectConnectedPeripheral()
            lifecycleDisposeBag = DisposeBag()
            commandDisposeBag = DisposeBag()
            hasStartedSession = false
            isInitialized = false
        }
    }
    
    func abortActiveProcess() {
        if let imageUpdate = currentRunningCommand as? SILESLImageUpdate {
            imageUpdate.forceAbort()
        } else if let provisioningTag = currentRunningCommand as? SILESLProvisioningTag {
            provisioningTag.forceAbort()
        }
        clearAfterCommand()
        UserDefaults.standard.setValue(false, forKey: "isImageUploadStarted")
    }
    
    private func cancelPendingLedStateRefresh() {
        pendingLedStateRefresh?.cancel()
        pendingLedStateRefresh = nil
        ledRefreshQueue.removeAll()
    }
    
    private func clearPendingTimedSchedule() {
        hasPendingTimedSchedule = false
        pendingTimedScheduleDescription = nil
        pendingTimedScheduleExpiryWork?.cancel()
        pendingTimedScheduleExpiryWork = nil
        stopLinkKeepAlive()
    }
    
    private func markTimedSchedulePending(_ schedule: SILESLCommandSchedule) {
        hasPendingTimedSchedule = true
        pendingTimedScheduleDescription = schedule.scheduledDescription
        pendingTimedScheduleExpiryWork?.cancel()
        startLinkKeepAliveIfNeeded()
        guard let delay = schedule.secondsUntilApply else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.hasPendingTimedSchedule = false
            self.pendingTimedScheduleDescription = nil
            self.pendingTimedScheduleExpiryWork = nil
            // Keep the link warm a few seconds past apply — AP is busiest then.
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                self?.stopLinkKeepAlive()
            }
        }
        pendingTimedScheduleExpiryWork = work
        // Unlock Now / new schedules when the timed command should have applied.
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, delay), execute: work)
    }
    
    private func startLinkKeepAliveIfNeeded() {
        guard linkKeepAliveTimer == nil else { return }
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.sendLinkKeepAlive()
        }
        linkKeepAliveTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        sendLinkKeepAlive()
    }
    
    private func stopLinkKeepAlive() {
        linkKeepAliveTimer?.invalidate()
        linkKeepAliveTimer = nil
    }
    
    private func sendLinkKeepAlive() {
        guard linkKeepAliveTimer != nil else { return }
        guard currentRunningCommand == nil else { return }
        guard let controlPoint = peripheralReferences.eslControlPoint else { return }
        // Read (not a CLI write) — enough traffic to prevent AP supervision timeout while idle.
        peripheral.readValue(for: controlPoint)
    }
    
    /// Blocks Now / Delay / At time while a timed command is still pending.
    /// Reset LED (`cancelTimed`) remains allowed so the user can clear it.
    private func rejectIfTimedScheduleBlocked(_ schedule: SILESLCommandSchedule) -> Bool {
        guard !schedule.isCancelTimed else { return false }
        guard hasPendingTimedSchedule else { return false }
        activityLogHelper?.logTimedScheduleBlocked(pendingDescription: pendingTimedScheduleDescription)
        if let when = pendingTimedScheduleDescription {
            commandState.accept(.completedWithPopup(
                text: "Timed commands are queued on the Access Point (\(when))."
            ))
        } else {
            commandState.accept(.completedWithPopup(
                text: "Timed commands are queued on the Access Point."
            ))
        }
        return true
    }
    
    /// True while any ESL command/process owns the GATT control point.
    var isCommandInProgress: Bool {
        return currentRunningCommand != nil
    }
    
    @discardableResult
    private func beginCommand(named name: String) -> Bool {
        guard currentRunningCommand == nil else {
            commandState.accept(.finishedWithError(commandName: name, error: .busy))
            return false
        }
        return true
    }
    
    //MARK: Provisioning
    func provisionTag(with qrData: [UInt8]) {
        // A prior connect can still own the GATT slot after AP CONN_TIMEOUT; always
        // clear it so a new QR scan never surfaces a false ".busy" error.
        if currentRunningCommand != nil {
            abortActiveProcess()
        }
        
        guard beginCommand(named: "Provisioning") else { return }
        activityLogHelper?.logProvisionStarted()
        let provisioningTag = commandRunnerFactory.createCommandProvisioning(peripheral: peripheral,
                                                                             peripheralReferences: peripheralReferences,
                                                                             commandRunnerFactory: commandRunnerFactory,
                                                                             qrData: qrData)
        currentRunningCommand = provisioningTag
        
        provisioningTag.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            
            switch result {
            case .success(let state):
                self.processUpdate(state: state)
                self.commandState.accept(state)
                
            case .failure(let error):
                self.clearAfterCommand()
                if case .canceled = error {
                    UserDefaults.standard.setValue(false, forKey: "isImageUploadStarted")
                    self.commandState.accept(.completed)
                } else {
                    self.commandState.accept(.finishedWithError(commandName: "Provisioning", error: error))
                }
            }
        }).disposed(by: commandDisposeBag)
        // AP connection-open timeout is ~10s; keep margin so the GATT error can arrive.
        provisioningTag.perform(timeout: 30.0)
    }
    
    func tagWithAddressIsProvisioned(_ address: SILBluetoothAddress) -> Bool {
        return tags.contains(where: { tag in tag.btAddress == address })
    }
    
    private func processUpdate(state: SILESLDemoViewModelState) {
        switch state {
        case .provisioningInProgressImageUpdate(tag: let tag):
            tag.groupId = SILESLDemoGroupManager.defaultGroupId
            self.appendProvisionedTag(tag)
            
        case .processInProgressDisplayImage(address: let address, imageIndex: let imageIndex, imageFile: let imageFile):
            self.updateTagViewModels(address: address, imageIndex: imageIndex, imageFile: imageFile)
            
        case .displayedImageUpdated(address: let address, imageIndex: let imageIndex):
            self.updateDisplayedImageIndex(address: address, imageIndex: UInt(imageIndex))
            
        case .completed:
            self.clearAfterCommand()
            
        default:
            break
        }
    }
    
    func configureConnectedTag() {
        activityLogHelper?.logProvisionState("Configuring connected tag")
        if let provisioningTag = self.currentRunningCommand as? SILESLProvisioningTag {
            provisioningTag.configureConnectedTag()
        }
    }
    
    func imageUpdateAtProvisioning(address: SILESLIdAddress, uploads: [(UInt, URL)], showImageAfterUpdate: Bool) {
        activityLogHelper?.logImageUpload(address: address,
                                          groupId: nil,
                                          uploads: uploads,
                                          showImageAfterUpdate: showImageAfterUpdate)
        if let provisioningTag = self.currentRunningCommand as? SILESLProvisioningTag {
            provisioningTag.imageUpdate(address: address, uploads: uploads, showImageAfterUpdate: showImageAfterUpdate)
        }
    }
    
    func disconnectConnectedTag() {
        activityLogHelper?.logTagSessionState("Disconnecting tag without configure")
        if let provisioningTag = self.currentRunningCommand as? SILESLProvisioningTag {
            provisioningTag.disconnectConnectedTag()
        }
    }
    
    func cancelImageUpload() -> Bool {
        var isCanceled = false
        if let provisioningTag = self.currentRunningCommand as? SILESLProvisioningTag {
            isCanceled = provisioningTag.cancelUploading()
        } else if let imageUpdate = self.currentRunningCommand as? SILESLImageUpdate {
            isCanceled = imageUpdate.cancelUploadingImage()
        }
        if isCanceled {
            UserDefaults.standard.setValue(false, forKey: "isImageUploadStarted")
        }
        return isCanceled
    }
    
    //MARK: Groups
    func selectGroup(id: UInt) {
        selectedGroupId = id
    }
    
    func members(of groupId: UInt) -> [SILESLTag] {
        return groupManager.members(of: groupId, in: tags)
    }
    
    func moveTag(_ tag: SILESLTag, toGroupId groupId: UInt) {
        guard beginCommand(named: "Move Tag") else { return }
        guard let eslIdValue = UInt(tag.eslId.rawValue) else {
            commandState.accept(.finishedWithError(commandName: "Move Tag", error: .unknown))
            return
        }
        guard groupManager.group(for: groupId) != nil else {
            commandState.accept(.finishedWithError(commandName: "Move Tag", error: .unknown))
            return
        }
        activityLogHelper?.logMoveTag(eslId: tag.eslId.rawValue,
                                      btAddress: tag.btAddress.address,
                                      fromGroupId: tag.groupId,
                                      toGroupId: groupId)
        
        let process = commandRunnerFactory.createCommandAssignTagGroup(peripheral: peripheral,
                                                                       peripheralReferences: peripheralReferences,
                                                                       commandRunnerFactory: commandRunnerFactory,
                                                                       btAddress: tag.btAddress,
                                                                       eslId: eslIdValue,
                                                                       targetGroupId: groupId)
        currentRunningCommand = process
        process.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            self.clearAfterCommand()
            switch result {
            case .success:
                tag.groupId = groupId
                self.selectGroup(id: groupId)
                self.buildTagViewModels()
                self.commandState.accept(.completed)
            case .failure(let error):
                self.commandState.accept(.finishedWithError(commandName: "Move Tag", error: error))
            }
        }).disposed(by: commandDisposeBag)
        commandState.accept(.starting)
        // Advertisement reconnect after lost PAwR sync can take several seconds.
        process.perform(timeout: 30.0)
    }
    
    //MARK: Commands
    func listTags() {
        guard beginCommand(named: "List") else { return }
        let list = commandRunnerFactory.createCommandListRunner(peripheral: peripheral,
                                                                peripheralReferences: peripheralReferences)
        currentRunningCommand = list
        
        list.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            self.clearAfterCommand()
            
            switch result {
            case .success(let tags):
                self.updateTags(tags)
                self.buildTagViewModels()
                self.activityLogHelper?.logListTagsCompleted(count: tags.count,
                                                             partitionKey: SILESLDemoConfiguration.partition(for: .accessPoint))
                self.commandState.accept(.completed)
                
            case .failure(let error):
                self.commandState.accept(.finishedWithError(commandName: "List", error: error))
            }
        }).disposed(by: commandDisposeBag)
        self.commandState.accept(.starting)
        list.perform(timeout: 10.0)
    }
    
    func imageUpdate(address: SILESLIdAddress,
                     imageIndex: UInt,
                     imageFile: URL,
                     showImageAfterUpdate: Bool = false,
                     groupId: UInt? = nil) {
        imageUpdate(address: address,
                    uploads: [(imageIndex, imageFile)],
                    showImageAfterUpdate: showImageAfterUpdate,
                    groupId: groupId)
    }
    
    func imageUpdate(address: SILESLIdAddress,
                     uploads: [(UInt, URL)],
                     showImageAfterUpdate: Bool = false,
                     groupId: UInt? = nil) {
        guard beginCommand(named: "Image Update") else { return }
        activityLogHelper?.logImageUpload(address: address,
                                          groupId: groupId,
                                          uploads: uploads,
                                          showImageAfterUpdate: showImageAfterUpdate)
        let imageUpdateProcess = commandRunnerFactory.createCommandImageUpdate(peripheral: peripheral,
                                                                               peripheralReferences: peripheralReferences,
                                                                               commandRunnerFactory: commandRunnerFactory,
                                                                               address: address,
                                                                               uploads: uploads,
                                                                               showImageAfterUpdate: showImageAfterUpdate,
                                                                               groupId: groupId)
        currentRunningCommand = imageUpdateProcess
        imageUpdateProcess.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let state):
                self.processUpdate(state: state)
                self.commandState.accept(state)
                
            case .failure(let error):
                self.clearAfterCommand()
                UserDefaults.standard.setValue(false, forKey: "isImageUploadStarted")
                if case .canceled = error {
                    self.commandState.accept(.completed)
                } else {
                    self.commandState.accept(.finishedWithError(commandName: "Image Update", error: error))
                }
            }
        }).disposed(by: commandDisposeBag)
        imageUpdateProcess.perform(timeout: 10.0)
    }
    
    func sendLed(ledState: SILESLLedState,
                 eslId: UInt,
                 index: UInt,
                 groupId: UInt? = nil,
                 schedule: SILESLCommandSchedule = .immediate) {
        sendLed(ledState: ledState, address: .unicast(id: eslId), index: index, groupId: groupId, schedule: schedule)
    }
    
    func sendAllTagsLed(ledState: SILESLLedState,
                        index: UInt,
                        schedule: SILESLCommandSchedule = .immediate) {
        sendLed(ledState: ledState, address: .broadcast, index: index, groupId: nil, schedule: schedule)
    }
    
    func sendGroupLed(ledState: SILESLLedState,
                      groupId: UInt,
                      index: UInt,
                      schedule: SILESLCommandSchedule = .immediate) {
        sendLed(ledState: ledState, address: .broadcast, index: index, groupId: groupId, schedule: schedule)
    }
    
    private func sendLed(ledState: SILESLLedState,
                         address: SILESLIdAddress,
                         index: UInt,
                         groupId: UInt?,
                         schedule: SILESLCommandSchedule) {
        guard !rejectIfTimedScheduleBlocked(schedule) else { return }
        guard beginCommand(named: "Led") else { return }
        activityLogHelper?.logLed(ledState: ledState,
                                  address: address,
                                  groupId: groupId,
                                  index: index,
                                  schedule: schedule)
        let led = commandRunnerFactory.createCommandLedRunner(peripheral: peripheral,
                                                              peripheralReferences: peripheralReferences,
                                                              ledState: ledState,
                                                              address: address,
                                                              index: index,
                                                              groupId: groupId,
                                                              schedule: schedule)
        
        currentRunningCommand = led
        led.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            let ledCommand = self.currentRunningCommand as? SILESLCommandLedRunner
            self.clearAfterCommand()
            
            switch result {
            case .success:
                if schedule.isImmediate, let ledCommand = ledCommand {
                    let requestData = ledCommand.getRequestData()
                    self.updateTagViewModels(address: requestData.address, newLedState: requestData.newLedState, groupId: groupId)
                }
                if schedule.isCancelTimed {
                    self.cancelPendingLedStateRefresh()
                    self.clearPendingTimedSchedule()
                    self.commandState.accept(.completedWithPopup(text: "Pending timed LED cleared on the Access Point."))
                } else if let when = schedule.scheduledDescription {
                    self.markTimedSchedulePending(schedule)
                    self.commandState.accept(.completedWithPopup(text: "LED \(ledState.rawValue) scheduled \(when)."))
                    // Flip mobile LED UI when the delay/at-time elapses (same moment as the board),
                    // instead of waiting on a slow follow-up ping that adds another full delay.
                    self.scheduleLedStateRefreshAfter(schedule,
                                                      address: address,
                                                      groupId: groupId,
                                                      expectedLedState: ledState)
                } else {
                    self.commandState.accept(.completed)
                }
                
            case .failure(let error):
                self.commandState.accept(.finishedWithError(commandName: "Led", error: error))
            }
        }).disposed(by: commandDisposeBag)
        self.commandState.accept(.starting)
        // Unicast LED often requires the AP to (re)connect to the tag; AP retries alone can take ~10s.
        led.perform(timeout: 30.0)
    }
    
    /// After a delay / at-time LED is accepted, update the mobile LED UI when it should apply.
    private func scheduleLedStateRefreshAfter(_ schedule: SILESLCommandSchedule,
                                             address: SILESLIdAddress,
                                             groupId: UInt?,
                                             expectedLedState: SILESLLedState) {
        guard let delay = schedule.secondsUntilApply else { return }
        cancelPendingLedStateRefresh()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            // Match board timing: apply expected LED state locally when the schedule elapses.
            // Do not ping here — a ping at apply time can make the AP drop the phone link.
            self.updateTagViewModels(address: address, newLedState: expectedLedState, groupId: groupId)
            self.commandState.accept(.completed)
        }
        pendingLedStateRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, delay), execute: work)
    }
    
    private func beginLedStateRefresh(address: SILESLIdAddress, groupId: UInt?) {
        switch address {
        case .unicast:
            ledRefreshQueue = [(address, groupId)]
        case .broadcast:
            let members: [SILESLTag]
            if let groupId = groupId {
                members = self.members(of: groupId)
            } else {
                members = tags
            }
            ledRefreshQueue = members.map { ($0.eslId, $0.groupId) }
        }
        pingNextLedRefreshTarget()
    }
    
    private func pingNextLedRefreshTarget() {
        guard !ledRefreshQueue.isEmpty else { return }
        guard currentRunningCommand == nil else {
            // Retry shortly if another command still owns the control point.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.pingNextLedRefreshTarget()
            }
            return
        }
        let target = ledRefreshQueue.removeFirst()
        pingTagRefreshingLed(address: target.address, groupId: target.groupId)
    }
    
    /// Silent ping used only to sync LED UI after a timed LED command.
    private func pingTagRefreshingLed(address: SILESLIdAddress, groupId: UInt?) {
        guard beginCommand(named: "Ping") else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.ledRefreshQueue.insert((address, groupId), at: 0)
                self?.pingNextLedRefreshTarget()
            }
            return
        }
        let ping = commandRunnerFactory.createCommandPingRunner(peripheral: peripheral,
                                                                peripheralReferences: peripheralReferences,
                                                                eslId: address,
                                                                groupId: groupId)
        currentRunningCommand = ping
        ping.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            self.clearAfterCommand()
            if case .success(let response) = result {
                let ledState: SILESLLedState = response.states.contains(.activeLED) ? .on : .off
                self.updateTagViewModels(address: address, newLedState: ledState, groupId: groupId)
                self.commandState.accept(.completed)
            }
            self.pingNextLedRefreshTarget()
        }).disposed(by: commandDisposeBag)
        // No `.starting` — avoid progress HUD for this background refresh.
        ping.perform(timeout: 10.0)
    }
 
    func displayImage(eslId: UInt,
                      imageIndex: UInt,
                      displayIndex: UInt,
                      groupId: UInt? = nil,
                      schedule: SILESLCommandSchedule = .immediate) {
        displayImage(address: .unicast(id: eslId),
                     imageIndex: imageIndex,
                     displayIndex: displayIndex,
                     groupId: groupId,
                     schedule: schedule)
    }
    
    func displayImageAllTags(imageIndex: UInt,
                             displayIndex: UInt,
                             schedule: SILESLCommandSchedule = .immediate) {
        displayImage(address: .broadcast,
                     imageIndex: imageIndex,
                     displayIndex: displayIndex,
                     groupId: nil,
                     schedule: schedule)
    }
    
    func displayImageForGroup(groupId: UInt,
                              imageIndex: UInt,
                              displayIndex: UInt,
                              schedule: SILESLCommandSchedule = .immediate) {
        displayImage(address: .broadcast,
                     imageIndex: imageIndex,
                     displayIndex: displayIndex,
                     groupId: groupId,
                     schedule: schedule)
    }
    
    private func displayImage(address: SILESLIdAddress,
                              imageIndex: UInt,
                              displayIndex: UInt,
                              groupId: UInt?,
                              schedule: SILESLCommandSchedule) {
        guard !rejectIfTimedScheduleBlocked(schedule) else { return }
        guard beginCommand(named: "Display Image") else { return }
        activityLogHelper?.logDisplayImage(address: address,
                                           groupId: groupId,
                                           imageIndex: imageIndex,
                                           displayIndex: displayIndex,
                                           schedule: schedule)
        let displayImage = commandRunnerFactory.createCommandDisplayImageRunner(peripheral: peripheral,
                                                                                peripheralReferences: peripheralReferences, eslId: address,
                                                                                imageIndex: imageIndex,
                                                                                displayIndex: displayIndex,
                                                                                groupId: groupId,
                                                                                schedule: schedule)
        currentRunningCommand = displayImage
        displayImage.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            self.clearAfterCommand()
            
            switch result {
            case .success(let result):
                if schedule.isImmediate {
                    let resolvedIndex = result.imageIndex ?? imageIndex
                    if address == .broadcast {
                        self.updateDisplayedImageIndexForBroadcast(imageIndex: resolvedIndex, groupId: groupId)
                    } else {
                        self.updateDisplayedImageIndex(address: address, imageIndex: resolvedIndex)
                    }
                    self.commandState.accept(.completed)
                } else if let when = schedule.scheduledDescription {
                    self.markTimedSchedulePending(schedule)
                    self.commandState.accept(.completedWithPopup(text: "Display image \(imageIndex) scheduled \(when)."))
                } else {
                    self.commandState.accept(.completed)
                }
                
            case .failure(let error):
                self.commandState.accept(.finishedWithError(commandName: "Display Image", error: error))
            }
        }).disposed(by: commandDisposeBag)
        self.commandState.accept(.starting)
        displayImage.perform(timeout: address == .broadcast ? 30.0 : 10.0)
    }
    
    func deleteTag(address: SILESLIdAddress, groupId: UInt? = nil) {
        guard beginCommand(named: "Delete") else { return }
        activityLogHelper?.logDelete(address: address, groupId: groupId)
        let delete = commandRunnerFactory.createCommandDeleteRunner(peripheral: peripheral,
                                                                    peripheralReferences: peripheralReferences,
                                                                    address: .eslId(address),
                                                                    groupId: groupId)
        currentRunningCommand = delete
    
        delete.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            self.clearAfterCommand()
            
            switch result {
            case .success:
                self.deleteTagViewModel(address: address, groupId: groupId)
                self.commandState.accept(.completed)
                
            case .failure(let error):
                self.commandState.accept(.finishedWithError(commandName: "Delete", error: error))
            }
        }).disposed(by: commandDisposeBag)
        self.commandState.accept(.starting)
        delete.perform(timeout: 10.0)
    }
    
    func pingTag(address: SILESLIdAddress, groupId: UInt? = nil) {
        guard beginCommand(named: "Ping") else { return }
        activityLogHelper?.logPing(address: address, groupId: groupId)
        let ping = commandRunnerFactory.createCommandPingRunner(peripheral: peripheral,
                                                                peripheralReferences: peripheralReferences,
                                                                eslId: address,
                                                                groupId: groupId)
        currentRunningCommand = ping
        
        ping.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            self.clearAfterCommand()
            
            switch result {
            case .success(let response):
                if response.states.contains(.activeLED) {
                    self.updateTagViewModels(address: address, newLedState: .on)
                } else {
                    self.updateTagViewModels(address: address, newLedState: .off)
                }
                
                self.commandState.accept(.completedWithPopup(text: response.description))
                
            case .failure(let error):
                self.commandState.accept(.finishedWithError(commandName: "Ping", error: error))
            }
        }).disposed(by: commandDisposeBag)
        self.commandState.accept(.starting)
        ping.perform(timeout: 10.0)
    }
                                                    
    private func clearAfterCommand() {
        self.commandDisposeBag = DisposeBag()
        self.currentRunningCommand = nil
        restorePeripheralDelegateIfNeeded()
    }
    
    private func restorePeripheralDelegateIfNeeded() {
        guard currentRunningCommand == nil, let peripheralDelegate = peripheralDelegate else { return }
        peripheral.delegate = peripheralDelegate
    }
    
    //MARK: Updating tags
    private func updateTags(_ newTags: [SILESLTag]) {
        var updatedTags = [SILESLTag]()
        
        for newTag in newTags {
            var oldTag: SILESLTag?
            
            if let index = tags.firstIndex(where: { oldTag in oldTag.btAddress == newTag.btAddress }) {
                oldTag = tags[index]
            }
            
            let tag = SILESLTag(btAddress: newTag.btAddress,
                                eslId: newTag.eslId,
                                maxImageIndex: newTag.maxImageIndex,
                                displaysNumber: newTag.displaysNumber,
                                sensors: newTag.sensors,
                                groupId: newTag.groupId)
            if let oldTag = oldTag {
                tag.ledState = oldTag.ledState
                tag.knownImages = oldTag.knownImages
                tag.displayedImageIndex = oldTag.displayedImageIndex
            }
            // Restore One to One slot previews from session memory (cleared when app is swiped away).
            SILESLKnownImagesStore.restoreIfNeeded(onto: tag)
            groupManager.normalizeTagGroup(tag)
            updatedTags.append(tag)
        }
        
        tags = updatedTags
    }
    
    func appendProvisionedTag(_ tag: SILESLTag) {
        SILESLKnownImagesStore.restoreIfNeeded(onto: tag)
        groupManager.normalizeTagGroup(tag)
        tags.append(tag)
        let tagViewModel = createTagViewModel(for: tag)
        tagViewModels.append(tagViewModel)
    }
    
    private func buildTagViewModels() {
        tagViewModels = []
        
        for tag in tags {
            let tagViewModel = createTagViewModel(for: tag)
            tagViewModels.append(tagViewModel)
        }
    }
    
    private func createTagViewModel(for tag: SILESLTag) -> SILESLDemoTagViewModel {
        let tagViewModel = SILESLDemoTagViewModel(tag: tag,
                                                  onTapLedButton: { [weak self] ledState, schedule in
            guard let self = self else { return }
            self.sendLed(ledState: ledState, address: tag.eslId, index: 0, groupId: tag.groupId, schedule: schedule)
        },
                                                  onTapImageUpdateButton: { [weak self] uploads, showImageAfterUpdate in
            guard let self = self else { return }
            if uploads.isEmpty {
                self.commandState.accept(.finishedWithError(commandName: "Image Update", error: .unknown))
            } else {
                self.imageUpdate(address: tag.eslId,
                                 uploads: uploads,
                                 showImageAfterUpdate: showImageAfterUpdate,
                                 groupId: tag.groupId)
            }
        },
                                                  onTapDisplayImageButton: { [weak self] imageIndex, schedule in
            guard let self = self else { return }
            self.displayImage(eslId: UInt(tag.eslId.rawValue)!,
                              imageIndex: imageIndex,
                              displayIndex: 0,
                              groupId: tag.groupId,
                              schedule: schedule)
        },
                                                  onTapDeleteButton: { [weak self] in
            guard let self = self else { return }
            self.deleteTag(address: tag.eslId, groupId: tag.groupId)
        },
                                                  onTapPingButton: { [weak self] in
            guard let self = self else { return }
            self.pingTag(address: tag.eslId, groupId: tag.groupId)
        })
        
        let tagMaxImageIndexViewModel = SILESLDemoTagDetailViewModel(tagDetailName: "Max Image Index", tagDetailValue: "\(tag.maxImageIndex)")
        let tagDisplaysCountViewModel = SILESLDemoTagDetailViewModel(tagDetailName: "Displays Count", tagDetailValue: "\(tag.displaysNumber)")
        let tagGroupViewModel = SILESLDemoTagDetailViewModel(tagDetailName: "Group", tagDetailValue: groupManager.group(for: tag.groupId)?.name ?? "\(tag.groupId)")
        tagViewModel.tagDetailViewModels.append(contentsOf: [tagMaxImageIndexViewModel, tagDisplaysCountViewModel, tagGroupViewModel])
        tagViewModel.isOnLed = tag.ledState == .on ? true : false
        
        if tag.sensors.count > 0 {
            var sensorsValue = ""
            var i = 0
            for sensor in tag.sensors {
                if i != 0 {
                    sensorsValue.append("\n")
                }
                
                sensorsValue.append("\(sensor.rawValue)")
                i += 1
            }

            let tagSensorsViewModel = SILESLDemoTagDetailViewModel(tagDetailName: "Sensors Present", tagDetailValue: sensorsValue)
            tagViewModel.tagDetailViewModels.append(tagSensorsViewModel)
        }
        
        return tagViewModel
    }
    
    private func updateTagViewModels(address: SILESLIdAddress, imageIndex: Int, imageFile: URL) {
        if let index = tagViewModels.firstIndex(where: { tagViewModel in tagViewModel.elsId == address }) {
            tagViewModels[index].updateImage(imageFile, at: imageIndex)
        }
    }
    
    private func updateDisplayedImageIndex(address: SILESLIdAddress, imageIndex: UInt) {
        if let tagIndex = tags.firstIndex(where: { $0.eslId == address }) {
            tags[tagIndex].displayedImageIndex = imageIndex
        }
        if let viewModelIndex = tagViewModels.firstIndex(where: { $0.elsId == address }) {
            tagViewModels[viewModelIndex].updateDisplayedImageIndex(imageIndex)
        }
    }
    
    private func updateDisplayedImageIndexForBroadcast(imageIndex: UInt, groupId: UInt?) {
        let matchingTags: [SILESLIdAddress]
        if let groupId = groupId {
            matchingTags = tags.filter { $0.groupId == groupId }.map { $0.eslId }
        } else {
            matchingTags = tags.map { $0.eslId }
        }
        for address in matchingTags {
            updateDisplayedImageIndex(address: address, imageIndex: imageIndex)
        }
    }
    
    private func updateTagViewModels(address: SILESLIdAddress, newLedState: SILESLLedState, groupId: UInt? = nil) {
        let isledOn = newLedState == .on ? true : false
        if address.rawValue == "all" {
            self.areGroupLedsOn = isledOn
            for tagViewModel in tagViewModels {
                if let groupId = groupId {
                    if let tagIndex = tags.firstIndex(where: { $0.eslId == tagViewModel.elsId }),
                       tags[tagIndex].groupId == groupId {
                        tagViewModel.isOnLed = isledOn
                    }
                } else {
                    tagViewModel.isOnLed = isledOn
                }
            }
        } else if let index = tagViewModels.firstIndex(where: { tagViewModel in tagViewModel.elsId == address }) {
                tagViewModels[index].isOnLed = isledOn
        }
    }
    
    private func deleteTagViewModel(address: SILESLIdAddress, groupId: UInt? = nil) {
        if let index = tags.firstIndex(where: { tag in
            guard tag.eslId == address else { return false }
            if let groupId = groupId {
                return tag.groupId == groupId
            }
            return true
        }) {
            tags.remove(at: index)
            buildTagViewModels()
        }
    }
    
    //MARK: Initialization
    private func subscribeToPeripheralDelegate() {
        lifecycleDisposeBag = DisposeBag()
        
        peripheralDelegate?.initializationState.asObservable().subscribe(onNext: { [weak self] error in
            guard let self = self else { return }
            if error != nil {
                self.shouldShowPopupWithError.accept(error)
                return
            }
            // Prefer didUpdateNotificationStateFor; fall back if CCCD callbacks are delayed.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                guard let self = self, !self.isInitialized else { return }
                self.peripheralDelegate?.checkIfCharacteristicsAreNotifying()
            }
        }).disposed(by: lifecycleDisposeBag)
        
        peripheralDelegate?.notificationState.asObservable().subscribe(onNext: { [weak self] error in
            guard let self = self else { return }
            self.shouldShowPopupWithError.accept(error)
            if error == nil {
                self.peripheralReferences = self.peripheralDelegate?.peripheralReferences
                self.isInitialized = true
                self.listTags()
            }
        }).disposed(by: lifecycleDisposeBag)
    }
    
    private func subscribeForCentralManagerNotifications() {
        self.notificationCenter.addObserver(self,
                                            selector: #selector(handleDisconnectNotification),
                                            name: .SILCentralManagerDidDisconnectPeripheral,
                                            object: nil)
        
        self.notificationCenter.addObserver(self,
                                            selector: #selector(handleBluetoothDisabledNotification),
                                            name: .SILCentralManagerBluetoothDisabled,
                                            object: nil)
    }
    
    @objc func handleDisconnectNotification() {
        debugPrint("Did disconnect peripheral")
        activityLogHelper?.logDisconnected()
        unsubscribeFromCentralManagerNotifications()
        shouldLeaveViewController.accept("device_disconnected")
    }
    
    @objc func handleBluetoothDisabledNotification() {
        debugPrint("Did disable Bluetooth")
        activityLogHelper?.logBluetoothDisabled()
        unsubscribeFromCentralManagerNotifications()
        shouldLeaveViewController.accept("bluetooth_disabled")
    }
    
    private func unsubscribeFromCentralManagerNotifications() {
        self.notificationCenter.removeObserver(self)
    }
}

