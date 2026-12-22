//
//  SILSmartLockViewController.swift
//  BlueGecko
//
//  Created by SovanDas Maity on 26/06/25.
//  Copyright © 2025 SiliconLabs. All rights reserved.
//

import UIKit
import SVProgressHUD
import Foundation
import AWSCore
import AWSIoT

class SILSmartLockViewController: UIViewController, SILThunderboardConnectedDeviceBar, ConnectedDeviceDelegate , SILSmartLockAWSViewModelProtocol, SILSmartLockSubscribeViewModelProtocol, UINavigationBarDelegate {
    
    @IBOutlet weak var lockStatusLabel: UILabel!
    @IBOutlet weak var lockStatusImage: UIImageView!
    @IBOutlet weak var toggleSegmentView: UISegmentedControl!
    @IBOutlet weak var controllView: UIView!
    @IBOutlet weak var lockButton: UIButton!
    @IBOutlet weak var unLockButton: UIButton!
    @IBOutlet weak var awsCustomButton: UIButton!
    
    @IBOutlet weak var awsConfigureView: UIView!
    @IBOutlet weak var awsCustomCommandBgView: UIView!
    @IBOutlet weak var awsCustomCommandTextFieldView: UIView!
    @IBOutlet weak var awsCustomCommandTextField: UITextField!
    
    @IBOutlet weak var awsCertificateTFBGView: UIView!
    @IBOutlet weak var awsCertificateFileTextField: UITextField!
    
    @IBOutlet weak var awsCertificatePasswordTFBGView: UIView!
    @IBOutlet weak var awsCertificatePasswordTextField: UITextField!
    
    @IBOutlet weak var subContainerView: UIView!
    @IBOutlet weak var pubTextField: UITextField!
    
    @IBOutlet weak var pubContainerView: UIView!
    @IBOutlet weak var subTextField: UITextField!
    
    @IBOutlet weak var controlViewConstraint: NSLayoutConstraint?
    @IBOutlet weak var awsEndPointBGTextView: UIView!
    @IBOutlet weak var awsEndPointTextView: UITextView!
    
    @IBOutlet weak var notConfiguredWarningView: UIView!
    
    @IBOutlet weak var passwordEyeButton: UIButton!
    @IBOutlet weak var cancelButton: UIButton!
    @IBOutlet weak var connectButton: UIButton!
    var connectionType: SILSmartLockConnectionOption?
    var connectedPeripheral: CBPeripheral?
    
    private var smartLockViewModel: SILSmartLockViewModel?
    private var smartLockDisposeBag = SILObservableTokenBag()
    
    var SILSmartLockAWSViewModelObj: SILSmartLockAWSViewModel?
    var SILSmartLockSubscribeViewModelObj: SILSmartLockSubscribeViewModel?
    var activityLogHelper: SILSmartLockActivityLogHelper?
    var connectedDeviceName: String?
    private var didTearDown = false
    
    var smartLockConstants = SmartLockConstants()
    var connectedDeviceView: ConnectedDeviceBarView?
    var connectedDeviceBarHeight: CGFloat = 0.0
    var isAWSConnected = false
    var timer: Timer?
    private var bleSetupTimeoutTimer: Timer?
    
    var isValidTopic: Bool = false
    var onlineStatus: Bool = false
    var offlineAlertStatus: Bool = false
    var onlineAlertStatus: Bool = false
    var getPublishData: Bool = false
    var getSubscribeData: Bool = false
    private var isAwaitingMQTTPublishResponse = false
    private var isAwaitingQueryResponse = false
    
    var selectedCtrPath: String? = ""
    var selectedCtrPassword = ""
    var selectedEndPoint: String = ""
    var isPassSecureText: Bool = false
    private var didPerformInitialSegmentSetup = false
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        // Add back button title
        setLeftAlignedTitle("Smart Lock")
        
        pubTextField.delegate = self
        subTextField.delegate = self
        awsConfigureView.isHidden = true
        awsCustomButton.isEnabled = false
        awsCustomCommandBgView.isHidden = true
        isPassSecureText = false
        setupInitialView()
        setupActivityLogBarButtonItems()
        
        if activityLogHelper == nil {
            let helper = SILSmartLockActivityLogHelper()
            helper.startSession()
            helper.logDemoStarted(deviceName: connectedDeviceName ?? connectedPeripheral?.name ?? "Device")
            activityLogHelper = helper
        } else {
            activityLogHelper?.logSmartLockDemoReady()
        }
        injectActivityLogHelper()
        
        NotificationCenter.default.addObserver(self, selector: #selector(self.networkStatusChanged(_:)), name: Notification.Name(rawValue: ReachabilityStatusChangedNotification), object: nil)
        Reachability().monitorReachabilityChanges()
        onlineStatus = false
        getPublishData = false
        
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillShow(_:)), name: UIResponder.keyboardWillShowNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillHide(_:)), name: UIResponder.keyboardWillHideNotification, object: nil)
        
        if smartLockViewModel == nil, let peripheral = self.connectedPeripheral {
            smartLockViewModel = SILSmartLockViewModel(connectedPeripheral: peripheral, name: "")
            smartLockViewModel?.activityLogHelper = activityLogHelper
            subscribeToViewModel()
            smartLockViewModel?.viewDidLoad()
        }
    }
    
    private func setupActivityLogBarButtonItems() {
        let configImage = UIImage(named: "Group-3")
        let configButton = UIBarButtonItem(image: configImage, style: .plain, target: self, action: #selector(configButtonTapped))
        let activityLogButton = UIBarButtonItem(image: UIImage(named: "logsIcon"),
                                                style: .plain,
                                                target: self,
                                                action: #selector(activityLogBarButtonTapped(_:)))
        navigationItem.rightBarButtonItems = [configButton, activityLogButton]
    }

    @objc private func activityLogBarButtonTapped(_ sender: UIBarButtonItem) {
        openActivityLog()
    }

    private func openActivityLog() {
        let logViewController = SILDemoActivityLogViewController(source: .currentSession)
        navigationController?.pushViewController(logViewController, animated: true)
    }

    private func injectActivityLogHelper() {
        smartLockViewModel?.activityLogHelper = activityLogHelper
        SILSmartLockAWSViewModelObj?.activityLogHelper = activityLogHelper
        SILSmartLockSubscribeViewModelObj?.activityLogHelper = activityLogHelper
    }

    private func tearDownSession(reason: String, logStopped: Bool) {
        guard !didTearDown else { return }
        didTearDown = true
        if logStopped {
            activityLogHelper?.logSessionDisconnected()
            activityLogHelper?.logDemoStopped(deviceName: connectedDeviceName ?? connectedPeripheral?.name ?? "Device")
        }
        activityLogHelper?.endSession(reason: reason)
        activityLogHelper = nil
        smartLockViewModel?.activityLogHelper = nil
        SILSmartLockAWSViewModelObj?.activityLogHelper = nil
        SILSmartLockSubscribeViewModelObj?.activityLogHelper = nil
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        addLineBelowNavigationBar(color: .white)
        if !didPerformInitialSegmentSetup {
            didPerformInitialSegmentSetup = true
            // Always open on Control via BLE; user can switch to AWS manually.
            toggleSegmentView.selectedSegmentIndex = 0
            setupBleView()
        } else if toggleSegmentView.selectedSegmentIndex == 1 {
            setupAwsView()
        }
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        self.tabBarController?.tabBar.isHidden = true
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent || isBeingDismissed {
            cancelBLESetupTimeout()
            SVProgressHUD.dismiss()
            self.awsCertificateFileTextField.text = ""
            NotificationCenter.default.removeObserver(self)
            if self.isAWSConnected {
                unsubscribeTopic()
                self.SILSmartLockAWSViewModelObj?.handleDisconnect()
                self.isAWSConnected = false
            }
            tearDownSession(reason: "user_exit", logStopped: true)
        }
    }
    
    // MARK: Private func
    
    @objc private func configButtonTapped() {
        if !isAWSConnected{
            activityLogHelper?.logAWSConfigOpened()
            configureAwsView()
        } else {
            reConfigureToAWSalert()
        }
    }
    
    func reConfigureToAWSalert() {
        let alert = UIAlertController(title: "Alert!", message: SmartLockConstants.alreayConfigured, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "OK", style: .default, handler: { _ in
            self.activityLogHelper?.logAWSReconfigureRequested()
            self.unsubscribeTopic()
            self.SILSmartLockAWSViewModelObj?.handleDisconnect()
            self.isAWSConnected = false
            
            self.configureAwsView()
        }))
        self.present(alert, animated: true, completion: nil)
    }
    
    private func setupInitialView() {
        
        subContainerView.layer.borderColor = UIColor.lightGray.cgColor
        subContainerView.layer.borderWidth = 1
        
        pubContainerView.layer.borderColor = UIColor.lightGray.cgColor
        pubContainerView.layer.borderWidth = 1
        
        awsCertificateTFBGView.layer.borderColor = UIColor.lightGray.cgColor
        awsCertificateTFBGView.layer.borderWidth = 1
        
        awsCertificatePasswordTFBGView.layer.borderColor = UIColor.lightGray.cgColor
        awsCertificatePasswordTFBGView.layer.borderWidth = 1
        
        awsEndPointBGTextView.layer.borderColor = UIColor.lightGray.cgColor
        awsEndPointBGTextView.layer.borderWidth = 1
        
        awsCustomCommandTextFieldView.layer.borderColor = UIColor.lightGray.cgColor
        awsCustomCommandTextFieldView.layer.borderWidth = 1
        
        awsCustomButton.isEnabled = false
        awsCustomCommandTextField.text = ""
        styleButtons()
        updateAwsCustomButtonAppearance()
        addDoneButtonOnKeyboard()
        self.controlViewConstraint?.constant = 84
        
        notConfiguredWarningView.isHidden = true
        
        setupCancelConnectButtonsAppearance()
        restoreAWSTopicsIfNeeded()
    }
    
    private func restoreAWSTopicsIfNeeded() {
        if let subTopic = AWStopicUserDefault.string(forKey: subcribe_topic_name), !subTopic.isEmpty {
            subTextField.text = subTopic
        }
        if let pubTopic = AWStopicUserDefault.string(forKey: publish_topic_name), !pubTopic.isEmpty {
            pubTextField.text = pubTopic
        }
    }
    
    private func persistAWSTopics() {
        if let subTopic = subTextField.text, !subTopic.isEmpty {
            AWStopicUserDefault.set(subTopic, forKey: subcribe_topic_name)
        }
        if let pubTopic = pubTextField.text, !pubTopic.isEmpty {
            AWStopicUserDefault.set(pubTopic, forKey: publish_topic_name)
        }
    }
    
    private func awsPublishTopic() -> String? {
        let fieldTopic = pubTextField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !fieldTopic.isEmpty {
            return fieldTopic
        }
        return AWStopicUserDefault.string(forKey: publish_topic_name)
    }
    
    private func awsSubscribeTopic() -> String? {
        let fieldTopic = subTextField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !fieldTopic.isEmpty {
            return fieldTopic
        }
        return AWStopicUserDefault.string(forKey: subcribe_topic_name)
    }
    
    private func publishAWSLockCommand(isLock: Bool) {
        guard let pubTopic = awsPublishTopic(), !pubTopic.isEmpty else {
            alertWithOKButton(title: "Alert!", message: SmartLockConstants.pubSubEmptyWarning, completion: { _ in })
            return
        }
        SILSmartLockAWSViewModelObj?.invalidateNetworkSlowTimer()
        isAwaitingQueryResponse = false
        isAwaitingMQTTPublishResponse = true
        SVProgressHUD.show(withStatus: SmartLockConstants.loadingData)
        if isLock {
            SILSmartLockAWSViewModelObj?.lockDevice(pubTopic: pubTopic)
        } else {
            SILSmartLockAWSViewModelObj?.unlockDevice(pubTopic: pubTopic)
        }
        completeMQTTPublishOptimistically()
    }

    private func completeMQTTPublishOptimistically() {
        isAwaitingMQTTPublishResponse = false
        SVProgressHUD.dismiss()
        DispatchQueue.main.async {
            self.showToast(message: SmartLockConstants.msgPublished,
                           toastType: .info,
                           shouldHasSizeOfText: false,
                           position: .bottom) { }
        }
    }
    
    private func setupCancelConnectButtonsAppearance() {
        cancelButton?.layer.cornerRadius = 10
        cancelButton?.layer.borderWidth = 2
        cancelButton?.layer.borderColor = UIColor.sil_siliconLabsRed().cgColor
        cancelButton?.layer.masksToBounds = true
        
        connectButton?.layer.cornerRadius = 10
        connectButton?.layer.masksToBounds = true
    }
    
    private func resizedImage(named name: String, size: CGSize) -> UIImage? {
        guard let image = UIImage(named: name) else { return nil }
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private func styleButtons() {
        let redColor = UIColor.appPrimaryBrand
        let iconSize = CGSize(width: 20, height: 20)

        var lockConfig = UIButton.Configuration.plain()
        lockConfig.title = "Lock"
        lockConfig.image = resizedImage(named: "icon_buttonlockOff", size: iconSize)
        lockConfig.imagePlacement = .leading
        lockConfig.imagePadding = 6
        lockConfig.baseForegroundColor = redColor
        lockConfig.background.backgroundColor = .white
        lockConfig.background.strokeColor = redColor
        lockConfig.background.strokeWidth = 1.5
        lockConfig.background.cornerRadius = 8
        lockButton.configuration = lockConfig

        var unlockConfig = UIButton.Configuration.plain()
        unlockConfig.title = "Unlock"
        unlockConfig.image = resizedImage(named: "icon_buttonlockOn", size: iconSize)
        unlockConfig.imagePlacement = .leading
        unlockConfig.imagePadding = 6
        unlockConfig.baseForegroundColor = redColor
        unlockConfig.background.backgroundColor = .white
        unlockConfig.background.strokeColor = redColor
        unlockConfig.background.strokeWidth = 1.5
        unlockConfig.background.cornerRadius = 8
        unLockButton.configuration = unlockConfig
    }

    private func setupBleView() {
        self.lockStatusLabel.text = SmartLockConstants.bleStatus;
        connectionType = .ble
        
        UIView.animate(withDuration: 0.3) {
            self.controlViewConstraint?.constant = 84
            self.awsConfigureView.isHidden = true
            self.awsCustomCommandBgView.isHidden = true
            //self.view.layoutIfNeeded()
        }
        
        if (self.connectedPeripheral != nil && self.connectedPeripheral!.state == .connected) {
            SVProgressHUD.show(withStatus: "Setting up Smart Lock")
            startBLESetupTimeout()
            self.smartLockViewModel?.queryCurrentStatus()
            print("Connected Peripheral == \(String(describing: self.connectedPeripheral))")
        } else if (self.connectedPeripheral == nil) {
            print(" Device is not avilable yet, please find the device")
            cancelBLESetupTimeout()
            displayBluetoothDisabledAlert()
        }
    }

    private func startBLESetupTimeout() {
        cancelBLESetupTimeout()
        bleSetupTimeoutTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: false) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.bleSetupTimeoutTimer = nil
                SVProgressHUD.dismiss()
                self.showToast(
                    message: SmartLockConstants.bleSetupTimeoutText,
                    toastType: .disconnectionError,
                    shouldHasSizeOfText: false,
                    position: .bottom
                ) { }
                self.alertWithOKButton(
                    title: "Alert!",
                    message: SmartLockConstants.bleSetupTimeoutText,
                    completion: { _ in }
                )
            }
        }
    }

    private func cancelBLESetupTimeout() {
        bleSetupTimeoutTimer?.invalidate()
        bleSetupTimeoutTimer = nil
    }
    
    private func setupAwsView() {
        cancelBLESetupTimeout()
        SVProgressHUD.dismiss()
        self.lockStatusLabel.text = SmartLockConstants.awsStatus;
        connectionType = .wifi
        
        UIView.animate(withDuration: 0.3) {
            self.controlViewConstraint?.constant = 180
            self.awsCustomCommandBgView.isHidden = false
        }
        awsCertificateFileTextField.text = ""
        
    }
    
    private func configureAwsView() {
        self.lockStatusLabel.text = SmartLockConstants.awsStatus;
        connectionType = .wifi
        
        UIView.animate(withDuration: 0.3) {
            self.controlViewConstraint?.constant = 180
            self.awsCustomCommandBgView.isHidden = false
            self.awsConfigureView.isHidden = false
        }
        
        if !isAWSConnected {
            SILSmartLockAWSViewModelObj = SILSmartLockAWSViewModel(SILSmartLockAWSViewModelDelegate: self)
            SILSmartLockSubscribeViewModelObj = SILSmartLockSubscribeViewModel(SILSmartLockSubscribeViewModelDelegate: self)
            injectActivityLogHelper()
            showConnectView(isHidden: false)
            awsCertificateFileTextField.text = ""
        } else {
            showConnectView(isHidden: true)
        }
    }
    
    private func subscribeToViewModel() {
        let smartLockPeripheralStateSubscription = smartLockViewModel?.smartLockPeripheralState.observe({ state in
            switch state {
            case .unknown:
                self.cancelBLESetupTimeout()
                SVProgressHUD.dismiss()
            case .initiated:
                self.cancelBLESetupTimeout()
                SVProgressHUD.dismiss()
                self.activityLogHelper?.logBLESetupInitiated()
            case .failure(let reason):
                self.cancelBLESetupTimeout()
                self.activityLogHelper?.logBLESetupFailed(reason: reason)
                if reason == "Bluetooth disabled" {
                    self.displayBluetoothDisabledAlert()
                } else if reason == "Smart Lock characteristic not ready" {
                    // Stay on screen; user can retry after discovery finishes.
                    SVProgressHUD.dismiss()
                    DispatchQueue.main.async {
                        self.showToast(
                            message: SmartLockConstants.bleSetupTimeoutText,
                            toastType: .disconnectionError,
                            shouldHasSizeOfText: false,
                            position: .bottom
                        ) { }
                    }
                } else {
                    SVProgressHUD.showError(withStatus: "Error: \(reason)")
                    DispatchQueue.main.async {
                        self.navigationController?.popViewController(animated: true)
                    }
                }
            }
        })
        smartLockDisposeBag.add(token: smartLockPeripheralStateSubscription!)
        
        let smartLockStateSubscription = smartLockViewModel?.smartLockOnOffState.observe({ smartLockState in
            DispatchQueue.main.async {
                self.cancelBLESetupTimeout()
                SVProgressHUD.dismiss()
                switch smartLockState{
                case .lock:
                    self.setLockOverBLE()
                case .unlock:
                    self.setUnlockOverBLE()
                case .unknown:
                    print("Intial state is unknown")
                }
            }
        })
        smartLockDisposeBag.add(token: smartLockStateSubscription!)
    }
    
    @objc func displayBluetoothDisabledAlert() {
        debugPrint("Did disconnect peripheral")
        let bluetoothDisabledAlert = SILBluetoothDisabledAlert.smartLock
        self.alertWithOKButton(title: bluetoothDisabledAlert.title, message: bluetoothDisabledAlert.message) { _ in
            self.navigationController?.popViewController(animated: true)
        }
    }
    
    private func awsGetQueryStatus() {
        SILSmartLockAWSViewModelObj?.invalidateNetworkSlowTimer()
        isAwaitingMQTTPublishResponse = false
        isAwaitingQueryResponse = true
        SVProgressHUD.show(withStatus: SmartLockConstants.loadingAwsCurrentStatus)
        if let pubTopic = awsPublishTopic() {
            SILSmartLockAWSViewModelObj?.getQueryStatus(pubTopic: pubTopic, onNetworkSlow: { [weak self] in
                guard let self, self.isAwaitingQueryResponse else { return }
                self.isAwaitingQueryResponse = false
                SVProgressHUD.dismiss()
                if !self.getSubscribeData {
                    self.dismissLoaderWithPopup()
                }
            })
        }
    }
    
    private func sendCustomMessageToAWS() {
        guard let text = awsCustomCommandTextField.text, !text.isEmpty else {
            self.alertWithOKButton(title: "Alert!", message: SmartLockConstants.shouldNotEmpty, completion: { _ in })
            return
        }
        
        let customMessage = awsCustomCommandTextField.text ?? ""
        
        if let pubTopic = awsPublishTopic(), !pubTopic.isEmpty {
            SILSmartLockAWSViewModelObj?.invalidateNetworkSlowTimer()
            isAwaitingQueryResponse = false
            isAwaitingMQTTPublishResponse = true
            SVProgressHUD.show(withStatus: SmartLockConstants.loadingData)
            SILSmartLockAWSViewModelObj?.sendCustomMessage(pubTopic: pubTopic, message: customMessage)
            completeMQTTPublishOptimistically()
        } else {
            SVProgressHUD.dismiss()
            alertWithOKButton(title: "Alert!", message: SmartLockConstants.pubSubEmptyWarning, completion: { _ in })
        }
    }
    
    // MARK: IBActions
    
    @IBAction func toggleSegmentViewAction(_ sender: Any) {
        
        guard let segment = sender as? UISegmentedControl else { return }
        switch segment.selectedSegmentIndex {
        case 0:
            activityLogHelper?.logModeSwitched(mode: "BLE")
            setupBleView()
            notConfiguredWarningView.isHidden = true
        case 1:
            activityLogHelper?.logModeSwitched(mode: "AWS")
            notConfiguredWarningView.isHidden = isAWSConnected
            setupAwsView()
        default:
            return
        }
    }
    
    @IBAction func connectBtn(_ sender: UIButton) {
        let certificateFileName = awsCertificateFileTextField.text ?? "Not selected"
        let subscribeTopic = subTextField.text ?? ""
        let publishTopic = pubTextField.text ?? ""
        let endpoint = awsEndPointTextView.text ?? ""
        let passwordProvided = !(awsCertificatePasswordTextField.text ?? "").isEmpty
        let connectionConfiguration = SILSmartLockActivityLogHelper.ConnectionConfiguration(
            certificateFileName: certificateFileName,
            endpoint: endpoint,
            subscribeTopic: subscribeTopic,
            publishTopic: publishTopic,
            passwordProvided: passwordProvided
        )

        guard awsCertificateFileTextField.isValid(with: awsCertificateFileTextField.text ?? ""),
              awsCertificatePasswordTextField.isValid(with: awsCertificatePasswordTextField.text ?? ""),
              pubTextField.isValid(with: pubTextField.text ?? ""),
              subTextField.isValid(with: subTextField.text ?? ""),
              awsEndPointTextView.isValid(with: awsEndPointTextView.text ?? "")
        else {
            activityLogHelper?.rememberConnectionConfiguration(connectionConfiguration)
            activityLogHelper?.logConfigurationInvalid(reason: SmartLockConstants.allFieldsRequired)
            self.alertWithOKButton(title: "Alert!", message: SmartLockConstants.allFieldsRequired, completion: { _ in })
            return
        }
        
        guard awsEndPointTextView.isValidAWSEndpoint(endpoint) else {
            activityLogHelper?.rememberConnectionConfiguration(connectionConfiguration)
            activityLogHelper?.logEndpointValidationFailed(endpoint: endpoint)
            self.alertWithOKButton(title: "Alert!", message: SmartLockConstants.endPointValidationError, completion: { _ in })
            return
        }
        
        
        selectedCtrPassword = awsCertificatePasswordTextField.text ?? ""
        selectedEndPoint = endpoint
        
        isValidTopic = true
        
        if onlineStatus {
            activityLogHelper?.logConnectRequested(configuration: connectionConfiguration)
            self.getPublishData = false
            SVProgressHUD.show(withStatus: "Connecting...")
            
            print("Certificate path:= \(selectedCtrPath)")
            print("Certificate password:= \(selectedCtrPassword)")
            print("SelectedEndPoint:= \(selectedEndPoint)")
            
            SILSmartLockAWSViewModelObj?.connectViaCert(ctrPath: selectedCtrPath, password: selectedCtrPassword, awsEndpoint: selectedEndPoint)
            persistAWSTopics()
        }else{
            activityLogHelper?.rememberConnectionConfiguration(connectionConfiguration)
            activityLogHelper?.logAWSConnectionFailed(reason: "Internet connection is not available")
            DispatchQueue.main.async {
                self.showToast(message: SmartLockConstants.internetNotAvailable, toastType: .disconnectionError, shouldHasSizeOfText: false, position: .bottom) { }
            }
        }
    }
    
    @IBAction func cancelBtn(_ sender: UIButton) {
        activityLogHelper?.logAWSConfigCancelled()
        showConnectView(isHidden: true)
    }
    
    @IBAction func lockButtonTapped(_ sender: Any) {
        
        switch connectionType {
        case .ble:
            smartLockViewModel?.changeOffSmartLockState()
        case .wifi:
            if !isAWSConnected {
                self.alertWithOKButton(title: "Alert!", message: SmartLockConstants.configureWarning, completion: { _ in })
            } else {
                publishAWSLockCommand(isLock: true)
            }
        default:
            break
        }
    }
    
    @IBAction func unlockButtonTapped(_ sender: Any) {
        switch connectionType {
        case .ble:
            smartLockViewModel?.changeOnSmartLockState()
        case .wifi:
            
            if !isAWSConnected {
                self.alertWithOKButton(title: "Alert!", message: SmartLockConstants.configureWarning, completion: { _ in })
            } else {
                publishAWSLockCommand(isLock: false)
            }
            
        default:
            break
        }
    }
    
    @IBAction func awsCustomButtonAction(_ sender: Any) {
        self.view.endEditing(true)
        if !isAWSConnected {
            awsCustomCommandTextField.text = ""
            self.alertWithOKButton(title: "Alert!", message: SmartLockConstants.configureWarning, completion: { _ in })
        } else {
            sendCustomMessageToAWS()
        }
    }
    
    @IBAction func secureTextBtn(_ sender: Any){
        
        if (isPassSecureText){
            awsCertificatePasswordTextField.isSecureTextEntry = true
            passwordEyeButton.clipsToBounds = true
            passwordEyeButton.contentMode = .scaleAspectFill
            passwordEyeButton.setBackgroundImage(UIImage(named: "eye_hide"), for: .normal)
            isPassSecureText = false
        } else {
            awsCertificatePasswordTextField.isSecureTextEntry = false
            passwordEyeButton.clipsToBounds = true
            passwordEyeButton.contentMode = .scaleAspectFill
            passwordEyeButton.setBackgroundImage(UIImage(named: "eye_view"), for: .normal)
            isPassSecureText = true
        }
    }
    
    private func setLockOverBLE() {
        
        switch connectionType {
        case .ble:
            self.lockStatusLabel.text = SmartLockConstants.blelockedStatus;
            self.lockStatusImage.image = UIImage(named: SmartLockConstants.lockImage)
        case .wifi:
            print("Aws flow")
        default:
            break
        }
    }
    
    private func setUnlockOverBLE() {
        
        switch connectionType {
        case .ble:
            self.lockStatusLabel.text = SmartLockConstants.bleUnlockedStatus;
            self.lockStatusImage.image = UIImage(named: SmartLockConstants.unlockImage)
        case .wifi:
            print("Aws flow")
        default:
            break
        }
    }
    
    private func dismissLoader() {
        SVProgressHUD.dismiss()
        DispatchQueue.main.async {
            self.showToast(message: SmartLockConstants.unkownErrorText, toastType: .disconnectionError, shouldHasSizeOfText: false, position: .bottom) { }
        }
    }
    
    private func dismissLoaderWithPopup() {
        SVProgressHUD.dismiss()
        activityLogHelper?.logNetworkSlow()
        DispatchQueue.main.async {
            self.showToast(message: SmartLockConstants.internetSlowText, toastType: .disconnectionError, shouldHasSizeOfText: false, position: .bottom) { }
            self.alertWithOKButton(title: "Alert!", message: SmartLockConstants.internetSlowText, completion: { _ in })
        }
    }
    
    private func setLockOff() {
        switch connectionType {
        case .ble:
            self.lockStatusLabel.text = SmartLockConstants.blelockedStatus;
            self.lockStatusImage.image = UIImage(named: SmartLockConstants.lockImage)
        case .wifi:
            if self.isAWSConnected {
                self.lockStatusLabel.text = SmartLockConstants.awslockedStatus;
                self.lockStatusImage.image = UIImage(named: SmartLockConstants.lockImage)
            }
        default:
            break
        }
    }
    
    private func setLockOn() {
        switch connectionType {
        case .ble:
            self.lockStatusLabel.text = SmartLockConstants.bleUnlockedStatus;
            self.lockStatusImage.image = UIImage(named: SmartLockConstants.unlockImage)
        case .wifi:
            if self.isAWSConnected {
                self.lockStatusLabel.text = SmartLockConstants.awsUnlockedStatus;
                self.lockStatusImage.image = UIImage(named: SmartLockConstants.unlockImage)
            }
        default:
            break
        }
    }
    
    private func unsubscribeTopic() {
        if let subTopicStr = subTextField.text {
            activityLogHelper?.logUnsubscribe(topic: subTopicStr)
            let iotDataManager = AWSIoTDataManager(forKey: AWS_IOT_DATA_MANAGER_KEY)
            iotDataManager.unsubscribeTopic(subTopicStr)
        }
    }
    
    private func showConnectView(isHidden: Bool) {
        self.view.endEditing(true)
        UIView.transition(with: self.awsConfigureView, duration: 0.4,
                          options: .transitionCrossDissolve,
                          animations: {
            self.awsConfigureView.isHidden = isHidden
        })
    }
    
    func updateAwsCustomButtonAppearance() {
        var config = UIButton.Configuration.plain()
        config.title = "Send"
        config.background.cornerRadius = 5
        config.background.strokeWidth = 1.5
        if awsCustomButton.isEnabled {
            config.baseForegroundColor = UIColor.appPrimaryBrand
            config.background.backgroundColor = .white
            config.background.strokeColor = UIColor.appPrimaryBrand
        } else {
            config.baseForegroundColor = UIColor.appSilverChalice
            config.background.backgroundColor = .white
            config.background.strokeColor = UIColor.appSilverChalice
        }
        awsCustomButton.configuration = config
    }
    
    // MARK: - SILSmartLockAWSViewModelProtocol
    func notifySmartLockConnectionStatus(isConeected: Bool, status: AWSIoTMQTTStatus, msg: String) {
        
        SVProgressHUD.dismiss()
        
        if isConeected {
            self.isAWSConnected = true
            notConfiguredWarningView.isHidden = true
            self.getPublishData = false
            
            DispatchQueue.main.async {
                self.showToast(message: SmartLockConstants.connectedToAWS, toastType: .internetInfo, shouldHasSizeOfText: false, position: .bottom) { }
            }
           
            if let subTopicStr = awsSubscribeTopic() {
                SILSmartLockSubscribeViewModelObj?.subscribeOverTopic(topicId: subTopicStr)
                awsGetQueryStatus()
            }

            DispatchQueue.main.async {
                //self.subValueTextView.text = "\(stringValue)"
                self.awsConfigureView.isHidden =  true
            }
        }else {
            self.isAWSConnected = false
            notConfiguredWarningView.isHidden = false
            self.getPublishData = false
            
            self.awsCertificateFileTextField.text = ""
            unsubscribeTopic()
            self.SILSmartLockAWSViewModelObj?.handleDisconnect()
            DispatchQueue.main.async {
                self.showToast(message: msg, toastType: .disconnectionError, shouldHasSizeOfText: false, position: .bottom) { }
                if self.toggleSegmentView.selectedSegmentIndex == 1 {
                    self.showConnectView(isHidden: false)
                }
                self.isAWSConnected = false
            }
        }
    }
    
    private func normalizedSubscribePayload(_ data: String?) -> String {
        (data ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    private func isUnlockedStateMessage(_ message: String) -> Bool {
        if message == SmartLockConstants.unlockFromMQTT
            || message == SmartLockConstants.unlockFromMQTTUpper
            || message == SmartLockConstants.unlockFromButton {
            return true
        }
        let lower = message.lowercased()
        return lower.contains("unlocked") || lower.contains("unlock from")
    }
    
    private func isLockedStateMessage(_ message: String) -> Bool {
        if message == SmartLockConstants.lockFromMQTT
            || message == SmartLockConstants.lockFromMQTTUpper
            || message == SmartLockConstants.lockFromButton {
            return true
        }
        let lower = message.lowercased()
        return lower.contains("locked") && !lower.contains("unlocked")
    }
    
    // MARK: - SILSmartLockSubscribeViewModelProtocol
    func notifySmartLockSubscribeData(subscribeData: String?) {
        SILSmartLockAWSViewModelObj?.invalidateNetworkSlowTimer()
        let wasAwaitingQuery = isAwaitingQueryResponse
        isAwaitingMQTTPublishResponse = false
        isAwaitingQueryResponse = false
        SVProgressHUD.dismiss()
        DispatchQueue.main.async {
            self.notConfiguredWarningView.isHidden = true
        }
        
        print("subscribeData == \(String(describing: subscribeData))")
        
        if connectionType == .ble {
        } else if connectionType == .wifi {
            DispatchQueue.main.async {
                self.toggleSegmentView.selectedSegmentIndex = 1
            }
            let subData = normalizedSubscribePayload(subscribeData)
            guard !subData.isEmpty else { return }
            
            getSubscribeData = true
            if isUnlockedStateMessage(subData) {
                self.getPublishData = true
                if subData == SmartLockConstants.unlockFromButton {
                    self.activityLogHelper?.logLockStateFromButton(message: subData)
                } else {
                    self.activityLogHelper?.logLockStateFromMQTT(message: subData)
                }
                DispatchQueue.main.async {
                    if wasAwaitingQuery && subData == SmartLockConstants.unlockFromMQTT {
                        self.showToast(message: SmartLockConstants.msgSubscribed, toastType: .info, shouldHasSizeOfText: false, position: .bottom) { }
                    }
                    self.setLockOn()
                }
            } else if isLockedStateMessage(subData) {
                self.getPublishData = true
                if subData == SmartLockConstants.lockFromButton {
                    self.activityLogHelper?.logLockStateFromButton(message: subData)
                } else {
                    self.activityLogHelper?.logLockStateFromMQTT(message: subData)
                }
                DispatchQueue.main.async {
                    if wasAwaitingQuery && subData == SmartLockConstants.lockFromMQTT {
                        self.showToast(message: SmartLockConstants.msgSubscribed, toastType: .info, shouldHasSizeOfText: false, position: .bottom) { }
                    }
                    self.setLockOff()
                }
            }
        }
    }
    
    // MARK: - Network Reachability
    func monitorReachabilityChanges() {
        let host = "google.com"
        var context = SCNetworkReachabilityContext(version: 0, info: nil, retain: nil, release: nil, copyDescription: nil)
        let reachability = SCNetworkReachabilityCreateWithName(nil, host)!
        
        SCNetworkReachabilitySetCallback(reachability, { (_, flags, _) in
            let status = ReachabilityStatus(reachabilityFlags: flags)
            
            NotificationCenter.default.post(name: Notification.Name(rawValue: ReachabilityStatusChangedNotification),
                                            object: nil,
                                            userInfo: ["Status": status.description])
            
        }, &context)
        SCNetworkReachabilityScheduleWithRunLoop(reachability, CFRunLoopGetMain(), RunLoop.Mode.common as CFString)
    }
    
    @objc func networkStatusChanged(_ notification: Notification) {
        if let notificationVal = notification.userInfo?["Status"] as? String {
            if notificationVal == "Offline"  {
                onlineStatus = false
                onlineAlertStatus = false
                if !offlineAlertStatus {
                    offlineAlertStatus = true
                    activityLogHelper?.logNetworkOffline()
                    DispatchQueue.main.async {
                        self.showToast(message: SmartLockConstants.internetNotAvailable, toastType: .disconnectionError, shouldHasSizeOfText: false, position: .bottom) { }
                    }
                }
            } else {
                offlineAlertStatus = false
                onlineStatus = true
                if !onlineAlertStatus {
                    onlineAlertStatus = true
                    activityLogHelper?.logNetworkOnline()
                    DispatchQueue.main.async {
                        self.showToast(message: SmartLockConstants.connectMsg, toastType: .internetInfo, shouldHasSizeOfText: false, position: .bottom) { }
                    }
                }
            }
        }
    }
}
