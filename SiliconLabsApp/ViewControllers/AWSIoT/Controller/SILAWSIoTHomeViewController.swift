//
//  SILAWSIoTHomeViewController.swift
//  BlueGecko
//
//  Created by SovanDas Maity on 19/02/25.
//  Copyright © 2025 SiliconLabs. All rights reserved.
//

import UIKit
import AWSIoT
import Network
import SVProgressHUD

class SILAWSIoTHomeViewController: UIViewController, SILAWSIoTHomeViewModelProtocol, SILAWSIoTSubscribeViewModelProtocol, SILAWSIoTLEDControllerProtocol {

    @IBOutlet weak var awsConfigureView: UIView!
    
    @IBOutlet weak var awsCertificateTFBGView: UIView!
    @IBOutlet weak var awsCertificateFileTextField: UITextField!
    
    @IBOutlet weak var awsCertificatePasswordTFBGView: UIView!
    @IBOutlet weak var awsCertificatePasswordTextField: UITextField!
        
    @IBOutlet weak var pubTextField: UITextField!
    @IBOutlet weak var subTextField: UITextField!
    
    @IBOutlet weak var subContainerView: UIView!
    @IBOutlet weak var pubContainerView: UIView!
    
    @IBOutlet weak var awsEndPointBGTextView: UIView!
    @IBOutlet weak var awsEndPointTextView: UITextView!
    
    @IBOutlet var collectionView: UICollectionView!
    
    @IBOutlet weak var noDataView: UIView!
    @IBOutlet weak var connectView: UIView!
    
    @IBOutlet weak var passwordEyeButton: UIButton!
    @IBOutlet weak var cancelButton: UIButton!
    @IBOutlet weak var connectButton: UIButton!

    let storyboardAWSIoT = UIStoryboard(name: "SILAWSIoT", bundle: .main)

    var SILAWSIoTHomeViewModelObj: SILAWSIoTHomeViewModel?
    var SILAWSIoTSubscribeViewModelObj: SILAWSIoTSubscribeViewModel?
    var activityLogHelper: SILAWSIoTActivityLogHelper?
    var connectedDeviceName: String?
    private var didTearDown = false
    
    var sensorsData: [Any] = []
    
    var isValidTopic: Bool = false
    var onlineStatus: Bool = false
    var offlineAlertStatus: Bool = false
    var onlineAlertStatus: Bool = false
    var getPublishData: Bool = false
    
    var timer: Timer?

    var selectedCtrPath: String? = ""
    var selectedCtrPassword = ""
    var selectedEndPoint: String = ""
    var isPassSecureText: Bool = false
    
    override func viewDidLoad() {
        super.viewDidLoad()
        addRedLineBelowNavigationBar()

        // Do any additional setup after loading the view.
        SILAWSIoTHomeViewModelObj = SILAWSIoTHomeViewModel(SILAWSIoTHomeViewModelDelegate: self)
        SILAWSIoTSubscribeViewModelObj = SILAWSIoTSubscribeViewModel(SILAWSIoTSubscribeViewModelDelegate: self, sensorsData: [])
        if activityLogHelper == nil {
            let helper = SILAWSIoTActivityLogHelper()
            helper.startSession()
            helper.logDemoStarted(deviceName: connectedDeviceName ?? "Device")
            activityLogHelper = helper
        } else {
            activityLogHelper?.logCloudDashboardReady()
        }
        SILAWSIoTHomeViewModelObj?.activityLogHelper = activityLogHelper
        SILAWSIoTSubscribeViewModelObj?.activityLogHelper = activityLogHelper
        sensorsData = []
        sensorsData = SILAWSIoTSubscribeViewModelObj?.createCollectionArray() ?? []
        updateUI()
        setupActivityLogBarButton()
        
        NotificationCenter.default.addObserver(self, selector: #selector(self.networkStatusChanged(_:)), name: Notification.Name(rawValue: ReachabilityStatusChangedNotification), object: nil)
        Reachability().monitorReachabilityChanges()
        onlineStatus = false
        getPublishData = false
        isPassSecureText = false
        
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillShow(_:)), name: UIResponder.keyboardWillShowNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillHide(_:)), name: UIResponder.keyboardWillHideNotification, object: nil)
 
    }
    
    override func viewDidDisappear(_ animated: Bool) {
        
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent || isBeingDismissed {
            unsubscribeTopic()
            SILAWSIoTHomeViewModelObj?.handleDisconnect()
            tearDownSession(reason: "user_exit", logStopped: true)
        }
    }

    private func setupActivityLogBarButton() {
        let barButton = UIBarButtonItem(image: UIImage(named: "logsIcon"),
                                        style: .plain,
                                        target: self,
                                        action: #selector(activityLogBarButtonTapped(_:)))
        navigationItem.rightBarButtonItem = barButton
    }

    @objc private func activityLogBarButtonTapped(_ sender: UIBarButtonItem) {
        openActivityLog()
    }

    private func openActivityLog() {
        let logViewController = SILDemoActivityLogViewController(source: .currentSession)
        navigationController?.pushViewController(logViewController, animated: true)
    }

    private func tearDownSession(reason: String, logStopped: Bool) {
        guard !didTearDown else { return }
        didTearDown = true
        if logStopped {
            activityLogHelper?.logSessionDisconnected()
            activityLogHelper?.logDemoStopped(deviceName: connectedDeviceName ?? "Device")
        }
        activityLogHelper?.endSession(reason: reason)
        activityLogHelper = nil
        SILAWSIoTHomeViewModelObj?.activityLogHelper = nil
        SILAWSIoTSubscribeViewModelObj?.activityLogHelper = nil
    }
    //MARK: private func
    private func updateUI() {
        setLeftAlignedTitle("AWS Dashboard")
        noDataView.isHidden = true
        subContainerView.layer.borderColor = UIColor.lightGray.cgColor
        subContainerView.layer.borderWidth = 1
        subContainerView.layer.cornerRadius = 5
        pubContainerView.layer.borderColor = UIColor.lightGray.cgColor
        pubContainerView.layer.borderWidth = 1
        pubContainerView.layer.cornerRadius = 5
        
        awsCertificateTFBGView.layer.borderColor = UIColor.lightGray.cgColor
        awsCertificateTFBGView.layer.borderWidth = 1

        awsCertificatePasswordTFBGView.layer.borderColor = UIColor.lightGray.cgColor
        awsCertificatePasswordTFBGView.layer.borderWidth = 1

        awsEndPointBGTextView.layer.borderColor = UIColor.lightGray.cgColor
        awsEndPointBGTextView.layer.borderWidth = 1
        
        setupCancelConnectButtonsAppearance()
        addDoneButtonOnKeyboard()
        let nib = UINib(nibName: "SILAWSIoTValueCell", bundle: nil)
        collectionView.register(nib, forCellWithReuseIdentifier: "SILAWSIoTValueCell")
        collectionView.backgroundColor = UIColor.clear
        collectionView.delegate = self
        collectionView.dataSource = self
       // connectView.isHidden = false
        showConnectView()
        
        
        if let subTopicStr = AWStopicUserDefault.string(forKey: subcribe_topic_name) {
           //print(subTopicStr)
            subTextField.text = subTopicStr
        }
        if let pubTopicStr = AWStopicUserDefault.string(forKey: publish_topic_name) {
           //print(pubTopicStr)
            pubTextField.text = pubTopicStr
        }
        
//        subTextField.addTarget(self,
//                            action: #selector(self.textFieldDidChange(_:)),
//                            for: UIControl.Event.editingChanged)
//        pubTextField.addTarget(self,
//                            action: #selector(self.textFieldDidChange(_:)),
//                            for: UIControl.Event.editingChanged)
    }
    
    private func setupCancelConnectButtonsAppearance() {
        cancelButton?.layer.cornerRadius = 10
        cancelButton?.layer.borderWidth = 2
        cancelButton?.layer.borderColor = UIColor.sil_siliconLabsRed().cgColor
        cancelButton?.layer.masksToBounds = true
        
        connectButton?.layer.cornerRadius = 10
        connectButton?.layer.masksToBounds = true
    }
    
    private func unsubscribeTopic() {
        if let subTopicStr = AWStopicUserDefault.string(forKey: subcribe_topic_name) {
          // print(subTopicStr)
            activityLogHelper?.logUnsubscribe(topic: subTopicStr)
            let iotDataManager = AWSIoTDataManager(forKey: AWS_IOT_DATA_MANAGER_KEY)
            iotDataManager.unsubscribeTopic(subTopicStr)
        }
    }
    private func dismissLoader(){
        timer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: false) { timer in
            SVProgressHUD.dismiss()
//            if !self.getPublishData {
//                self.showConnectView()
//            }
        }
    }

    private func showConnectView(){
        UIView.transition(with: self.connectView, duration: 0.4,
                          options: .transitionCrossDissolve,
                          animations: {
            self.connectView.isHidden = false
        })
    }
   
    // MARK: - IBAction
    @IBAction func connectBtn(_ sender: UIButton) {
        let certificateFileName = awsCertificateFileTextField.text ?? "Not selected"
        let subscribeTopic = subTextField.text ?? ""
        let publishTopic = pubTextField.text ?? ""
        let endpoint = awsEndPointTextView.text ?? ""
        let passwordProvided = !(awsCertificatePasswordTextField.text ?? "").isEmpty

        let connectionConfiguration = SILAWSIoTActivityLogHelper.ConnectionConfiguration(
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
        if isValidTopic {
           if onlineStatus {
                activityLogHelper?.logConnectRequested(configuration: connectionConfiguration)
                self.getPublishData = false
                SVProgressHUD.show(withStatus: "Connecting")
               SILAWSIoTHomeViewModelObj?.connectViaCert(ctrPath: selectedCtrPath, password: selectedCtrPassword, awsEndpoint: selectedEndPoint)
                if let subTopicName = subTextField.text {
                    AWStopicUserDefault.set(subTopicName, forKey: subcribe_topic_name)
                }
                if let pubTopicName = pubTextField.text {
                    AWStopicUserDefault.set(pubTopicName, forKey: publish_topic_name)
                }
                dismissLoader()
            }else{
                activityLogHelper?.rememberConnectionConfiguration(connectionConfiguration)
                activityLogHelper?.logAWSConnectionFailed(reason: "Internet connection is not available")
                DispatchQueue.main.async {
                    self.showToast(message: SmartLockConstants.internetNotAvailable, toastType: .disconnectionError, shouldHasSizeOfText: false, position: .bottom) { }
                }
            }
        }else{
            self.alertWithOKButton(title: "Alert!", message: "Subscribe and publish topics should not be empty.", completion: { _ in
            })
        }
       // guard let subTopicName = subTextField.text,
    }
    
    @IBAction func cancelBtn(_ sender: UIButton) {
      self.navigationController?.popViewController(animated: true)
       // self.connectView.isHidden =  true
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
    
    //MARK: SILAWSIoTHomeViewModelProtocol
    func notifyAWSIoTConnectionStatus(isConeected: Bool, status: AWSIoTMQTTStatus, msg: String) {
        SVProgressHUD.dismiss()
        if isConeected{
            self.getPublishData = false
            if let subTopicStr = AWStopicUserDefault.string(forKey: subcribe_topic_name) {
               print(subTopicStr)
                SILAWSIoTSubscribeViewModelObj?.subscribeOverTopic(topicId: subTopicStr)

            }
            DispatchQueue.main.async {
                //self.subValueTextView.text = "\(stringValue)"
                self.connectView.isHidden =  true
            }
        }else{
            self.getPublishData = false
            SILAWSIoTHomeViewModelObj?.handleDisconnect()
            DispatchQueue.main.async {
                self.showToast(message: msg, toastType: .disconnectionError, shouldHasSizeOfText: false, position: .bottom) { }
                
                self.sensorsData = []
                self.sensorsData = self.SILAWSIoTSubscribeViewModelObj?.createCollectionArray() ?? []
                self.collectionView.reloadData()
                //self.connectView.isHidden =  false
                self.showConnectView()
            }
        }
    }
    //MARK: SILAWSIoTSubscribeViewModelProtocol
    func notifyAWSIoTSubscribeData(subscribeData: [Any]) {
        if subscribeData.count > 0 {
            //getPublishData = true
            sensorsData = []
            sensorsData = subscribeData
            DispatchQueue.main.async {
                self.collectionView.reloadData()
            }
            print("************* \(subscribeData)")
            for subVal in subscribeData {
                if let valTemp = subVal as? Dictionary<String, Any> {
                    //print("+++++++++++++++++++ \(valTemp["title"] ?? "")")
                    switch "\(valTemp["title"] ?? "")" {
                    case SensorType.motion.rawValue:
                       // print("============= \(valTemp["title"] ?? "")")
                        let motionValue = ["mVal": valTemp]
                        // post a notification
                        NotificationCenter.default.post(name: NSNotification.Name(rawValue: notification_motion), object: nil, userInfo: motionValue)
                        
                    default:
                        print("Have you done something new?")
                    }
                }
          
            }
        }
    }
    //MARK: SILAWSIoTLEDControllerProtocol
    func notifyAWSIoTPublishViewClose(isClose: Bool) {
        if let subTopicStr = AWStopicUserDefault.string(forKey: subcribe_topic_name) {
           print(subTopicStr)
            SILAWSIoTSubscribeViewModelObj?.subscribeOverTopic(topicId: subTopicStr)
        }
        DispatchQueue.main.async {
            //self.subValueTextView.text = "\(stringValue)"
            self.connectView.isHidden =  true
        }
    }
        
    //MARK: Network Reachability
    @objc func networkStatusChanged(_ notification: Notification) {
       // print(notification.userInfo)
        if let notificationVal = notification.userInfo?["Status"] as? String {
            // do something with your image
            //print(notificationVal)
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
            }else{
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
extension SILAWSIoTHomeViewController: UICollectionViewDelegate, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return sensorsData.count
    }
//    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize
//        {
//           return CGSize(width: 109.0, height: 117.0)
//        }
    
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        guard let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "SILAWSIoTValueCell", for: indexPath as IndexPath) as? SILAWSIoTValueCell else { return UICollectionViewCell() }
        cell.updateSensorValue(sensorsData: sensorsData[indexPath.row] as! Dictionary<String, Any>)
        return cell
    }
    
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, insetForSectionAt section: Int) -> UIEdgeInsets {
        return UIEdgeInsets(top: 5, left: 10, bottom: 20, right: 10)
    }
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        selectedCell(cellIndex: indexPath.row)
    }
    func selectedCell(cellIndex: Int) {
        if let sensorsDataDic: Dictionary = sensorsData[cellIndex] as? Dictionary<String, Any>{
            switch "\(sensorsDataDic["title"] ?? "")" {
            
            case SensorType.led.rawValue:
                //SILAWSIoTLEDController
                activityLogHelper?.logLEDControlOpened()
                unsubscribeTopic()
                let SILAWSIoTLEDControllerObj = storyboardAWSIoT.instantiateViewController(withIdentifier: "SILAWSIoTLEDController") as! SILAWSIoTLEDController
                SILAWSIoTLEDControllerObj.modalPresentationStyle = UIModalPresentationStyle.overCurrentContext
                SILAWSIoTLEDControllerObj.ledIntialData = sensorsDataDic
                SILAWSIoTLEDControllerObj.SILAWSIoTLEDControllerDelegate = self
                SILAWSIoTLEDControllerObj.activityLogHelper = activityLogHelper
                present(SILAWSIoTLEDControllerObj, animated: false)
            case SensorType.motion.rawValue:
                activityLogHelper?.logMotionOpened()
                let SILAWSIoTMotionViewControllerObj = storyboardAWSIoT.instantiateViewController(withIdentifier: "SILAWSIoTMotionViewController") as! SILAWSIoTMotionViewController
                SILAWSIoTMotionViewControllerObj.modalPresentationStyle = UIModalPresentationStyle.overCurrentContext
                SILAWSIoTMotionViewControllerObj.motionData = sensorsDataDic
                SILAWSIoTMotionViewControllerObj.activityLogHelper = activityLogHelper
                present(SILAWSIoTMotionViewControllerObj, animated: false)
                
            default:
                print("Have you done something new?")
            }
        }
    }
}

