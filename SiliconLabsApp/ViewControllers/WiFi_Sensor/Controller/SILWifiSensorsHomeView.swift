//
//  SILWifiSensorsHomeView.swift
//  BlueGecko
//
//  Created by Mantosh Kumar on 05/04/24.
//  Copyright © 2024 SiliconLabs. All rights reserved.
//

import UIKit
import SVProgressHUD

class SILWifiSensorsHomeView: UIViewController, SILWiFiSensorsViewModelProtocol {
    
    @IBOutlet weak var sensoreValueLbl: UILabel!
    @IBOutlet weak var sensoreImg: UIImageView!
    @IBOutlet weak var sensoreTitleLbl: UILabel!
    @IBOutlet weak var sensorePopupViewTitle: UILabel!
    @IBOutlet weak var sensorePopupView: UIView!
    @IBOutlet var collectionView: UICollectionView!
    @IBOutlet weak var closeBtn: UIButton!
    @IBOutlet weak var refreshBtn: UIButton!
    @IBOutlet weak var noDataView: UIView!
    
    //var timer = Timer()
    var sensorsData: [Any] = []
    //var sensorsData: SILAllWiFiSensorModel!
    var sensorTypeStr: String = ""
    var apiCallTimer: Timer?
    
    var silwifiSensorsViewModelObject:SILWiFiSensorsViewModel = SILWiFiSensorsViewModel()
    var activityLogHelper: SILWifiSensorsActivityLogHelper?
    var connectedDeviceName: String?
    private var didTearDown = false
    private var didLogGatewayReady = false
    private var didPerformInitialLoad = false
    private var openSensorName: String = ""
    
    override func viewDidLoad() {
        super.viewDidLoad()
        silwifiSensorsViewModelObject.SILWiFiSensorsViewModelDelegate = self
        silwifiSensorsViewModelObject.activityLogHelper = activityLogHelper
        if activityLogHelper == nil {
            let helper = SILWifiSensorsActivityLogHelper()
            helper.startSession()
            helper.logDemoStarted(deviceName: connectedDeviceName ?? "Device")
            activityLogHelper = helper
            silwifiSensorsViewModelObject.activityLogHelper = helper
        }
        updateUI()
        setupActivityLogBarButton()
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        addRedLineBelowNavigationBar()
        logGatewayReadyIfNeeded()
        guard !didPerformInitialLoad else { return }
        didPerformInitialLoad = true
        SVProgressHUD.show(withStatus: "Connecting")
        let networkOb = SILNetworkCheck()
        networkOb.requestAuthorization { val in
            print(val)
            if val {
                self.apiCall()
            }else{
                DispatchQueue.main.async {
                    SVProgressHUD.dismiss()
                    self.activityLogHelper?.logLocalNetworkDenied()
                    self.showWifiDisabledAlert()
                }
            }
        }
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent {
            tearDownSession(reason: "user_exit", logStopped: true)
        }
    }
    
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        self.tabBarController?.tabBar.isHidden = true
    }
    private func logGatewayReadyIfNeeded() {
        guard !didLogGatewayReady else { return }
        let ipAddress = UserDefaults.standard.string(forKey: "access_point_IPA") ?? ""
        if ipAddress.isEmpty {
            activityLogHelper?.logGatewayIPMissing()
        } else {
            didLogGatewayReady = true
            activityLogHelper?.logSensorConnected(ipAddress: ipAddress)
        }
    }

    private func setupActivityLogBarButton() {
        let image = UIImage(named: "logsIcon")?.withRenderingMode(.alwaysTemplate)
        let barButton = UIBarButtonItem(image: image,
                                        style: .plain,
                                        target: self,
                                        action: #selector(activityLogBarButtonTapped(_:)))
        barButton.tintColor = .white
        SILNavBarChrome.hideSharedBackground(on: barButton)
        navigationItem.rightBarButtonItem = barButton
        navigationController?.navigationBar.tintColor = .white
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
        silwifiSensorsViewModelObject.activityLogHelper = nil
    }

    private func apiCall() {
        let seconds = 5.0
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            self.sensorTypeStr = ""
            self.silwifiSensorsViewModelObject.shouldLogNextSensorRead = true
            self.silwifiSensorsViewModelObject.getAllSensorValue()
        }
    }
    
    private func showWifiDisabledAlert() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            let message = "Please enable local network access in Settings > Privacy & Security."
            self.alertWithOKButton(title: "Local Network Disabled", message: message, completion: { _ in
                self.tearDownSession(reason: "local_network_denied", logStopped: true)
                self.navigationController?.popViewController(animated: true)
            })
        }
    }
    private func updateUI() {
        setLeftAlignedTitle("WiFi Sensors")
        let nib = UINib(nibName: "SILSensorCell", bundle: nil)
        collectionView.register(nib, forCellWithReuseIdentifier: "SILSensorCell")
        collectionView.backgroundColor = UIColor.clear
        collectionView.delegate = self
        sensorePopupView.isHidden = true
        
        closeBtn.layer.cornerRadius = 8
        closeBtn.setupOutlineButton()
        closeBtn.layer.borderWidth = 2.0
        closeBtn.layer.borderColor = UIColor.appPrimaryBrand.cgColor
        closeBtn.layer.masksToBounds = true
        refreshBtn.layer.cornerRadius = 8
        refreshBtn.backgroundColor = .appPrimaryBrand
        refreshBtn.setTitleColor(.white, for: .normal)
    }
    
    //MARK: @IBAction
 @IBAction func cancelBtn(_ sender: UIButton) {
        sensorePopupView.isHidden = true
        sensorTypeStr = ""
        openSensorName = ""
        if self.apiCallTimer != nil{
            self.apiCallTimer?.invalidate()
            self.apiCallTimer = nil
        }
       
    }
    @IBAction func refreshBtn(_ sender: UIButton) {
        silwifiSensorsViewModelObject.shouldLogNextSensorRead = true
        if sensorTypeStr == SensorType.temp.rawValue {
            self.getTemp()
        }else if sensorTypeStr == SensorType.humudity.rawValue {
            self.getHumudity()
        }else if sensorTypeStr == SensorType.ambient.rawValue {
            self.getAmbient()
        }
    }
    
}
extension SILWifiSensorsHomeView {
    
    func notifySensorsData(sensorsData: [Any]) {
        self.sensorsData = sensorsData
        DispatchQueue.main.async {
            SVProgressHUD.dismiss()
            if self.sensorsData.count > 0 {
                self.noDataView.isHidden = true
                self.collectionView.isHidden = false
            }else{
                self.activityLogHelper?.logNoSensorData()
                self.noDataView.isHidden = false
                self.collectionView.isHidden = true
            }
            self.collectionView.reloadData()
        }
    }
}

extension SILWifiSensorsHomeView: UICollectionViewDelegate, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return sensorsData.count
    }
    
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        guard let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "SILSensorCell", for: indexPath as IndexPath) as? SILSensorCell else { return UICollectionViewCell() }
        cell.updateSensorValue(sensorsData: sensorsData[indexPath.row] as! Dictionary<String, Any>)
        return cell
    }
    
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, insetForSectionAt section: Int) -> UIEdgeInsets {
        return UIEdgeInsets(top: 5, left: 10, bottom: 20, right: 10)
    }
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        selectedSensor(cellIndex: indexPath.row)
    }

}
extension SILWifiSensorsHomeView {
    
    func setTimer(apiType: String){
        silwifiSensorsViewModelObject.shouldLogNextSensorRead = true
        if apiType == SensorType.temp.rawValue {
            if self.apiCallTimer != nil{
                self.apiCallTimer?.invalidate()
                self.apiCallTimer = nil
            }
            apiCallTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true, block: { [weak self] (timer) in
                self?.silwifiSensorsViewModelObject.shouldLogNextSensorRead = true
                self?.getTemp()
            })
        }else if apiType == SensorType.humudity.rawValue {
            if self.apiCallTimer != nil{
                self.apiCallTimer?.invalidate()
                self.apiCallTimer = nil
            }
            apiCallTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true, block: { [weak self] (timer) in
                self?.silwifiSensorsViewModelObject.shouldLogNextSensorRead = true
                self?.getHumudity()
            })
        }else if apiType == SensorType.ambient.rawValue {
            if self.apiCallTimer != nil{
                self.apiCallTimer?.invalidate()
                self.apiCallTimer = nil
            }
            apiCallTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true, block: { [weak self] (timer) in
                self?.silwifiSensorsViewModelObject.shouldLogNextSensorRead = true
                self?.getAmbient()
            })
            
        }
    }
    func getTemp(){
        silwifiSensorsViewModelObject.getTemperatureData { sensorsData, APIClientError in
            if APIClientError == nil{
                if let ledDic: Dictionary = sensorsData {
                    DispatchQueue.main.async {
                        let tempText = "\(ledDic["temperature_celcius"] ?? "")°C"
                        self.setPopUpData(sensorePopupViewTitle: SensorePopupViewName.temperaturePopupViewTitle.rawValue, sensoreTitleLbl: SensorTitle.temperatureTitle.rawValue, sensoreImg: SensorImage.temp ?? UIImage(), sensoreValueLbl: tempText)
                        self.applyTemperatureStyling(to: tempText)
                    }
                }
            }
        }
    }
    func getHumudity() {
        silwifiSensorsViewModelObject.getHumidityData { sensorsData, APIClientError in
            if APIClientError == nil{
                if let ledDic: Dictionary = sensorsData {
                    DispatchQueue.main.async {
                        self.setPopUpData(sensorePopupViewTitle: SensorePopupViewName.humudityPopupViewTitle.rawValue, sensoreTitleLbl: SensorTitle.humudityTitle.rawValue, sensoreImg: SensorImage.humidity ?? UIImage(), sensoreValueLbl: "\(ledDic["humidity_percentage"] ?? "")%")
                    }
                }
            }
        }
    }
    func getAmbient() {
        silwifiSensorsViewModelObject.getLightData { sensorsData, APIClientError in
            if APIClientError == nil{
                if let ledDic: Dictionary = sensorsData {
                    DispatchQueue.main.async {
                        self.setPopUpData(sensorePopupViewTitle: SensorePopupViewName.ambientLightPopupViewTitle.rawValue, sensoreTitleLbl: SensorTitle.ambientLightTitle.rawValue, sensoreImg: SensorImage.ambient ?? UIImage(), sensoreValueLbl: "\(ledDic["ambient_light_lux"] ?? "") lx")
                    }
                }
            }
        }
    }
}
extension SILWifiSensorsHomeView {
    func setPopUpData(sensorePopupViewTitle: String, sensoreTitleLbl: String, sensoreImg: UIImage, sensoreValueLbl: String) {
        self.sensorePopupViewTitle.text = sensorePopupViewTitle
        self.sensoreTitleLbl.text = sensoreTitleLbl
        self.sensoreImg.image = sensoreImg
        self.sensoreValueLbl.text = sensoreValueLbl
    }
    
    // Renders a temperature value (e.g. "34.19°C") with the integer part at the
    // label's full font size and the fractional + unit portion at ~40% size, with
    // the "°" lifted slightly to read as a superscript. Foreground color is left
    // unset so the label's own textColor is preserved.
    func applyTemperatureStyling(to raw: String) {
        let baseFont = sensoreValueLbl.font ?? UIFont.systemFont(ofSize: 50)
        let smallFont = baseFont.withSize(baseFont.pointSize * 0.55)
        
        let splitIdx: String.Index = raw.firstIndex(of: ".")
            ?? raw.firstIndex(where: { !$0.isNumber })
            ?? raw.endIndex
        let bigPart = String(raw[..<splitIdx])
        let smallPart = String(raw[splitIdx...])
        
        let attributed = NSMutableAttributedString(string: bigPart, attributes: [.font: baseFont])
        let smallAttr = NSMutableAttributedString(string: smallPart, attributes: [.font: smallFont])
        if let degreeRange = smallPart.range(of: "°") {
            let nsRange = NSRange(degreeRange, in: smallPart)
            smallAttr.addAttribute(.baselineOffset, value: smallFont.pointSize * 0.4, range: nsRange)
        }
        attributed.append(smallAttr)
        sensoreValueLbl.attributedText = attributed
    }
    
    func selectedSensor(cellIndex: Int) {
        let storyboard = UIStoryboard(name: "SILWifiSensors", bundle: .main)
        if let sensorsDataDic: Dictionary = sensorsData[cellIndex] as? Dictionary<String, Any>{
            switch "\(sensorsDataDic["title"] ?? "")" {
            case SensorType.temp.rawValue:
                sensorePopupView.isHidden = false
                self.sensorTypeStr = SensorType.temp.rawValue
                openSensorName = SensorType.temp.rawValue
                silwifiSensorsViewModelObject.shouldLogNextSensorRead = true
                let tempText = "\(sensorsDataDic["value"] ?? "")°C"
                self.setPopUpData(sensorePopupViewTitle: SensorePopupViewName.temperaturePopupViewTitle.rawValue, sensoreTitleLbl: SensorTitle.temperatureTitle.rawValue, sensoreImg: SensorImage.temp ?? UIImage(), sensoreValueLbl: tempText)
                self.applyTemperatureStyling(to: tempText)
               self.setTimer(apiType: SensorType.temp.rawValue)
             case SensorType.humudity.rawValue:
                sensorePopupView.isHidden = false
                self.sensorTypeStr = SensorType.humudity.rawValue
                openSensorName = SensorType.humudity.rawValue
                silwifiSensorsViewModelObject.shouldLogNextSensorRead = true
                self.setPopUpData(sensorePopupViewTitle: SensorePopupViewName.humudityPopupViewTitle.rawValue, sensoreTitleLbl: SensorTitle.humudityTitle.rawValue, sensoreImg: SensorImage.humidity ?? UIImage(), sensoreValueLbl: "\(sensorsDataDic["value"] ?? "")%")
                self.setTimer(apiType: SensorType.humudity.rawValue)
            case SensorType.ambient.rawValue:
                sensorePopupView.isHidden = false
                self.sensorTypeStr = SensorType.ambient.rawValue
                openSensorName = SensorType.ambient.rawValue
                silwifiSensorsViewModelObject.shouldLogNextSensorRead = true
                self.setPopUpData(sensorePopupViewTitle: SensorePopupViewName.ambientLightPopupViewTitle.rawValue, sensoreTitleLbl: SensorTitle.ambientLightTitle.rawValue, sensoreImg: SensorImage.ambient ?? UIImage(), sensoreValueLbl: "\((sensorsDataDic["value"] as? [String: Any])?["ambient_light_lux"] ?? "") lx")
                self.setTimer(apiType: SensorType.ambient.rawValue)
            case SensorType.led.rawValue:
                sensorePopupView.isHidden = true
                let SILWiFiLEDViewControllerObj = storyboard.instantiateViewController(withIdentifier: "SILWiFiLEDViewController") as! SILWiFiLEDViewController
                SILWiFiLEDViewControllerObj.modalPresentationStyle = UIModalPresentationStyle.overCurrentContext
                SILWiFiLEDViewControllerObj.activityLogHelper = activityLogHelper
                present(SILWiFiLEDViewControllerObj, animated: false)

                //navigationController?.pushViewController(SILWiFiLEDViewControllerObj, animated: true)
            case SensorType.motion.rawValue:
                sensorePopupView.isHidden = true
                //SILWiFiMotionVcCh
                //let SILWiFiMotionViewControllerObj = storyboard.instantiateViewController(withIdentifier: "SILWiFiMotionVcCh")
                
                //let motionDic = ["gyroscope": gyroscope, "accelerometer": accelerometer]
                let SILWiFiMotionViewControllerObj = storyboard.instantiateViewController(withIdentifier: "SILWiFiMotionViewController") as! SILWiFiMotionViewController
                SILWiFiMotionViewControllerObj.modalPresentationStyle = UIModalPresentationStyle.overCurrentContext
                SILWiFiMotionViewControllerObj.motionData = sensorsDataDic
                SILWiFiMotionViewControllerObj.activityLogHelper = activityLogHelper
                present(SILWiFiMotionViewControllerObj, animated: false)
                
            default:
                print("Have you done something new?")
            }
        }
    }

}

extension SILWifiSensorsHomeView: UITextFieldDelegate {
    
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
    
    func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
        return true
    }
}

