//
//  SILESLDemoViewController.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 2.2.2023.
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import Foundation
import UIKit
import RxSwift
import RxCocoa
import SVProgressHUD

protocol QRMetadataDelegate: class {
    func setQRData(_ data: ESLQRData?)
}

class SILESLDemoViewController: UIViewController, UIGestureRecognizerDelegate, UITableViewDelegate, UITableViewDataSource, QRMetadataDelegate, UIDocumentPickerDelegate, WYPopoverControllerDelegate {
    @IBOutlet weak var tagsTableView: UITableView!
    @IBOutlet weak var noSynchronizedTagsStackView: UIStackView!
    @IBOutlet weak var groupLedButton: UIButton!
    @IBOutlet weak var groupDisplayImageButton: UIButton!
    @IBOutlet weak var progressPopupBgView: UIView!
    @IBOutlet weak var popupView: UIView!
    @IBOutlet weak var progressLabel: UILabel!
    
    var popover: WYPopoverController?
    
    var viewModel: SILESLDemoViewModel!
    private let activityLogHelper = SILESLActivityLogHelper()
    private var didEndActivityLogSession = false
    private let disposeBag = DisposeBag()
    private let modeSegmentedControl = UISegmentedControl(items: ["One to One", "Group"])
    private let modeSegmentContainer = UIView()
    private let groupTitleCellReuseId = "ESLGroupTitleCell"
    private let groupMemberCellReuseId = "ESLGroupMemberCell"
    private let groupMemberInfoButtonTag = 92001
    private let groupSelectButtonTag = 92002
    private var didInstallGroupPickerGesture = false
    private var groupControlView: UIView? {
        return groupLedButton.superview?.superview
    }
    private var groupControlTitleLabel: UILabel? {
        return groupControlView?.subviews.compactMap({ $0 as? UILabel }).first
    }
    private var groupControlSeparatorView: UIView? {
        return groupControlView.flatMap { control in
            control.superview?.subviews.first(where: { $0 !== control && $0.bounds.height <= 2 })
        }
    }
    private var disabledTextColor: UIColor {
        return UIColor.sil_subtitleText()
    }
    private var primaryTextColor: UIColor {
        return UIColor.sil_primaryText()
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        setLeftAlignedTitle("ESL Network")
        activityLogHelper.startSession()
        let deviceName = viewModel?.peripheralNameForLogging ?? "Access Point"
        activityLogHelper.logDemoStarted(deviceName: deviceName)
        viewModel.attachActivityLogHelper(activityLogHelper)
        setupModeSegmentedControl()
        setupNavigationBarButtons()
        tagsTableView.register(UITableViewCell.self, forCellReuseIdentifier: groupTitleCellReuseId)
        // Clear so storyboard bgView_image shows behind tag cards.
        tagsTableView.backgroundColor = .clear
        tagsTableView.backgroundView = nil
        tagsTableView.superview?.backgroundColor = .clear
        reloadTable()
        progressPopupBgView.isHidden = true
        popupView.tb_applyRoundedCorner(10)
        UserDefaults.standard.setValue(false, forKey: "isImageUploadStarted")
        progressLabel.text = "Image update progress: "
        applyTabVisibility()
        installGroupPickerGestureIfNeeded()
        subscribeToViewModel()
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        let needsInitialization = !viewModel.isInitialized
        viewModel.viewWillAppear()
        if needsInitialization {
            showProgressView(with: "Initializing device...")
        }
        configureNavigationController()
        navigationController?.navigationBar.standardAppearance.shadowColor = .clear
        navigationController?.navigationBar.scrollEdgeAppearance?.shadowColor = .clear
        addWhiteLineBelowNavigationBar()
        addRedLineBelowNavigationBar(below: modeSegmentContainer)
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        SVProgressHUD.dismiss()
        popover = nil
        let isLeaving = isMovingFromParent || isBeingDismissed
        viewModel.viewWillDisappear(isLeaving: isLeaving)
        if isLeaving {
            endActivityLogSession(reason: "user_exit")
            SILESLKnownImagesStore.clearSession()
            self.navigationController?.tabBarController?.showTabBarAndUpdateFrames()
        }
    }

    private func endActivityLogSession(reason: String) {
        guard !didEndActivityLogSession else { return }
        didEndActivityLogSession = true
        let deviceName = viewModel?.peripheralNameForLogging ?? "Access Point"
        activityLogHelper.logDemoStopped(deviceName: deviceName)
        activityLogHelper.endSession(reason: reason)
    }
    
    private func setupModeSegmentedControl() {
        modeSegmentedControl.selectedSegmentIndex = 0
        modeSegmentedControl.addTarget(self, action: #selector(modeSegmentChanged(_:)), for: .valueChanged)
        navigationItem.titleView = nil
        
        modeSegmentContainer.translatesAutoresizingMaskIntoConstraints = false
        modeSegmentContainer.backgroundColor = UIColor.appNavigationPrimary
        modeSegmentedControl.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(modeSegmentContainer)
        modeSegmentContainer.addSubview(modeSegmentedControl)
        
        guard let groupControl = groupControlView else {
            NSLayoutConstraint.activate([
                modeSegmentContainer.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
                modeSegmentContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                modeSegmentContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                modeSegmentContainer.heightAnchor.constraint(equalToConstant: 52),
                modeSegmentedControl.leadingAnchor.constraint(equalTo: modeSegmentContainer.leadingAnchor, constant: 16),
                modeSegmentedControl.trailingAnchor.constraint(equalTo: modeSegmentContainer.trailingAnchor, constant: -16),
                modeSegmentedControl.centerYAnchor.constraint(equalTo: modeSegmentContainer.centerYAnchor)
            ])
            return
        }
        
        // Move GroupControlView below the tab strip (was pinned to safe-area top in storyboard).
        view.constraints
            .filter { constraint in
                let firstIsGroupTop = (constraint.firstItem as? UIView) === groupControl && constraint.firstAttribute == .top
                let secondIsGroupTop = (constraint.secondItem as? UIView) === groupControl && constraint.secondAttribute == .top
                return firstIsGroupTop || secondIsGroupTop
            }
            .forEach { $0.isActive = false }
        
        NSLayoutConstraint.activate([
            modeSegmentContainer.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            modeSegmentContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            modeSegmentContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            modeSegmentContainer.heightAnchor.constraint(equalToConstant: 52),
            modeSegmentedControl.leadingAnchor.constraint(equalTo: modeSegmentContainer.leadingAnchor, constant: 16),
            modeSegmentedControl.trailingAnchor.constraint(equalTo: modeSegmentContainer.trailingAnchor, constant: -16),
            modeSegmentedControl.centerYAnchor.constraint(equalTo: modeSegmentContainer.centerYAnchor),
            groupControl.topAnchor.constraint(equalTo: modeSegmentContainer.bottomAnchor, constant: 1)
        ])
        view.bringSubviewToFront(modeSegmentContainer)
    }
    
    @objc private func modeSegmentChanged(_ sender: UISegmentedControl) {
        viewModel.selectedTab = SILESLDemoTab(rawValue: sender.selectedSegmentIndex) ?? .oneToOne
        activityLogHelper.logTabSelected(viewModel.selectedTab)
        setupNavigationBarButtons()
        applyTabVisibility()
        reloadTable()
    }
    
    private func applyTabVisibility() {
        guard let viewModel = viewModel else { return }
        let isGroupTab = viewModel.selectedTab == .group
        groupControlView?.isHidden = !isGroupTab
        groupControlSeparatorView?.isHidden = !isGroupTab
        if let height = groupControlView?.constraints.first(where: { $0.firstAttribute == .height && ($0.firstItem as? UIView) === groupControlView }) {
            height.constant = isGroupTab ? 110 : 0
        }
        if let label = groupControlTitleLabel {
            let groupName = viewModel.groupManager.group(for: viewModel.selectedGroupId)?.name ?? "Group"
            label.text = isGroupTab ? "\(groupName) Control ▾" : "Group Control"
            label.isUserInteractionEnabled = isGroupTab
        }
        // Storyboard "Tags" section title under the table area.
        if let tagsTitleLabel = tagsTableView.superview?.subviews.compactMap({ $0 as? UILabel }).first(where: { $0.text == "Tags" || $0.text == "Groups" }) {
            tagsTitleLabel.text = isGroupTab ? "Groups" : "Tags"
        }
        view.layoutIfNeeded()
    }
    
    private func installGroupPickerGestureIfNeeded() {
        guard !didInstallGroupPickerGesture, let label = groupControlTitleLabel else { return }
        didInstallGroupPickerGesture = true
        label.isUserInteractionEnabled = true
        let tap = UITapGestureRecognizer(target: self, action: #selector(presentGroupPicker))
        label.addGestureRecognizer(tap)
    }
    
    @objc private func presentGroupPicker() {
        let sheet = UIAlertController(title: "Select Group",
                                      message: "Group Control and LED / Display actions use this group.",
                                      preferredStyle: .actionSheet)
        for group in viewModel.groupManager.groups {
            let count = viewModel.members(of: group.id).count
            let title = "\(group.name) (\(count))"
            sheet.addAction(UIAlertAction(title: title, style: .default, handler: { [weak self] _ in
                self?.viewModel.selectGroup(id: group.id)
                self?.activityLogHelper.logGroupSelected(groupId: group.id, groupName: group.name)
                self?.applyTabVisibility()
                self?.reloadTable()
            }))
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let popover = sheet.popoverPresentationController, let source = groupControlTitleLabel {
            popover.sourceView = source
            popover.sourceRect = source.bounds
        }
        present(sheet, animated: true)
    }
    
    private func setupNavigationBarButtons() {
        let refreshButton = UIButton(type: .custom)
        refreshButton.setImage(UIImage(systemName: "arrow.clockwise"), for: .normal)
        refreshButton.tintColor = .white
        refreshButton.frame = CGRect(x: 0, y: 0, width: 40, height: 30)
        refreshButton.addTarget(self, action: #selector(refreshButtonWasTapped(_:)), for: .touchUpInside)
        let refreshBarButtonItem = UIBarButtonItem(customView: refreshButton)

        let scanButton = UIButton(type: .custom)
        scanButton.setImage(UIImage(named: "qr")!, for: .normal)
        scanButton.tintColor = .white
        scanButton.frame = CGRect(x: 0, y: 0, width: 40, height: 30)
        scanButton.addTarget(self, action: #selector(scanQRButtonWasTapped(_:)), for: .touchUpInside)
        let scanBarButtonItem = UIBarButtonItem(customView: scanButton)

        let logsBarButtonItem = UIBarButtonItem(image: UIImage(named: "logsIcon"),
                                                style: .plain,
                                                target: self,
                                                action: #selector(activityLogBarButtonTapped(_:)))
        logsBarButtonItem.tintColor = .white
        SILNavBarChrome.hideSharedBackground(on: logsBarButtonItem)
        SILNavBarChrome.hideSharedBackground(on: scanBarButtonItem)
        SILNavBarChrome.hideSharedBackground(on: refreshBarButtonItem)

        // Trailing-most first: LOGS, then QR, then refresh.
        let items = [logsBarButtonItem, scanBarButtonItem, refreshBarButtonItem]
        navigationItem.setRightBarButtonItems(items, animated: false)
        // Tab switches recreate bar items; re-hide Liquid Glass shared background (One to One style).
        SILNavBarChrome.hideSharedBackground(on: navigationItem)
        if let navigationBar = navigationController?.navigationBar {
            SILNavBarChrome.flatten(on: navigationBar)
        }
    }

    @objc private func activityLogBarButtonTapped(_ sender: UIBarButtonItem) {
        let logViewController = SILESLActivityLogViewController(source: .currentSession)
        navigationController?.pushViewController(logViewController, animated: true)
    }
    
    @objc private func refreshButtonWasTapped(_ sender: Any) {
        activityLogHelper.logRefreshTags()
        viewModel.listTags()
    }
    
    @objc private func scanQRButtonWasTapped(_ sender: Any) {
        activityLogHelper.logQRScanStarted()
        if let qrScannerViewController = storyboard?.instantiateViewController(withIdentifier: "scanQR") as? QRScannerViewController {
            qrScannerViewController.viewModel = QRScannerViewModel()
            qrScannerViewController.delegate = self
            present(qrScannerViewController, animated: true, completion: nil)
        }
    }
    
    func setQRData(_ data: ESLQRData?) {
        if let qrData = data {
            if !viewModel.tagWithAddressIsProvisioned(qrData.bluetoothAddress) {
                activityLogHelper.logQRScanResult(success: true, message: "BT Address: \(qrData.bluetoothAddress.address)")
                // Defer until after the QR scanner finishes dismissing so GATT ownership
                // is not raced by viewWillAppear restore during an in-flight connect.
                DispatchQueue.main.async { [weak self] in
                    self?.viewModel.provisionTag(with: qrData.rawData)
                }
            } else {
                activityLogHelper.logQRScanResult(success: false, message: "Tag is already provisioned")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    self.alertWithOKButton(title: "Error", message: "Tag is already provisioned")
                }
            }
        } else {
            activityLogHelper.logQRScanResult(success: false, message: "Wrong format of QR code")
            self.alertWithOKButton(title: "Error", message: "Wrong format of QR code")
        }
    }
    
    private func subscribeToViewModel() {
        viewModel.shouldLeaveViewController.asObservable().subscribe(onNext: { [weak self] reason in
            guard let self = self else { return }
            if let reason = reason {
                self.endActivityLogSession(reason: reason)
                self.navigationController?.popViewController(animated: true)
            }
        }).disposed(by: disposeBag)
        
        viewModel.shouldShowPopupWithError.asObservable().subscribe(onNext: { [weak self] error in
            guard let self = self else { return }
            self.hideProgressView()
            if let error = error {
                self.activityLogHelper.logGATTSetupFailed(reason: error.localizedDescription)
                self.showInitializationErrorPopup(error: error)
            }
        }).disposed(by: disposeBag)
        
        viewModel.commandState.asObservable().subscribe(onNext: { [weak self] commandState in
            guard let self = self else { return }
            switch commandState {
            case .starting:
                if UserDefaults.standard.bool(forKey: "isImageUploadStarted") {
                    progressPopupBgView.isHidden = false
                    progressLabel.text = "Image update progress: "
                } else {
                    self.showProgressView(with: "Command in progress")
                }
            case .provisioningInProgressConfig:
                SVProgressHUD.dismiss()
                self.showProvisioningProgressPopup()
                
            case .provisioningInProgressImageUpdate(let tag):
                SVProgressHUD.dismiss()
                progressPopupBgView.isHidden = true
                self.showImageUpdatePopup(for: tag)
            
            case .finishedWithError(commandName: let commandName, error: let error):
                SVProgressHUD.dismiss()
                progressPopupBgView.isHidden = true
                UserDefaults.standard.setValue(false, forKey: "isImageUploadStarted")
                self.activityLogHelper.logCommandFailed(name: commandName, error: error)
                self.alertWithOKButton(title: "Error", message: "Command \(commandName) failed with error \(error.localizedDescription)")
                
            case .imageUpdateProgress(progress: let progress):
                progressPopupBgView.isHidden = false
                progressLabel.text = "Image update progress:\n \(progress)"
                UserDefaults.standard.setValue(true, forKey: "isImageUploadStarted")
                SVProgressHUD.dismiss()
                self.reloadTable()
            case .displayedImageUpdated:
                // Terminal for provisioning "show after upload"; also can precede disconnect on tag image update.
                SVProgressHUD.dismiss()
                progressPopupBgView.isHidden = true
                UserDefaults.standard.setValue(false, forKey: "isImageUploadStarted")
                self.reloadTable()
            case .completed:
                SVProgressHUD.dismiss()
                progressPopupBgView.isHidden = true
                UserDefaults.standard.setValue(false, forKey: "isImageUploadStarted")
                self.applyTabVisibility()
                self.reloadTable()
                
            case .completedWithPopup(text: let text):
                SVProgressHUD.dismiss()
                progressPopupBgView.isHidden = true
                UserDefaults.standard.setValue(false, forKey: "isImageUploadStarted")
                self.reloadTable()
                let lower = text.lowercased()
                let isScheduleBlocked = lower.contains("timed commands are queued")
                let isScheduleFeedback = lower.contains("scheduled")
                    || lower.contains("timed led")
                if isScheduleBlocked {
                    // Pending timed command: block Now / Delay / At time until Reset LED or apply time.
                    self.showToast(message: text,
                                   toastType: .disconnectionError,
                                   shouldHasSizeOfText: false,
                                   position: .bottom,
                                   completion: {})
                } else if isScheduleFeedback {
                    // ESL schedule feedback: green bottom toast (same style as `.internetInfo`).
                    self.showToast(message: text,
                                   toastType: .internetInfo,
                                   shouldHasSizeOfText: false,
                                   position: .bottom,
                                   completion: {})
                } else {
                    self.alertWithOKButton(title: "Basic State Response", message: text)
                }
                
            default:
                break
            }
        }).disposed(by: disposeBag)
    }
    
    private func reloadTable() {
        self.tagsTableView.reloadData()
        let showEmpty: Bool
        if viewModel.selectedTab == .oneToOne {
            showEmpty = viewModel.tagViewModels.isEmpty
        } else {
            showEmpty = false
        }
        self.noSynchronizedTagsStackView.isHidden = !showEmpty
        self.tagsTableView.isHidden = showEmpty
        // Keep LED / Display tappable on an empty selected group so the tap can show a toast.
        let enableGroupActions = viewModel.selectedTab == .group
        self.groupLedButton.isEnabled = enableGroupActions
        self.groupLedButton.imageView?.tintColor = enableGroupActions ? (viewModel.areGroupLedsOn ? UIColor.sil_regularBlue() : UIColor.black) : UIColor.gray
        self.groupDisplayImageButton.isEnabled = enableGroupActions
        self.groupDisplayImageButton.imageView?.tintColor = enableGroupActions ? UIColor.black : UIColor.gray
    }
    
    private func showProgressView(with title: String = "") {
        SVProgressHUD.show(withStatus: title)
    }
    
    private func hideProgressView() {
        SVProgressHUD.dismiss()
    }
    
    private func configureNavigationController() {
        self.navigationController?.tabBarController?.hideTabBarAndUpdateFrames()
        self.navigationController?.interactivePopGestureRecognizer?.delegate = self
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer.isEqual(self.navigationController?.interactivePopGestureRecognizer) {
            self.navigationController?.popViewController(animated: true)
            return true
        }
        
        return false
    }
    
    func cancelImageUploading() {
        progressPopupBgView.isHidden = true
        let success = viewModel.cancelImageUpload()
        if success {
            activityLogHelper.logImageUploadCancelled()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self.progressPopupBgView.isHidden = true
                SVProgressHUD.showError(withStatus: "Image Upload Canceled!")
            }
        }
    }
        
    @IBAction func cancelUploadAction(_ sender: Any) {
       
        let alertViewController = UIAlertController(title: "Alert", message: "Do you wish to cancel image uploading? ", preferredStyle: .alert)
        let actionYes = UIAlertAction(title: "Yes", style: .default, handler: { [weak self] alert in
            guard let self = self else { return }
            cancelImageUploading()
        })
        let actionNo = UIAlertAction(title: "No", style: .destructive, handler: { _ in })
        alertViewController.addAction(actionNo)
        alertViewController.addAction(actionYes)
        present(alertViewController, animated: true)
    }
        
    @IBAction func infoButtonWasTapped(_ sender: UIButton) {
        self.alertWithOKButton(title: "Group messages",
                               message: "Group commands use CLI -g addressing for the selected group. The Access Point acknowledges immediately; individual tag UI state may lag.")
    }
    
    @IBAction func ledButtonWasTapped(_ sender: Any) {
        guard !showNoTagInSelectedGroupToastIfNeeded() else { return }
        let nextState: SILESLLedState = !viewModel.areGroupLedsOn ? .on : .off
        SILESLCommandSchedulePicker.present(from: self, title: "Schedule LED \(nextState.rawValue)") { [weak self] schedule in
            guard let self = self else { return }
            let ledState = schedule.isCancelTimed ? SILESLLedState.off : nextState
            if self.viewModel.selectedTab == .group {
                self.viewModel.sendGroupLed(ledState: ledState,
                                            groupId: self.viewModel.selectedGroupId,
                                            index: 0,
                                            schedule: schedule)
            } else {
                self.viewModel.sendAllTagsLed(ledState: ledState, index: 0, schedule: schedule)
            }
        }
    }
    
    @IBAction func displayImageButtonWasTapped(_ sender: Any) {
        guard !showNoTagInSelectedGroupToastIfNeeded() else { return }
        // Group may contain multiple tags — never show / bind stored slot previews here.
        let displayImagePopup = SILESLDisplayImagePopup()
        let displayImageViewModel = SILESLDisplayImagePopupViewModel(maxImageIndex: 1,
                                                                     imageSlot0: nil,
                                                                     imageSlot1: nil,
                                                                     onCancel: { [weak self] in
            guard let self = self else { return }
            self.popover?.dismissPopover(animated: true)
        },
                                                                     onDisplayImage: { [weak self] imageIndex, schedule in
            guard let self = self else { return }
            // Dismiss first, then run the GATT command after the popover is gone (avoids crash).
            self.popover?.dismissPopover(animated: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self = self else { return }
                if self.viewModel.selectedTab == .group {
                    self.viewModel.displayImageForGroup(groupId: self.viewModel.selectedGroupId,
                                                        imageIndex: imageIndex,
                                                        displayIndex: 0,
                                                        schedule: schedule)
                } else {
                    self.viewModel.displayImageAllTags(imageIndex: imageIndex,
                                                       displayIndex: 0,
                                                       schedule: schedule)
                }
            }
        })
        displayImagePopup.viewModel = displayImageViewModel
        
        popover = WYPopoverController.sil_presentCenterPopover(withContentViewController: displayImagePopup,
                                                               presenting: self,
                                                               delegate: self,
                                                               animated: true)
    }
    
    /// Selected group with no members: toast and skip LED / Display.
    /// Returns true when the action was blocked.
    private func showNoTagInSelectedGroupToastIfNeeded() -> Bool {
        guard viewModel.selectedTab == .group else { return false }
        guard viewModel.members(of: viewModel.selectedGroupId).isEmpty else { return false }
        showToast(message: "No tag in this group",
                  toastType: .disconnectionError,
                  shouldHasSizeOfText: false,
                  position: .bottom,
                  completion: {})
        return true
    }
    
    private func showProvisioningProgressPopup() {
        let alertViewController = UIAlertController(title: "Provisioning", message: "Do you wish to configure connected ESL Tag? If no, it will disconnect.", preferredStyle: .alert)
        let actionYes = UIAlertAction(title: "Yes", style: .default, handler: { [weak self] alert in
            guard let self = self else { return }
            self.activityLogHelper.logProvisionPopupChoice(configure: true)
            self.showProgressView()
            self.viewModel.configureConnectedTag()
        })
        let actionNo = UIAlertAction(title: "No", style: .destructive, handler: { [weak self] alart in
            guard let self = self else { return }
            self.activityLogHelper.logProvisionPopupChoice(configure: false)
            self.showProgressView()
            self.viewModel.disconnectConnectedTag()
        })
        alertViewController.addAction(actionNo)
        alertViewController.addAction(actionYes)
        present(alertViewController, animated: true)
    }
    
    private func showImageUpdatePopup(for tag: SILESLTag) {
        let imageUpdatePopup = SILESLImageUpdatePopup()
        let imageUpdateViewModel = SILESLImageUpdatePopupViewModel(maxImageIndex: tag.maxImageIndex,
                                                                   imageSlot0: tag.knownImages[0],
                                                                   imageSlot1: tag.knownImages[1],
                                                                   onCancel: { [weak self] in
            guard let self = self else { return }
            self.popover?.dismissPopover(animated: true)
            self.viewModel.disconnectConnectedTag()
        },
                                                                   onImageUpdate: { [weak self] uploads, showImageAfterUpdate in
            guard let self = self else { return }
            self.popover?.dismissPopover(animated: true)
            self.viewModel.imageUpdateAtProvisioning(address: tag.eslId, uploads: uploads, showImageAfterUpdate: showImageAfterUpdate)
        })
        
        imageUpdatePopup.viewModel = imageUpdateViewModel
        imageUpdatePopup.documentPickerHost = self
        
        self.popover = WYPopoverController.sil_presentCenterPopover(withContentViewController: imageUpdatePopup,
                                                                    presenting: self,
                                                                    delegate: self,
                                                                    animated: true)
    }
        
    private func showInitializationErrorPopup(error: SILESLPeripheralDelegateError) {
        self.alertWithOKButton(title: "Error: \(error.localizedDescription)",
                               message: "This demo requires Bluetooth - NCP ESL Access Point sample app running on the kit. Please ensure it has been correctly flashed",
                               completion: { alertAction in
            self.backToHomeScreenActions()
        })
    }
    
    private func backToHomeScreenActions() {
        self.navigationController?.popToRootViewController(animated: true)
    }
    
    private func showMoveTagSheet(for tag: SILESLTag) {
        let sheet = UIAlertController(title: "Move Tag",
                                      message: "ESL ID \(tag.eslId.rawValue)",
                                      preferredStyle: .actionSheet)
        for group in viewModel.groupManager.groups where group.id != tag.groupId {
            sheet.addAction(UIAlertAction(title: group.name, style: .default, handler: { [weak self] _ in
                self?.viewModel.moveTag(tag, toGroupId: group.id)
            }))
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = tagsTableView
            popover.sourceRect = CGRect(x: tagsTableView.bounds.midX, y: tagsTableView.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }
    
    // MARK: - Table
    
    func numberOfSections(in tableView: UITableView) -> Int {
        if viewModel.selectedTab == .oneToOne {
            return viewModel.tagViewModels.count
        }
        return viewModel.groupManager.groups.count
    }
    
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if viewModel.selectedTab == .oneToOne {
            if viewModel.tagViewModels[section].isExpanded {
                return viewModel.tagViewModels[section].tagDetailViewModels.count + 1
            }
            return 1
        }
        
        // Row 0 is the group title; following rows are members.
        let group = viewModel.groupManager.groups[section]
        return 1 + viewModel.members(of: group.id).count
    }
    
    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        return SILTableViewWithShadowCells.tableView(tableView, viewForHeaderInSection: section, withHeight: 8.0)
    }
    
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if viewModel.selectedTab == .group {
            let group = viewModel.groupManager.groups[indexPath.section]
            let isSelectedGroup = group.id == viewModel.selectedGroupId
            let textColor = isSelectedGroup ? primaryTextColor : disabledTextColor
            
            if indexPath.row == 0 {
                let cell = tableView.dequeueReusableCell(withIdentifier: groupTitleCellReuseId, for: indexPath)
                configureGroupTitleCell(cell,
                                        group: group,
                                        isSelectedGroup: isSelectedGroup,
                                        textColor: textColor,
                                        section: indexPath.section)
                return cell
            }
            
            let members = viewModel.members(of: group.id)
            let tag = members[indexPath.row - 1]
            let cell = tableView.dequeueReusableCell(withIdentifier: groupMemberCellReuseId)
                ?? UITableViewCell(style: .subtitle, reuseIdentifier: groupMemberCellReuseId)
            configureGroupMemberCell(cell,
                                     tag: tag,
                                     textColor: textColor,
                                     infoTint: UIColor.appPrimaryBrand,
                                     indexPath: indexPath)
            return cell
        }
        
        var _cellViewModel: SILCellViewModel?
        
        if indexPath.row == 0 {
            _cellViewModel = viewModel.tagViewModels[indexPath.section] as SILCellViewModel
        } else {
            _cellViewModel = viewModel.tagViewModels[indexPath.section].tagDetailViewModels[indexPath.row - 1] as SILCellViewModel
        }
        
        guard let cellViewModel = _cellViewModel else { return UITableViewCell() }
        
        let cell = tableView.dequeueReusableCell(withIdentifier: cellViewModel.reusableIdentifier) as! SILCellView
        
        if indexPath.row == 0 {
            (cell as? SILESLDemoTagCell)?.hostingViewController = self
        }
        
        cell.setViewModel(cellViewModel)

        return cell as! UITableViewCell
    }
    
    private func configureGroupTitleCell(_ cell: UITableViewCell,
                                         group: SILESLDemoGroup,
                                         isSelectedGroup: Bool,
                                         textColor: UIColor,
                                         section: Int) {
        let count = viewModel.members(of: group.id).count
        cell.textLabel?.text = "\(group.name) (\(count))"
        cell.textLabel?.font = .boldSystemFont(ofSize: 15)
        cell.textLabel?.textColor = textColor
        cell.accessoryType = .none
        cell.accessoryView = nil
        cell.selectionStyle = .none
        cell.backgroundColor = .clear
        cell.contentView.backgroundColor = UIColor.sil_bgWhite()
        cell.preservesSuperviewLayoutMargins = false
        cell.contentView.preservesSuperviewLayoutMargins = false
        cell.layoutMargins = UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 88)
        
        let selectButton: UIButton
        if let existing = cell.contentView.viewWithTag(groupSelectButtonTag) as? UIButton {
            selectButton = existing
        } else {
            let button = UIButton(type: .system)
            button.tag = groupSelectButtonTag
            button.translatesAutoresizingMaskIntoConstraints = false
            button.titleLabel?.font = .systemFont(ofSize: 15, weight: .regular)
            button.backgroundColor = .clear
            cell.contentView.addSubview(button)
            NSLayoutConstraint.activate([
                button.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16),
                button.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor)
            ])
            button.addTarget(self, action: #selector(selectGroupFromTitle(_:)), for: .touchUpInside)
            selectButton = button
        }
        
        selectButton.isHidden = false
        if isSelectedGroup {
            selectButton.setTitle("Selected", for: .normal)
            selectButton.setTitleColor(disabledTextColor, for: .normal)
            selectButton.setTitleColor(disabledTextColor, for: .disabled)
            selectButton.isEnabled = false
        } else {
            selectButton.setTitle("Select", for: .normal)
            selectButton.setTitleColor(UIColor.appPrimaryBrand, for: .normal)
            selectButton.setTitleColor(UIColor.appPrimaryBrand, for: .highlighted)
            selectButton.isEnabled = true
        }
        selectButton.accessibilityValue = "\(section)"
    }
    
    @objc private func selectGroupFromTitle(_ sender: UIButton) {
        guard let value = sender.accessibilityValue,
              let section = Int(value),
              section >= 0,
              section < viewModel.groupManager.groups.count else { return }
        let group = viewModel.groupManager.groups[section]
        viewModel.selectGroup(id: group.id)
        activityLogHelper.logGroupSelected(groupId: group.id, groupName: group.name)
        applyTabVisibility()
        reloadTable()
    }
    
    /// Builds a member row with the info button inside the white contentView (not system accessory).
    private func configureGroupMemberCell(_ cell: UITableViewCell,
                                          tag: SILESLTag,
                                          textColor: UIColor,
                                          infoTint: UIColor,
                                          indexPath: IndexPath) {
        cell.accessoryType = .none
        cell.accessoryView = nil
        cell.selectionStyle = .default
        cell.backgroundColor = .clear
        cell.contentView.backgroundColor = UIColor.sil_bgWhite()
        // Reserve trailing space so labels stay on the white card with the info button.
        cell.preservesSuperviewLayoutMargins = false
        cell.contentView.preservesSuperviewLayoutMargins = false
        cell.layoutMargins = UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 44)
        cell.separatorInset = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 44)
        
        cell.textLabel?.text = tag.btAddress.address
        cell.textLabel?.font = UIFont(name: "Stolzl-Medium", size: 14) ?? .systemFont(ofSize: 14, weight: .medium)
        cell.textLabel?.textColor = textColor
        cell.detailTextLabel?.text = "ESL ID: \(tag.eslId.rawValue)"
        cell.detailTextLabel?.textColor = disabledTextColor
        
        let infoButton: UIButton
        if let existing = cell.contentView.viewWithTag(groupMemberInfoButtonTag) as? UIButton {
            infoButton = existing
        } else {
            let button = UIButton(type: .system)
            button.tag = groupMemberInfoButtonTag
            button.translatesAutoresizingMaskIntoConstraints = false
            button.setImage(UIImage(systemName: "info.circle"), for: .normal)
            button.backgroundColor = .clear
            cell.contentView.addSubview(button)
            NSLayoutConstraint.activate([
                button.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -12),
                button.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor),
                button.widthAnchor.constraint(equalToConstant: 28),
                button.heightAnchor.constraint(equalToConstant: 28)
            ])
            button.addTarget(self, action: #selector(groupMemberInfoTapped(_:)), for: .touchUpInside)
            infoButton = button
        }
        
        infoButton.tintColor = infoTint
        // Encode section/row so the tap handler can resolve the tag.
        infoButton.accessibilityValue = "\(indexPath.section):\(indexPath.row)"
    }
    
    @objc private func groupMemberInfoTapped(_ sender: UIButton) {
        guard let value = sender.accessibilityValue,
              let section = Int(value.split(separator: ":").first ?? ""),
              let row = Int(value.split(separator: ":").last ?? ""),
              row > 0,
              section < viewModel.groupManager.groups.count else { return }
        let group = viewModel.groupManager.groups[section]
        let members = viewModel.members(of: group.id)
        let memberIndex = row - 1
        guard memberIndex >= 0, memberIndex < members.count else { return }
        showMoveTagSheet(for: members[memberIndex])
    }
    
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if viewModel.selectedTab == .group {
            // Title row is not tappable; member row opens move sheet (same as info).
            guard indexPath.row > 0 else { return }
            let group = viewModel.groupManager.groups[indexPath.section]
            let tag = viewModel.members(of: group.id)[indexPath.row - 1]
            showMoveTagSheet(for: tag)
            return
        }
        
        if indexPath.row == 0 {
            let cellViewModel = viewModel.tagViewModels[indexPath.section]
            UIView.performWithoutAnimation {
                cellViewModel.isExpanded.toggle()
                UIView.performWithoutAnimation { [weak self] in
                    guard let self = self else { return }
                    self.tagsTableView.reloadSections(IndexSet(arrayLiteral: indexPath.section), with: .none)
                }
            }
        }
    }
    
    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        // One continuous shadowed card per section (Group header + tags), same as One to One.
        cell.backgroundColor = .clear
        cell.contentView.backgroundColor = UIColor.sil_bgWhite()
        cell.layer.shadowOpacity = 0
        cell.layer.shadowPath = nil
        SILTableViewWithShadowCells.tableView(tableView, willDisplay: cell, forRowAt: indexPath)
    }
    
    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
        return self.numberOfSections(in: tableView) - 1 == section ?
        SILTableViewWithShadowCells.tableView(tableView, viewForFooterInSection: section, withHeight: LastFooterHeight) :
        SILTableViewWithShadowCells.tableView(tableView, viewForFooterInSection: section, withHeight: 8.0)
    }
    
    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        return self.numberOfSections(in: tableView) - 1 == section ? LastFooterHeight : 8
    }
    
    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        return section > 0 ? 12.0 : 8.0
    }
    
    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        if viewModel.selectedTab == .group {
            return indexPath.row == 0 ? 44 : 56
        }
        if indexPath.row == 0 {
            return 121.0
        }
        return UITableView.automaticDimension
    }
    
    func popoverControllerDidDismissPopover(_ popoverController: WYPopoverController!) {
        popover = nil
    }
}

