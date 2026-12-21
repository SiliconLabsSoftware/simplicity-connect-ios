//
//  SILWifiProvisioningAPViewController.swift
//  BlueGecko
//
//  Created by SovanDas Maity on 25/07/24.
//  Copyright © 2024 SiliconLabs. All rights reserved.
//

import UIKit
import SVProgressHUD

class SILWifiProvisioningAPViewController: UIViewController, UITableViewDelegate, UITableViewDataSource, SILWifiProvisioningAPViewModelProtocol, SILWiFiProvisionViewControllerProtocol {
  
    @IBOutlet weak var descriptionView: UIView!
    @IBOutlet weak var noDataView: UIView!
    
    @IBOutlet weak var APTableView: UITableView!
    
    
   private var wifiProvisioningAPViewModelObje:SILWifiProvisioningAPViewModel = SILWifiProvisioningAPViewModel()
    private let activityLogHelper = SILWifiProvisioningActivityLogHelper()
    private var didTearDown = false
    private var didPerformInitialLoad = false
    var allAP: [ScanResult] = []
    
    override func viewDidLoad() {
        super.viewDidLoad()
        activityLogHelper.startSession()
        activityLogHelper.logDemoStarted()
        wifiProvisioningAPViewModelObje.activityLogHelper = activityLogHelper
        intialUI()
        setupActivityLogBarButton()
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        addRedLineBelowNavigationBar()

        guard !didPerformInitialLoad else { return }
        didPerformInitialLoad = true
        SVProgressHUD.show(withStatus: "Connecting")
        wifiProvisioningAPViewModelObje.apiCallForIntialLoad()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent {
            tearDownSession(reason: "user_exit", logStopped: true)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        //self.tabBarController?.tabBar.isHidden = true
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
            activityLogHelper.logSessionDisconnected()
            activityLogHelper.logDemoStopped()
        }
        activityLogHelper.endSession(reason: reason)
        wifiProvisioningAPViewModelObje.activityLogHelper = nil
    }
    
    private func reRenderListView() {
        DispatchQueue.main.async { [self] in
            noDataView.isHidden = true
            descriptionView.isHidden = false
            APTableView.reloadData()
        }
    }
    
    private func intialUI(){
        setLeftAlignedTitle("WiFi Provisioning")
        //self.navigationItem.title = "WiFi Provisioning"
        self.tabBarController?.tabBar.isHidden = true
        APTableView.backgroundColor = UIColor.clear
        APTableView.delegate = self
        APTableView.dataSource =  self
        APTableView.showsVerticalScrollIndicator = false
        APTableView.showsHorizontalScrollIndicator = false
        noDataView.isHidden = true
        descriptionView.isHidden = true
        wifiProvisioningAPViewModelObje.SILWifiProvisioningAPViewModelDelegate = self
    }
    private func showAlert(message: String, title: String) {
        self.alertWithOKButton(title: title, message: message, completion: { _ in
            self.tearDownSession(reason: "load_failed", logStopped: true)
            self.navigationController?.popViewController(animated: true)
        })
    }
}

extension SILWifiProvisioningAPViewController {
    func numberOfSections(in tableView: UITableView) -> Int {
          return 1
      }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return allAP.count
    }
    
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = APTableView.dequeueReusableCell(withIdentifier: "SILWifiProvisioningAPViewCell", for: indexPath) as! SILWifiProvisioningAPViewCell
        cell.updateAPCell(cellData: allAP[indexPath.row])
        return cell
    }
    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return UITableView.automaticDimension
    }
    
    func tableView(_ tableView: UITableView, estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
        return 300
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let selectedAP = allAP[indexPath.row]
        activityLogHelper.logNetworkSelected(ssid: selectedAP.ssid,
                                             securityType: selectedAP.securityType,
                                             bssid: selectedAP.bssid,
                                             rssi: selectedAP.rssi)
        let storyboard = UIStoryboard(name: "WiFiProvisioning", bundle: .main)
        let SILWiFiProvisionViewControllerObj = storyboard.instantiateViewController(withIdentifier: "SILWiFiProvisionViewController") as! SILWiFiProvisionViewController
        SILWiFiProvisionViewControllerObj.modalPresentationStyle = UIModalPresentationStyle.overCurrentContext
        SILWiFiProvisionViewControllerObj.selectedCellData = selectedAP
        SILWiFiProvisionViewControllerObj.SILWiFiProvisionViewControllerDelegate = self
        SILWiFiProvisionViewControllerObj.activityLogHelper = activityLogHelper
        present(SILWiFiProvisionViewControllerObj, animated: false)
    }

}

extension SILWifiProvisioningAPViewController {
    
    func notifyAPData(APData: [ScanResult]?, apiResponseError: Error? ) {
        DispatchQueue.main.async {
            SVProgressHUD.dismiss()
        }
        if APData != nil {
            allAP = APData ?? []
            reRenderListView()
        }else{
            //print(APIClientError?.localizedDescription.description ?? "")
            DispatchQueue.main.async { [self] in
                noDataView.isHidden = false
                descriptionView.isHidden = true
                showAlert(message: apiResponseError?.localizedDescription.description ?? "", title: "Error!")
            }
        }
    }
    
    func provisioningStatus(isComplete: Bool) {
        if isComplete {
            activityLogHelper.logProvisioningComplete()
            //alertView(alertTitle: "Success", alertMsg: "Provisioning completed successfully.", alertType: "")
            showSuccessAlert(message: "The white light is continuous and blinks slowly, indicating that the device is connected to the Wi-Fi network.", title: "Provisioning data sent successfully")
        }
    }

    private func showSuccessAlert(message: String, title: String) {
        self.alertWithOKButton(title: title, message: message, completion: { _ in
            self.tearDownSession(reason: "provisioning_complete", logStopped: true)
            self.navigationController?.popViewController(animated: true)
        })
    }

    func alertView(alertTitle: String, alertMsg: String, alertType: String){
        DispatchQueue.main.async {
            let alert = UIAlertController(title: alertTitle, message: alertMsg, preferredStyle: UIAlertController.Style.alert)
            alert.addAction(UIAlertAction(title: "Ok", style: UIAlertAction.Style.default, handler: {_ in
                self.navigationController?.popViewController(animated: true)
            }))
            self.present(alert, animated: true, completion: nil)
        }

    }
}
