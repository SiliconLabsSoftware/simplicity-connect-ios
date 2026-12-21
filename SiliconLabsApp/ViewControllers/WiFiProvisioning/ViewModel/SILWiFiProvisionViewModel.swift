//
//  SILWiFiProvisionViewModel.swift
//  BlueGecko
//
//  Created by SovanDas Maity on 29/07/24.
//  Copyright © 2024 SiliconLabs. All rights reserved.
//

import Foundation

class SILWiFiProvisionViewModel {
    weak var activityLogHelper: SILWifiProvisioningActivityLogHelper?

    func connectAPI<T:Codable>(ssid: String, securityType: String, paramData: String, completionBlock: @escaping(_ responseData: T?, _ APIClientError:Error? ) -> Void){
        let endpoint = "connect"
        let requestURL = URLForRequest(demoType: .WiFiProvisioning, uri: endpoint).getUrl()
        let body = SILWifiProvisioningActivityLogHelper.formatConnectBody(ssid: ssid, securityType: securityType)
        activityLogHelper?.logHTTPPost(endpoint: endpoint, url: requestURL, body: body)
        print(paramData)
        APIRequest.sharedInstance.postApiCall(parameterDictionary: paramData, url: endpoint, demoType: .WiFiProvisioning) { ReponsData, APIClientError in
            if APIClientError == nil {
                do {
                    let decodaData = try JSONDecoder().decode(T.self, from: ReponsData ?? Data())
                    print(decodaData)
                    if let response = decodaData as? SILWiFiProvisioning {
                        let value = "status=\(response.status)"
                        self.activityLogHelper?.logHTTPResponse(endpoint: endpoint, url: requestURL, value: value)
                    }
                    completionBlock(decodaData, APIClientError)
                } catch {
                    self.activityLogHelper?.logHTTPFailed(endpoint: endpoint,
                                                          url: requestURL,
                                                          error: error.localizedDescription)
                    completionBlock(nil, APIClientError)
                }
            }else{
                self.activityLogHelper?.logHTTPFailed(endpoint: endpoint,
                                                      url: requestURL,
                                                      error: APIClientError?.localizedDescription ?? "Request failed")
                completionBlock(nil, APIClientError)
            }
        }
    }

    func passwordIsEmpty(textFieldTemp: UITextField) -> Bool {
        if let textStr = textFieldTemp.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return textStr
        }
        return false
    }
}
