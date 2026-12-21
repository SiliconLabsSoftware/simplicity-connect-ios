//
//  SILUDPServerViewController.swift
//  BlueGecko
//
//  Created by SovanDas Maity on 06/09/24.
//  Copyright © 2024 SiliconLabs. All rights reserved.
//

import UIKit

class SILUDPServerViewController: UIViewController, IUdpServer, UITableViewDelegate, UITableViewDataSource, SILWifiThroughputLoggingViewController {

    @IBOutlet weak var lbl_DataLogs: UILabel!
    @IBOutlet weak var transerTableView: UITableView!
    @IBOutlet weak var udpWifiSpeedGaugeView: SILWifiUdpServerGaugeView!
    
    
    let  udpServer = UdpServer.sharedInstance()
    var messageData = NSMutableData()
    var timerStart = 0
    var timer = Timer()
    var SecCount = 0
    var dataTransferSpeedArray: [[String: String]] = []
    
    var ip_address: String? = ""
    var server_port: String? = ""
    var TimeoutTimer: Timer?
    
    var speedZeroCount = 0

    var activityLogHelper: SILWifiThroughputActivityLogHelper?
    var wifiThroughputSubDemo: SILWifiThroughputDemoConfiguration.SubDemo = .udpDownload
    private var didLogServerStart = false
    private var previousIntervalBytes = 0
    private var hasStartedServer = false
    private var didFinalizeTest = false

    override func viewDidLoad() {
        super.viewDidLoad()
        addRedLineBelowNavigationBar()

        setLeftAlignedTitle("UDP Download")

        udpServer.setDelegate_I(self)
        
        transerTableView.backgroundColor = UIColor.clear
        transerTableView.delegate = self
        transerTableView.dataSource =  self
        transerTableView.showsVerticalScrollIndicator = false
        transerTableView.showsHorizontalScrollIndicator = false
        timerStart = 0
        dataTransferSpeedArray = []
        SILWifiThroughputActivityLogUI.configureBarButton(on: self, action: #selector(activityLogBarButtonTapped(_:)))
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.tabBarController?.hideTabBarAndUpdateFrames()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard isMovingFromParent || isBeingDismissed else { return }
        activityLogHelper?.logTestStopped(subDemo: wifiThroughputSubDemo, reason: "User navigated back")
        stopTimer()
        udpServer.connectionClose()
    }

    @objc private func activityLogBarButtonTapped(_ sender: UIBarButtonItem) {
        SILWifiThroughputActivityLogUI.openActivityLog(from: self)
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Only start once. Returning from Activity Logs must not reset UI or restart the server.
        guard !hasStartedServer else { return }
        hasStartedServer = true

        if let portNumber: Int = Int(server_port ?? "") {
            lbl_DataLogs.text = "Waiting for client to connect..."
            if !didLogServerStart {
                didLogServerStart = true
                activityLogHelper?.logConnectionStarted(subDemo: wifiThroughputSubDemo,
                                                      transport: "UDP",
                                                      ip: ip_address ?? "",
                                                      port: server_port ?? "",
                                                      direction: "Phone Server (Download)")
            }
            udpServer.initUdpServer("", port: portNumber)
        }
    }

    private func finishTestBecauseTransferEnded() {
        finishTest(reason: "No more data received from board")
    }

    private func finishTest(reason: String) {
        guard !didFinalizeTest else { return }
        didFinalizeTest = true
        stopTimer()
        timerStart = 0

        let duration = max(SecCount, 1)
        let bandwidthVal: Float = Float((messageData.count * Int(8.388608)) / 1_000_000)
        let bandwidthPerSec = bandwidthVal / Float(duration)
        lbl_DataLogs.text = "Result :: Total Data received : \(messageData.count.byteSize) Throughput Achieved : \(bandwidthPerSec.round(to: 2)) Mbps in  :  \(duration) sec"
        activityLogHelper?.logTestAutoStopped(subDemo: wifiThroughputSubDemo, reason: reason)
        activityLogHelper?.logTestCompleted(subDemo: wifiThroughputSubDemo,
                                            totalBytes: messageData.count,
                                            durationSec: duration,
                                            avgMbps: bandwidthPerSec)
        updateTable(bandWidht: 0)
        udpServer.connectionClose()
    }

    private func stopTimer() {
        timer.invalidate()
    }
}

extension SILUDPServerViewController {
    
    func updateTable(bandWidht: Float){
        let testre =   SILWifiThroughputResult(wifiSender: .wifiEFRToPhone, wifiTestType: .wifiNone, wifiValueInBits: Int(bandWidht))
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.udpWifiSpeedGaugeView.updateView(throughputResult: testre)
            self.transerTableView.reloadData()
            self.scrollToBottom()
        }
    }
    
    func scrollToBottom(){
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let rowCount = self.transerTableView.numberOfRows(inSection: 0)
            guard rowCount > 0 else { return }
            let indexPath = IndexPath(row: rowCount - 1, section: 0)
            self.transerTableView.scrollToRow(at: indexPath, at: .bottom, animated: true)
        }
    }
    
    func numberOfSections(in tableView: UITableView) -> Int {
          return 1
      }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return dataTransferSpeedArray.count
    }
    
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = transerTableView.dequeueReusableCell(withIdentifier: "SILTransferTableViewCell", for: indexPath) as! SILTransferTableViewCell
        cell.updateAPCell(cellData: dataTransferSpeedArray[indexPath.row])
        return cell
    }
    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return UITableView.automaticDimension
    }
    
    func tableView(_ tableView: UITableView, estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
        return 200
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {

    }

    //MARK: - IUdpServer
    func onReceiveDataSuccess(_ sendedTxt: String, totalTime totaltime: Int) {
        
    }
    
    func onReceiveDataError(_ err: any Error) {
        activityLogHelper?.logConnectionFailed(error: err.localizedDescription, retryOffered: false)
    }

    func onDidReadDataSuccess(_ data: Data) {
        guard !didFinalizeTest else { return }

        if timerStart == 0{
            self.timerStart = 1
            activityLogHelper?.logConnectionEstablished(subDemo: wifiThroughputSubDemo,
                                                        transport: "UDP",
                                                        ip: ip_address,
                                                        port: server_port)
            activityLogHelper?.logTestStarted(subDemo: wifiThroughputSubDemo,
                                              ip: ip_address ?? "",
                                              port: server_port ?? "")
            previousIntervalBytes = 0
            
            self.timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true, block: { [weak self] (_) in
                guard let self = self, !self.didFinalizeTest else { return }
                let totalBytes = self.messageData.count
                let intervalBytes = max(0, totalBytes - self.previousIntervalBytes)
                self.previousIntervalBytes = totalBytes

                // Board typically stops sending around ~25s. Empty intervals are expected;
                // don't add them to the table, and end the test after two consecutive zeros.
                if intervalBytes == 0 {
                    self.speedZeroCount += 1
                    if totalBytes > 0, self.speedZeroCount >= 2 {
                        self.finishTestBecauseTransferEnded()
                    }
                    return
                }
                self.speedZeroCount = 0

                self.SecCount = self.SecCount+1
                let bandwidthMbps = Float((Float(intervalBytes) * 8.388608) / 1_000_000)
                
                let dataTransferSpeedDic = [
                    "Inteval": "\(self.SecCount - 1) - \(self.SecCount) Sec",
                    "Transfer": intervalBytes.byteSize,
                    "Bandwidth": "\(bandwidthMbps.round(to: 2)) Mbits/sec"
                ]

                self.dataTransferSpeedArray.append(dataTransferSpeedDic)
               
    
                self.lbl_DataLogs.text =  "Test in progress. Total data received :\(self.messageData.count.byteSize)"
                self.updateTable(bandWidht: bandwidthMbps)
                self.activityLogHelper?.logLiveThroughput(subDemo: self.wifiThroughputSubDemo,
                                                          intervalSec: self.SecCount,
                                                          intervalBytes: intervalBytes,
                                                          bandwidthMbps: bandwidthMbps,
                                                          totalBytes: totalBytes)
            })
            
        }
        messageData.append(data)
        
    }
    
    func udpSocketDidClose(_ error: any Error) {
        if didFinalizeTest {
            SecCount = 0
            timerStart = 0
            speedZeroCount = 0
            messageData = NSMutableData()
            return
        }
        messageData = NSMutableData()
        self.updateTable(bandWidht: 0)
        SecCount = 0
        self.speedZeroCount = 0
        self.timerStart = 0
        stopTimer()
        didFinalizeTest = true
    }
}
