//
//  SILThroughputMainScreenVc.swift
//  BlueGecko
//
//  Created by Subhojit Mandal on 09/08/24.
//  Copyright © 2024 SiliconLabs. All rights reserved.
//

import UIKit

class SILThroughputMainScreenVC: UIViewController, WYPopoverControllerDelegate, SILTCPServerHelperDelegate, SILTCPClinetHelperDelegate, SILUDPClinetHelperDelegate, SILUDPServerHelperDelegate, SIL_TLS_Tx_HelperDelegate {
  
   
    private var devicePopoverController: WYPopoverController?
    let storyBoard : UIStoryboard = UIStoryboard(name: "WifiThroughputStoryboard", bundle:nil)
    
    var TLS_TX_RX: String = ""
    var totalBytes = 0
    var totalTime = 0

    let activityLogHelper = SILWifiThroughputActivityLogHelper()
    private var didTearDown = false
    private var pendingSubDemo: SILWifiThroughputDemoConfiguration.SubDemo?
    private var didCompleteServerConfig = false

    override func viewDidLoad() {
        super.viewDidLoad()
        setLeftAlignedTitle("WiFi Throughput")
        setupBackground()
        activityLogHelper.startSession()
        activityLogHelper.logDemoStarted()
        SILWifiThroughputActivityLogUI.configureBarButton(on: self, action: #selector(activityLogBarButtonTapped(_:)))
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        addRedLineBelowNavigationBar()
        navigationController?.navigationBar.tintColor = .white
        navigationController?.tabBarController?.hideTabBarAndUpdateFrames()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent {
            navigationController?.tabBarController?.showTabBarAndUpdateFrames()
            tearDownSession(reason: "user_exit")
        }
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        applyDemoCardShadowToActionButtons()
    }
    
    // Mirrors the Demo-screen card shadow used by SILAppSelectionCollectionViewCell:
    // SILCellShadowOffset (1, 1), SILCellShadowRadius (1), black @ 0.5 opacity.
    // masksToBounds is disabled so the shadow can render outside the rounded bounds;
    // the button's white background and corner radius (set in the storyboard) are kept.
    private func applyDemoCardShadowToActionButtons() {
        for case let button as UIButton in view.subviews {
            button.layer.masksToBounds = false
            button.addShadow(withOffset: SILCellShadowOffset, radius: SILCellShadowRadius)
        }
    }
    
    func popoverControllerDidDismissPopover(_ popoverController: WYPopoverController!) {
        if !didCompleteServerConfig, let pendingSubDemo {
            activityLogHelper.logServerConfigCancelled(subDemo: pendingSubDemo)
        }
        didCompleteServerConfig = false
        pendingSubDemo = nil
        self.devicePopoverController = nil
        navigationController?.navigationBar.tintColor = .white
    }
    private func setupBackground() {
        self.view.backgroundColor = UIColor.sil_background()
        //self.appsView.backgroundColor = UIColor.sil_background()
    }
    private func applyPopupTheme(_ popover: WYPopoverController?) {
        popover?.theme.outerCornerRadius = 10
        popover?.theme.innerCornerRadius = 10
    }

    @objc private func activityLogBarButtonTapped(_ sender: UIBarButtonItem) {
        SILWifiThroughputActivityLogUI.openActivityLog(from: self)
    }

    private func tearDownSession(reason: String) {
        guard !didTearDown else { return }
        didTearDown = true
        activityLogHelper.logDemoStopped()
        activityLogHelper.endSession(reason: reason)
    }

    private func pushTestViewController(subDemo: SILWifiThroughputDemoConfiguration.SubDemo,
                                      ip: String,
                                      port: String,
                                      role: SILWifiThroughputDemoConfiguration.ServerRole,
                                      configure: (UIViewController) -> Void) {
        didCompleteServerConfig = true
        activityLogHelper.logServerConfigSubmitted(subDemo: subDemo, ip: ip, port: port, role: role)
        let viewController = storyBoard.instantiateViewController(withIdentifier: subDemo.storyboardIdentifier)
        configure(viewController)
        if let loggingVC = viewController as? SILWifiThroughputLoggingViewController {
            loggingVC.activityLogHelper = activityLogHelper
            loggingVC.wifiThroughputSubDemo = subDemo
        }
        navigationController?.pushViewController(viewController, animated: true)
    }

    //MARK: TCP IBAction
    @IBAction func Button_Client(_ sender: Any) {
        pendingSubDemo = .tcpUpload
        activityLogHelper.logSubDemoSelected(.tcpUpload)
        let TCPClinetHelper = SILTCPClinetHelper()
        TCPClinetHelper.devicePopoverController = self.devicePopoverController
        TCPClinetHelper.delegate = self
        self.devicePopoverController = WYPopoverController(contentViewController: TCPClinetHelper)
        self.devicePopoverController?.delegate = self
        applyPopupTheme(self.devicePopoverController)
        TCPClinetHelper.devicePopoverController = self.devicePopoverController
        self.devicePopoverController?.presentPopoverAsDialog(animated: true)
    }
    
    @IBAction func Button_Server(_ sender: Any) {
        pendingSubDemo = .tcpDownload
        activityLogHelper.logSubDemoSelected(.tcpDownload)
        let TCPServerHelper = SILTCPServerHelper()
        TCPServerHelper.devicePopoverController = self.devicePopoverController
        TCPServerHelper.delegate = self
        self.devicePopoverController = WYPopoverController(contentViewController: TCPServerHelper)
        self.devicePopoverController?.delegate = self
        applyPopupTheme(self.devicePopoverController)
        TCPServerHelper.devicePopoverController = self.devicePopoverController
        self.devicePopoverController?.presentPopoverAsDialog(animated: true)
    }
    
    //MARK: UDP IBAction
    @IBAction func Button_UdpClient(_ sender: Any) {
        pendingSubDemo = .udpUpload
        activityLogHelper.logSubDemoSelected(.udpUpload)
        let UDPClinetHelper = SILUdpClientHelper()
        UDPClinetHelper.devicePopoverController = self.devicePopoverController
        UDPClinetHelper.delegate = self
        self.devicePopoverController = WYPopoverController(contentViewController: UDPClinetHelper)
        self.devicePopoverController?.delegate = self
        applyPopupTheme(self.devicePopoverController)
        UDPClinetHelper.devicePopoverController = self.devicePopoverController
        self.devicePopoverController?.presentPopoverAsDialog(animated: true)
    }

    @IBAction func Button_UdpServer(_ sender: Any) {
        pendingSubDemo = .udpDownload
        activityLogHelper.logSubDemoSelected(.udpDownload)
        let UDPServerHelper = SILUdpServerHelper()
        UDPServerHelper.devicePopoverController = self.devicePopoverController
        UDPServerHelper.delegate = self
        self.devicePopoverController = WYPopoverController(contentViewController: UDPServerHelper)
        self.devicePopoverController?.delegate = self
        applyPopupTheme(self.devicePopoverController)
        UDPServerHelper.devicePopoverController = self.devicePopoverController
        self.devicePopoverController?.presentPopoverAsDialog(animated: true)
    }
    
    //MARK: TSL IBAction
    @IBAction func Button_TLSUpload(_ sender: Any) {
        TLS_TX_RX = "UPLOAD"
        pendingSubDemo = .tlsUpload
        activityLogHelper.logSubDemoSelected(.tlsUpload)
        let TCPServerHelper = SIL_TLS_Tx_Helper()
        TCPServerHelper.devicePopoverController = self.devicePopoverController
        TCPServerHelper.heading = "TLS RX"
        TCPServerHelper.delegate = self
        self.devicePopoverController = WYPopoverController(contentViewController: TCPServerHelper)
        self.devicePopoverController?.delegate = self
        applyPopupTheme(self.devicePopoverController)
        TCPServerHelper.devicePopoverController = self.devicePopoverController
        self.devicePopoverController?.presentPopoverAsDialog(animated: true)
    }
    
    @IBAction func Button_TLSDownload(_ sender: Any) {
        TLS_TX_RX = "DOWNLOAD"
        pendingSubDemo = .tlsDownload
        activityLogHelper.logSubDemoSelected(.tlsDownload)
        let TCPServerHelper = SIL_TLS_Tx_Helper()
        TCPServerHelper.devicePopoverController = self.devicePopoverController
        TCPServerHelper.heading = "TLS TX"
        TCPServerHelper.delegate = self
        self.devicePopoverController = WYPopoverController(contentViewController: TCPServerHelper)
        self.devicePopoverController?.delegate = self
        applyPopupTheme(self.devicePopoverController)
        TCPServerHelper.devicePopoverController = self.devicePopoverController
        self.devicePopoverController?.presentPopoverAsDialog(animated: true)
    }
    
    // MARK: - SILTCPClinetHelperDelegate
    func didDismissSILTCPClinetHelper(ip: String, port: String){
        devicePopoverController?.dismissPopover(animated: true)
        navigationController?.navigationBar.tintColor = .white
        pushTestViewController(subDemo: .tcpUpload, ip: ip, port: port, role: .client) { viewController in
            let wifiThroughputVC = viewController as! WifiThroughputVC
            wifiThroughputVC.ip_address = ip
            wifiThroughputVC.server_port = port
        }
    }
    
    // MARK: - SILTCPServerHelperDelegate
    func didDismissSILTCPServerHelper(ip: String, port: String) {
        devicePopoverController?.dismissPopover(animated: true)
        navigationController?.navigationBar.tintColor = .white
        pushTestViewController(subDemo: .tcpDownload, ip: ip, port: port, role: .server) { viewController in
            let serverVC = viewController as! SILTCPServerViewController
            serverVC.ip_address = ip
            serverVC.server_port = port
            if let portValue = Int32(port) {
                serverVC.tcpServer = TCPServer(port: portValue, hostIP: ip)
            }
        }
    }
    
    // MARK: - didDismissSIL_TLS_Tx_ServerHelper
    func didDismissSIL_TLS_Tx_ServerHelper(ip: String, port: String) {
        devicePopoverController?.dismissPopover(animated: true)
        navigationController?.navigationBar.tintColor = .white
        let subDemo: SILWifiThroughputDemoConfiguration.SubDemo = TLS_TX_RX == "DOWNLOAD" ? .tlsDownload : .tlsUpload
        pushTestViewController(subDemo: subDemo, ip: ip, port: port, role: .server) { viewController in
            let tlsVC = viewController as! SIL_TLS_Tx_ViewController
            tlsVC.ip_address = ip
            tlsVC.server_port = port
            tlsVC.TLS_TX_RX = TLS_TX_RX
            if let portValue = Int32(port) {
                tlsVC.tcpServer = TLS_Tx(port: portValue, hostIP: ip)
            }
        }
    }
    
    //MARK: - SILUDPClinetHelperDelegate
    func didDismissSILUDPClinetHelper(ip: String, port: String) {
        devicePopoverController?.dismissPopover(animated: true)
        navigationController?.navigationBar.tintColor = .white
        pushTestViewController(subDemo: .udpUpload, ip: ip, port: port, role: .client) { viewController in
            let udpClientVC = viewController as! SILUdpClientThroughputVC
            udpClientVC.ip_address = ip
            udpClientVC.server_port = port
        }
    }
    //MARK: - SILUDPServerHelperDelegate
    func didDismissSILUDPServerHelper(ip: String, port: String) {
        devicePopoverController?.dismissPopover(animated: true)
        navigationController?.navigationBar.tintColor = .white
        pushTestViewController(subDemo: .udpDownload, ip: ip, port: port, role: .server) { viewController in
            let udpServerVC = viewController as! SILUDPServerViewController
            udpServerVC.ip_address = ip
            udpServerVC.server_port = port
        }
    }

}

protocol SILWifiThroughputLoggingViewController: AnyObject {
    var activityLogHelper: SILWifiThroughputActivityLogHelper? { get set }
    var wifiThroughputSubDemo: SILWifiThroughputDemoConfiguration.SubDemo { get set }
}

private extension SILWifiThroughputDemoConfiguration.SubDemo {
    var storyboardIdentifier: String {
        switch self {
        case .tcpUpload: return "WifiThroughputVC"
        case .tcpDownload: return "SILTCPServerViewController"
        case .udpUpload: return "SILUdpClientThroughputVC"
        case .udpDownload: return "SILUDPServerViewController"
        case .tlsUpload, .tlsDownload: return "SIL_TLS_Tx_ViewController"
        }
    }
}
