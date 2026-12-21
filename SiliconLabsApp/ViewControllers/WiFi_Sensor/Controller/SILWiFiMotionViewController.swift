//
//  SILWiFiMotionViewController.swift
//  BlueGecko
//
//  Created by SovanDas Maity on 28/06/24.
//  Copyright © 2024 SiliconLabs. All rights reserved.
//

import UIKit

class SILWiFiMotionViewController: UIViewController, SILWiFiMotionSensorsViewModelProtocol {

    @IBOutlet weak var accelerationXLbl: StyledLabel!
    @IBOutlet weak var accelerationYLbl: StyledLabel!
    @IBOutlet weak var accelerationZLbl: StyledLabel!

    @IBOutlet weak var orientationXLbl: StyledLabel!
    @IBOutlet weak var orientationYLbl: StyledLabel!
    @IBOutlet weak var orientationZLbl: StyledLabel!
    @IBOutlet weak var closeBtn: UIButton!
    @IBOutlet weak var refreshBtn: UIButton!

    var silWiFiMotionSensorsViewModel:SILWiFiMotionSensorsViewModel = SILWiFiMotionSensorsViewModel()
    weak var activityLogHelper: SILWifiSensorsActivityLogHelper?
    var apiCallTimer: Timer?
    
    private var accelerationXStr: String = ""
    private var accelerationYStr: String = ""
    private var accelerationZStr: String = ""

    private var orientationXStr: String = ""
    private var orientationYStr: String = ""
    private var orientationZStr: String = ""
    var motionData: [String: Any]?

    override func viewDidLoad() {
        super.viewDidLoad()
        silWiFiMotionSensorsViewModel.SILWiFiMotionSensorsViewModelDelegate = self
        silWiFiMotionSensorsViewModel.activityLogHelper = activityLogHelper
        
        closeBtn.layer.cornerRadius = 8
        closeBtn.setupOutlineButton()
        closeBtn.layer.borderWidth = 2.0
        closeBtn.layer.borderColor = UIColor.appPrimaryBrand.cgColor
        closeBtn.layer.masksToBounds = true
        refreshBtn.layer.cornerRadius = 8
        refreshBtn.backgroundColor = .appPrimaryBrand
        refreshBtn.setTitleColor(.white, for: .normal)
        
        if let motionDataTemp = motionData?["value"] as? [String : Any] {
            orientationXStr = (motionDataTemp["gyroscope"] as! [String : Any])["x"] as! String
            orientationYStr = (motionDataTemp["gyroscope"] as! [String : Any])["y"] as! String
            orientationZStr = (motionDataTemp["gyroscope"] as! [String : Any])["z"] as! String
            
            accelerationXStr = (motionDataTemp["accelerometer"] as! [String : Any])["x"] as! String
            accelerationYStr = (motionDataTemp["accelerometer"] as! [String : Any])["y"] as! String
            accelerationZStr = (motionDataTemp["accelerometer"] as! [String : Any])["z"] as! String
            
            let motionData = ["gyroscope": ["x": orientationXStr, "y": orientationYStr, "z": orientationZStr], "accelerometer": ["x": accelerationXStr, "y": accelerationYStr, "z": accelerationZStr]]
            uiUpdate(sensorsData: motionData)
        }

    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        silWiFiMotionSensorsViewModel.shouldLogNextMotionRead = true
        apiCallTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true, block: { [weak self] (timer) in
            self?.silWiFiMotionSensorsViewModel.shouldLogNextMotionRead = true
            self?.silWiFiMotionSensorsViewModel.getMotionData()
        })
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if self.apiCallTimer != nil{
            self.apiCallTimer?.invalidate()
            self.apiCallTimer = nil
        }
    }
    
    @IBAction func cancelBtn(_ sender: UIButton) {
        if self.apiCallTimer != nil{
            self.apiCallTimer?.invalidate()
            self.apiCallTimer = nil
        }
        self.dismiss(animated: false, completion: nil)
    }
    @IBAction func refreshBtn(_ sender: UIButton) {
        silWiFiMotionSensorsViewModel.shouldLogNextMotionRead = true
        silWiFiMotionSensorsViewModel.getMotionData()
    }
    func uiUpdate(sensorsData: Dictionary<String, Any>){
        //print(sensorsData)
        let degrees = " °"
        let gravity = " g"
        DispatchQueue.main.async {
            self.orientationXLbl.text = "\((sensorsData["gyroscope"] as? Dictionary<String, Any>)?["x"] ?? "")\(degrees)"
            self.orientationYLbl.text = "\((sensorsData["gyroscope"] as? Dictionary<String, Any>)?["y"] ?? "")\(degrees)"
            self.orientationZLbl.text = "\((sensorsData["gyroscope"] as? Dictionary<String, Any>)?["z"] ?? "")\(degrees)"
            self.accelerationXLbl.text = "\((sensorsData["accelerometer"] as? Dictionary<String, Any>)?["x"] ?? "")\(gravity)"
            self.accelerationYLbl.text = "\((sensorsData["accelerometer"] as? Dictionary<String, Any>)?["y"] ?? "")\(gravity)"
            self.accelerationZLbl.text = "\((sensorsData["accelerometer"] as? Dictionary<String, Any>)?["z"] ?? "")\(gravity)"
        }
        
    }
    //MARK: SILWiFiMotionSensorsViewModelProtocol
    func notifyMotionSensorsData(sensorsData: Dictionary<String, Any>?) {
        if let sensorsData = sensorsData {
            let aX = (sensorsData["accelerometer"] as? Dictionary<String, Any>)?["x"]
            let aY = (sensorsData["accelerometer"] as? Dictionary<String, Any>)?["y"]
            let aZ = (sensorsData["accelerometer"] as? Dictionary<String, Any>)?["z"]
            
            let gX = (sensorsData["accelerometer"] as? Dictionary<String, Any>)?["x"]
            let gY = (sensorsData["accelerometer"] as? Dictionary<String, Any>)?["y"]
            let gZ = (sensorsData["accelerometer"] as? Dictionary<String, Any>)?["z"]
            let xAcceleration = α("\(aX ?? "")") ?? 0.0
            let yAcceleration = α("\(aY ?? "")") ?? 0.0
            let zAcceleration = α("\(aZ ?? "")") ?? 0.0
            ThunderboardVector(x: xAcceleration, y: yAcceleration, z: zAcceleration)
            let xDegrees = Degree("\(gX ?? "")") ?? 0.0
            let yDegrees = Degree("\(gY ?? "")") ?? 0.0
            let zDegrees = Degree("\(gZ ?? "")") ?? 0.0
            ThunderboardInclination(x: xDegrees, y: yDegrees, z: zDegrees)
            self.uiUpdate(sensorsData: sensorsData)
        }
    }
}
