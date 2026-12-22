//
//  SILWiFiMotionSensorsViewModel.swift
//  BlueGecko
//
//  Created by SovanDas Maity on 27/06/24.
//  Copyright © 2024 SiliconLabs. All rights reserved.
//

import Foundation
protocol SILWiFiMotionSensorsViewModelProtocol {
  // blueprint of a method
    func notifyMotionSensorsData(sensorsData: Dictionary<String, Any>?)
}

class SILWiFiMotionSensorsViewModel {
    
    var SILWiFiMotionSensorsViewModelDelegate: SILWiFiMotionSensorsViewModelProtocol?
    weak var activityLogHelper: SILWifiSensorsActivityLogHelper?
    var shouldLogNextMotionRead = false
    typealias completionBlockMotionSensors = (_ sensorsData: Dictionary<String, Any>?, _ APIClientError:Error?) -> Void
    var motionSensorsData = Dictionary<String, Any>()
    var gyroscope = Dictionary<String, Any>()
    var accelerometer = Dictionary<String, Any>()
    let APIRequestdispatchGroup = DispatchGroup()
    let concurrentQueue = DispatchQueue(label: "com.gcd.motionsensordispatchGroup", attributes: .concurrent)
    var countInt = 0
    
    func getGyroscopeData(completionBlockMotionSensors: @escaping completionBlockMotionSensors)  {
        let endpoint = "gyroscope"
        let url = URLForRequest(demoType: .WiFiSensor, uri: endpoint).getUrl()
        if shouldLogNextMotionRead {
            activityLogHelper?.logHTTPGet(endpoint: endpoint, url: url)
        }
        APIRequest.sharedInstance.getApiCall(url: endpoint, demoType: .WiFiSensor) { ReponsData, APIClientError in
            if APIClientError == nil {
                do {
                    let json = try JSONSerialization.jsonObject(with: ReponsData ?? Data(), options: [])
                    print(json)
                    if let gyroscopeDic: Dictionary = json as? Dictionary<String, Any>{
                        if self.shouldLogNextMotionRead {
                            let value = SILWifiSensorsActivityLogHelper.formatAxisValue(
                                x: "\(gyroscopeDic["x"] ?? "")",
                                y: "\(gyroscopeDic["y"] ?? "")",
                                z: "\(gyroscopeDic["z"] ?? "")"
                            )
                            self.activityLogHelper?.logHTTPResponse(endpoint: endpoint, url: url, value: value)
                        }
                        completionBlockMotionSensors(gyroscopeDic, nil)
                    }
                } catch {
                    if self.shouldLogNextMotionRead {
                        self.activityLogHelper?.logHTTPFailed(endpoint: endpoint,
                                                              url: url,
                                                              error: error.localizedDescription)
                    }
                    completionBlockMotionSensors(nil, APIClientError)
                    print(APIClientError)
                }
            }else{
                if self.shouldLogNextMotionRead {
                    self.activityLogHelper?.logHTTPFailed(endpoint: endpoint,
                                                          url: url,
                                                          error: APIClientError?.localizedDescription ?? "Request failed")
                }
                completionBlockMotionSensors(nil, APIClientError)
            }
        }
    }
    
    func getAccelerometerData(completionBlockMotionSensors: @escaping completionBlockMotionSensors)  {
        let endpoint = "accelerometer"
        let url = URLForRequest(demoType: .WiFiSensor, uri: endpoint).getUrl()
        if shouldLogNextMotionRead {
            activityLogHelper?.logHTTPGet(endpoint: endpoint, url: url)
        }
        APIRequest.sharedInstance.getApiCall(url: endpoint, demoType: .WiFiSensor) { ReponsData, APIClientError in
            if APIClientError == nil {
                do {
                    let json = try JSONSerialization.jsonObject(with: ReponsData ?? Data(), options: [])
                    print(json)
                    if let accelerometerDic: Dictionary = json as? Dictionary<String, Any>{
                        if self.shouldLogNextMotionRead {
                            let value = SILWifiSensorsActivityLogHelper.formatAxisValue(
                                x: "\(accelerometerDic["x"] ?? "")",
                                y: "\(accelerometerDic["y"] ?? "")",
                                z: "\(accelerometerDic["z"] ?? "")"
                            )
                            self.activityLogHelper?.logHTTPResponse(endpoint: endpoint, url: url, value: value)
                        }
                        completionBlockMotionSensors(accelerometerDic, nil)
                    }
                } catch {
                    if self.shouldLogNextMotionRead {
                        self.activityLogHelper?.logHTTPFailed(endpoint: endpoint,
                                                              url: url,
                                                              error: error.localizedDescription)
                    }
                    completionBlockMotionSensors(nil, APIClientError)
                    print(APIClientError)
                }
            }else{
                if self.shouldLogNextMotionRead {
                    self.activityLogHelper?.logHTTPFailed(endpoint: endpoint,
                                                          url: url,
                                                          error: APIClientError?.localizedDescription ?? "Request failed")
                }
                completionBlockMotionSensors(nil, APIClientError)
            }
        }
    }
    
    func getMotionData()  {
            
        if countInt == 3 {
            countInt = 0
        }

            concurrentQueue.async(group: APIRequestdispatchGroup) {
                self.APIRequestdispatchGroup.enter()
                self.getGyroscopeData { sensorsData, APIClientError in
                    if APIClientError == nil {
                        if let ledDic: Dictionary = sensorsData {
                            self.gyroscope = ledDic
                            self.APIRequestdispatchGroup.leave()
                        }else{
                            self.APIRequestdispatchGroup.leave()
                        }
                        
                    }else{
                        self.APIRequestdispatchGroup.leave()
                    }
                }
            }
            concurrentQueue.async(group: APIRequestdispatchGroup) {
                self.APIRequestdispatchGroup.enter()
                self.getAccelerometerData { sensorsData, APIClientError in
                    if APIClientError == nil {
                        if let ledDic: Dictionary = sensorsData {
                            self.accelerometer = ledDic
                            self.APIRequestdispatchGroup.leave()
                        }else{
                            self.APIRequestdispatchGroup.leave()
                        }
                    }else{
                        self.APIRequestdispatchGroup.leave()
                    }
                }
            }

            APIRequestdispatchGroup.notify(queue: .main) {
                print("All functions completed notify")
                print("All API done: \(self.countInt)")
                print("gyroscope: \(self.gyroscope) ")
                print("accelerometer: \(self.accelerometer) ")
                  self.sendMotionData()
              }
            APIRequestdispatchGroup.wait()
            print("All functions completed wait")
        }
    
    func sendMotionData() {
        self.motionSensorsData = [:]
        self.motionSensorsData = ["gyroscope": gyroscope, "accelerometer": accelerometer]
        if self.motionSensorsData.count > 0 {
            shouldLogNextMotionRead = false
            SILWiFiMotionSensorsViewModelDelegate?.notifyMotionSensorsData(sensorsData: self.motionSensorsData)
        }
    }
}
