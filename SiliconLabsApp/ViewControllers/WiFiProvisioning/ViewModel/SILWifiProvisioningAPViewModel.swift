//
//  SILWifiProvisioningAPViewModel.swift
//  BlueGecko
//
//  Created by SovanDas Maity on 25/07/24.
//  Copyright © 2024 SiliconLabs. All rights reserved.
//

import Foundation

protocol SILWifiProvisioningAPViewModelProtocol {
  // blueprint of a method
    func notifyAPData(APData: [ScanResult]?, apiResponseError:Error?)
}

class SILWifiProvisioningAPViewModel {
    typealias completionBlockSensors<T:Codable> = (_ getData: T?, _ APIClientError:Error?) -> Void

    var SILWifiProvisioningAPViewModelDelegate: SILWifiProvisioningAPViewModelProtocol?
    weak var activityLogHelper: SILWifiProvisioningActivityLogHelper?

    private let provisioningIPAddress = "192.168.10.10"

    private func url(for endpoint: String) -> String {
        URLForRequest(demoType: .WiFiProvisioning, uri: endpoint).getUrl()
    }

    func getAPIForWifiProvision<T:Codable>(apiEndPoint: String, completionBlock: @escaping(_ getData: T?, _ APIClientError:Error? ) -> Void) {
        let requestURL = url(for: apiEndPoint)
        activityLogHelper?.logHTTPGet(endpoint: apiEndPoint, url: requestURL)
        APIRequest.sharedInstance.getApiCall(url: apiEndPoint, demoType: .WiFiProvisioning) { ReponsData, APIClientError in
            if APIClientError == nil {
                do {
                    let decodaData = try JSONDecoder().decode(T.self, from: ReponsData ?? Data())
                    print(decodaData)
                    completionBlock(decodaData, APIClientError)
                } catch {
                    self.activityLogHelper?.logHTTPFailed(endpoint: apiEndPoint,
                                                          url: requestURL,
                                                          error: error.localizedDescription)
                    completionBlock(nil, APIClientError)
                }
            }else{
                self.activityLogHelper?.logHTTPFailed(endpoint: apiEndPoint,
                                                      url: requestURL,
                                                      error: APIClientError?.localizedDescription ?? "Request failed")
                completionBlock(nil, APIClientError)
            }
        }
    }

    func postAPIForWifiProvision<T:Codable>(apiEndPoint: String, param: String, completionBlock: @escaping(_ scanedAP: T?, _ APIClientError:Error? ) -> Void) {
        let requestURL = url(for: apiEndPoint)
        let body = apiEndPoint == "status_led"
            ? SILWifiProvisioningActivityLogHelper.formatStatusLEDBody(from: param)
            : param.trimmingCharacters(in: .whitespacesAndNewlines)
        activityLogHelper?.logHTTPPost(endpoint: apiEndPoint, url: requestURL, body: body)
        APIRequest.sharedInstance.postApiCall(parameterDictionary: param, url: apiEndPoint, demoType: .WiFiProvisioning) { ReponsData, APIClientError in
            if APIClientError == nil {
                do {
                    let decodaData = try JSONDecoder().decode(T.self, from: ReponsData ?? Data())
                    print(decodaData)
                    completionBlock(decodaData, APIClientError)
                } catch {
                    self.activityLogHelper?.logHTTPFailed(endpoint: apiEndPoint,
                                                          url: requestURL,
                                                          error: error.localizedDescription)
                    completionBlock(nil, APIClientError)
                }
            }else{
                self.activityLogHelper?.logHTTPFailed(endpoint: apiEndPoint,
                                                      url: requestURL,
                                                      error: APIClientError?.localizedDescription ?? "Request failed")
                completionBlock(nil, APIClientError)
            }
        }
    }

    func apiCallForIntialLoad(){
        getAPIForWifiProvision(apiEndPoint: "status_led") { [self] (_ responseValue: SILStatusLED?, APIClientError) in
            if APIClientError == nil{
                activityLogHelper?.logHTTPResponse(endpoint: "status_led",
                                                 url: url(for: "status_led"),
                                                 value: responseValue?.statusLED ?? "")
                activityLogHelper?.logDeviceConnected(ipAddress: provisioningIPAddress)
                if responseValue?.statusLED == "off" {
                    changeLEDStatus(ledState: "on")
                }else{
                    getScanData()
                }
            }else{
                SILWifiProvisioningAPViewModelDelegate?.notifyAPData(APData: nil, apiResponseError: APIClientError)
            }
        }

    }
    func changeLEDStatus(ledState: String){
        let paramStr = """
                    {"status_led": "\(ledState)"}
                    """
        postAPIForWifiProvision(apiEndPoint: "status_led", param: paramStr){ [self] (_ responseValue:SILStatusLED?, APIClientError ) in
            if APIClientError == nil{
                activityLogHelper?.logHTTPResponse(endpoint: "status_led",
                                                 url: url(for: "status_led"),
                                                 value: responseValue?.statusLED ?? "")
                if responseValue?.statusLED == "on" {
                    getScanData()
                }else{
                    SILWifiProvisioningAPViewModelDelegate?.notifyAPData(APData: nil, apiResponseError: APIClientError)
                }
            }else{
                SILWifiProvisioningAPViewModelDelegate?.notifyAPData(APData: nil, apiResponseError: APIClientError)
            }
        }
    }
    func getScanData() {
        getAPIForWifiProvision(apiEndPoint: "scan") { [self] (_ responseValue: SILAPDataList?, APIClientError) in
            if APIClientError == nil {
                let scanResults = responseValue?.scanResults ?? []
                let summary = SILWifiProvisioningActivityLogHelper.formatScanSummary(count: scanResults.count)
                activityLogHelper?.logHTTPResponse(endpoint: "scan",
                                                 url: url(for: "scan"),
                                                 value: summary)
                if scanResults.isEmpty {
                    activityLogHelper?.logNoNetworksFound()
                } else {
                    activityLogHelper?.logNetworksLoaded(count: scanResults.count)
                }
                SILWifiProvisioningAPViewModelDelegate?.notifyAPData(APData: scanResults, apiResponseError: APIClientError)
            }else{
                SILWifiProvisioningAPViewModelDelegate?.notifyAPData(APData: nil, apiResponseError: APIClientError)
            }
        }
    }
}
