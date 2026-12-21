//
//  SILWiFiLedSensorsViewModel.swift
//  BlueGecko
//
//  Created by SovanDas Maity on 27/06/24.
//  Copyright © 2024 SiliconLabs. All rights reserved.
//

import Foundation

class SILWiFiLedSensorsViewModel {
    
    typealias completionBlockSensors = (_ sensorsData: Dictionary<String, Any>?, _ APIClientError:Error?) -> Void
    weak var activityLogHelper: SILWifiSensorsActivityLogHelper?
    var shouldLogNextRead = false

    func getLedData(completionBlockSensors: @escaping completionBlockSensors)  {
        let endpoint = "led"
        let url = URLForRequest(demoType: .WiFiSensor, uri: endpoint).getUrl()
        if shouldLogNextRead {
            activityLogHelper?.logHTTPGet(endpoint: endpoint, url: url)
            shouldLogNextRead = false
        }
        APIRequest.sharedInstance.getApiCall(url: endpoint, demoType: .WiFiSensor) { ReponsData, APIClientError in
            if APIClientError == nil {
                do {
                    let json = try JSONSerialization.jsonObject(with: ReponsData ?? Data(), options: [])
                    print(json)
                    if let ledDic: Dictionary = json as? Dictionary<String, Any>{
                        let value = SILWifiSensorsActivityLogHelper.formatLEDValue(from: ledDic)
                        self.activityLogHelper?.logHTTPResponse(endpoint: endpoint, url: url, value: value)
                        completionBlockSensors(ledDic, nil)
                    }
                } catch {
                    self.activityLogHelper?.logHTTPFailed(endpoint: endpoint, url: url, error: error.localizedDescription)
                    completionBlockSensors(nil, APIClientError)
                    print(APIClientError)
                }
            }else{
                self.activityLogHelper?.logHTTPFailed(endpoint: endpoint,
                                                      url: url,
                                                      error: APIClientError?.localizedDescription ?? "Request failed")
                completionBlockSensors(nil, APIClientError)
            }
        }
    }
    
    func ledOnOf(ledType: String, parameter: String, urlEndpoint: String, completionBlockSensors: @escaping completionBlockSensors){
        let url = URLForRequest(demoType: .WiFiSensor, uri: urlEndpoint).getUrl()
        let body = SILWifiSensorsActivityLogHelper.formatLEDBody(from: parameter)
        activityLogHelper?.logHTTPPost(endpoint: urlEndpoint, url: url, body: body)
        APIRequest.sharedInstance.postApiCall(parameterDictionary: parameter, url: urlEndpoint, demoType: .WiFiSensor) { ReponsData, APIClientError in
            if APIClientError == nil {
                do {
                    let json = try JSONSerialization.jsonObject(with: ReponsData ?? Data(), options: [])
                    print(json)
                    if let ledDic: Dictionary = json as? Dictionary<String, Any>{
                        let value = SILWifiSensorsActivityLogHelper.formatLEDValue(from: ledDic)
                        self.activityLogHelper?.logHTTPResponse(endpoint: urlEndpoint, url: url, value: value)
                        completionBlockSensors(ledDic, nil)
                    }
                } catch {
                    self.activityLogHelper?.logHTTPFailed(endpoint: urlEndpoint,
                                                          url: url,
                                                          error: error.localizedDescription)
                    completionBlockSensors(nil, APIClientError)
                    print(APIClientError)
                }
            }else{
                self.activityLogHelper?.logHTTPFailed(endpoint: urlEndpoint,
                                                      url: url,
                                                      error: APIClientError?.localizedDescription ?? "Request failed")
                completionBlockSensors(nil, APIClientError)
            }
        }
    }
    func statusLed(requestMethod:String, completionBlockSensors: @escaping completionBlockSensors) {
        //{"status_led": "on/off"}
        if requestMethod == HttpMethods.POST.rawValue {
            let paramStr = """
                        {"status_led": "off"}
                        """
            APIRequest.sharedInstance.postApiCall(parameterDictionary: paramStr, url: "status_led", demoType: .WiFiSensor) { ReponsData, APIClientError in
                if APIClientError == nil {
                    do {
                        let json = try JSONSerialization.jsonObject(with: ReponsData ?? Data(), options: [])
                        print(json)
                        if let statusLedDic: Dictionary = json as? Dictionary<String, Any>{
                            completionBlockSensors(statusLedDic, nil)
                        }
                    } catch {
                        completionBlockSensors(nil, APIClientError)
                        print(APIClientError)
                    }
                }else{
                    completionBlockSensors(nil, APIClientError)
                }
                
            }
        }else if requestMethod == HttpMethods.GET.rawValue {
            APIRequest.sharedInstance.getApiCall(url: "status_led", demoType: .WiFiSensor) { ReponsData, APIClientError in
                if APIClientError == nil {
                    do {
                        let json = try JSONSerialization.jsonObject(with: ReponsData ?? Data(), options: [])
                        print(json)
                        if let statusLedDic: Dictionary = json as? Dictionary<String, Any>{
                            completionBlockSensors(statusLedDic, nil)
                        }
                    } catch {
                        completionBlockSensors(nil, APIClientError)
                        print(APIClientError)
                    }
                }else{
                    completionBlockSensors(nil, APIClientError)
                }
            }
        }
    }
}
