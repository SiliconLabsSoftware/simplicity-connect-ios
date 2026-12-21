//
//  SILUdpClientThroughputVC.swift
//  BlueGecko
//
//  Created by SovanDas Maity on 04/09/24.
//  Copyright © 2024 SiliconLabs. All rights reserved.
//

import UIKit

class SILUdpClientThroughputVC: UIViewController, UITableViewDelegate, UITableViewDataSource, IUdpClient, SILWifiThroughputLoggingViewController{
    
    @IBOutlet weak var lbl_DataLogs: UILabel!
    @IBOutlet weak var transerTableView: UITableView!
    @IBOutlet weak var udpWifiSpeedGaugeView: SILWifiUdpClientGaugeView!
    var dataTransferSpeedArray: [[String: String]] = []
    
    var timerStart = 0
    var timer = Timer()
    var messageData = NSMutableData()
    var SecCount = 0
    
    var ip_address: String? = ""
    var server_port: String? = ""
    
    let  udpClient = UdpClient.sharedInstance()

    var activityLogHelper: SILWifiThroughputActivityLogHelper?
    var wifiThroughputSubDemo: SILWifiThroughputDemoConfiguration.SubDemo = .udpUpload
    private var didLogConnectionStart = false
    private var previousIntervalBytes = 0
    private var hasStartedConnection = false
    private var didFinalizeTest = false
    private var speedZeroCount = 0
    private let maxTestDurationSeconds = 30

    override func viewDidLoad() {
        super.viewDidLoad()
        addRedLineBelowNavigationBar()
        
        setLeftAlignedTitle("UDP Upload")

        udpClient.setDelegate_I(self)
        
        transerTableView.backgroundColor = UIColor.clear
        transerTableView.delegate = self
        transerTableView.dataSource =  self
        transerTableView.showsVerticalScrollIndicator = false
        transerTableView.showsHorizontalScrollIndicator = false
        dataTransferSpeedArray = []
        timerStart = 0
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
        udpClient.connectionClose()
    }

    @objc private func activityLogBarButtonTapped(_ sender: UIBarButtonItem) {
        SILWifiThroughputActivityLogUI.openActivityLog(from: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Only start once. Returning from Activity Logs must not reopen UDP mid-test.
        guard !hasStartedConnection else { return }
        hasStartedConnection = true
        lbl_DataLogs.text = "Connecting to server ...."
        logConnectionStartedIfNeeded()
        ConnectServer()
    }

    private func logConnectionStartedIfNeeded() {
        guard !didLogConnectionStart else { return }
        didLogConnectionStart = true
        activityLogHelper?.logConnectionStarted(subDemo: wifiThroughputSubDemo,
                                                transport: "UDP",
                                                ip: ip_address ?? "",
                                                port: server_port ?? "",
                                                direction: "Phone → Server (Upload)")
    }

    func ConnectServer(){
        if let dataToSend = randomBytes(length: 1470) {
            let x = Int(server_port ?? "0") ?? 0
            udpClient.openUdpConnection(ip_address ?? "192.168.1.205", port: x, send: dataToSend)
        }
    }
    
    func SendData(){
        guard !didFinalizeTest else { return }
        if SecCount >= maxTestDurationSeconds {
            finishTest(reason: "30 second upload duration reached")
            return
        }

        if timerStart == 0{
            self.timerStart = 1
            activityLogHelper?.logTestStarted(subDemo: wifiThroughputSubDemo,
                                              ip: ip_address ?? "",
                                              port: server_port ?? "")
            previousIntervalBytes = 0
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                
                self.timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true, block: { [weak self] (_) in
                    guard let self = self, !self.didFinalizeTest else { return }
                    let totalBytes = self.messageData.count
                    let intervalBytes = max(0, totalBytes - self.previousIntervalBytes)
                    self.previousIntervalBytes = totalBytes

                    if intervalBytes == 0 {
                        self.speedZeroCount += 1
                        if totalBytes > 0, self.speedZeroCount >= 2 {
                            self.finishTest(reason: "No more data transferred")
                        }
                        return
                    }
                    self.speedZeroCount = 0
                    
                    self.SecCount = self.SecCount+1
                    let bandwidthMbps = Float((Float(intervalBytes) * 8.388608) / 1_000_000)
                    self.lbl_DataLogs.text =  "Test in progress. Total data Transferred :\(self.messageData.count.byteSize)"
                    
                    let dataTransferSpeedDic = [
                        "Inteval": "\(self.SecCount - 1) - \(self.SecCount) Sec",
                        "Transfer": intervalBytes.byteSize,
                        "Bandwidth": "\(bandwidthMbps.round(to: 2)) Mbits/sec"
                    ]

                    self.dataTransferSpeedArray.append(dataTransferSpeedDic)
                    self.updateTable(bandWidht: bandwidthMbps)
                    self.activityLogHelper?.logLiveThroughput(subDemo: self.wifiThroughputSubDemo,
                                                              intervalSec: self.SecCount,
                                                              intervalBytes: intervalBytes,
                                                              bandwidthMbps: bandwidthMbps,
                                                              totalBytes: totalBytes,
                                                              progressPercent: min(100, (self.SecCount * 100) / self.maxTestDurationSeconds))
                    if self.SecCount >= self.maxTestDurationSeconds {
                        self.finishTest(reason: "30 second upload duration reached")
                    }
                })
            }
        }
            let dataToSend = self.randomBytes(length: 1470)
            if let dataToSend = dataToSend {
                self.messageData.append(dataToSend)
                self.udpClient.write(dataToSend, totalTimeCount: self.SecCount)
            }
    }

    private func finishTest(reason: String) {
        guard !didFinalizeTest else { return }
        didFinalizeTest = true
        stopTimer()
        timerStart = 0

        let duration = max(SecCount, 1)
        let bandwidthVal: Float = Float((messageData.count * Int(8.388608)) / 1_000_000)
        let bandwidthPerSec = bandwidthVal / Float(duration)
        lbl_DataLogs.text = "Total Data Transferred : \(messageData.count.byteSize) Throughput Achieved : \(bandwidthPerSec.round(to: 2)) Mbps in  :  \(duration) sec"
        activityLogHelper?.logTestAutoStopped(subDemo: wifiThroughputSubDemo,
                                              reason: reason)
        activityLogHelper?.logTestCompleted(subDemo: wifiThroughputSubDemo,
                                            totalBytes: messageData.length,
                                            durationSec: duration,
                                            avgMbps: bandwidthPerSec)
        updateTable(bandWidht: 0)
        udpClient.connectionClose()
    }

    private func stopTimer() {
        timer.invalidate()
    }
    
    func randomBytes(length: Int) -> Data? {
        var data = Data(count: length)
        let result = data.withUnsafeMutableBytes {
            SecRandomCopyBytes(kSecRandomDefault, length, $0.baseAddress!)
        }
        guard result == errSecSuccess else {
            return nil
        }
        return data
    }
}

extension SILUdpClientThroughputVC {
    
    func updateTable(bandWidht: Float){
        let testre =   SILWifiThroughputResult(wifiSender: .wifiPhoneToEFR, wifiTestType: .wifiNone, wifiValueInBits: Int(bandWidht))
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

}

extension SILUdpClientThroughputVC {
    func onSendDataSuccess(_ sendedTxt: String, totalTime totaltime: Int) {
        guard !didFinalizeTest else { return }
        DispatchQueue.main.async {
            if self.messageData.length == 0{
                self.lbl_DataLogs.text = "Connection established ...."
                self.activityLogHelper?.logConnectionEstablished(subDemo: self.wifiThroughputSubDemo,
                                                                 transport: "UDP",
                                                                 ip: self.ip_address,
                                                                 port: self.server_port)
            }
        }
        self.SendData()
    }
    
    func onSendDataError(_ err: any Error) {
        activityLogHelper?.logConnectionFailed(error: err.localizedDescription, retryOffered: false)
    }
    
    func onReciveData(_ recivedTxt: String) {
        
    }
    
    func onConnectionError(_ err: any Error) {
        activityLogHelper?.logConnectionFailed(error: err.localizedDescription, retryOffered: false)
    }
    
    func onConnectionSucess(_ str: String) {
        activityLogHelper?.logConnectionEstablished(subDemo: wifiThroughputSubDemo,
                                                    transport: "UDP",
                                                    ip: ip_address,
                                                    port: server_port)
    }
    
    func udpSocketDidClose(_ error: any Error) {
        stopTimer()
        if didFinalizeTest {
            SecCount = 0
            timerStart = 0
            messageData = NSMutableData()
            return
        }

        let testre =   SILWifiThroughputResult(wifiSender: .wifiPhoneToEFR, wifiTestType: .wifiNone, wifiValueInBits: Int(00))
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
            let BandwidthVal : Float = Float((self.messageData.count*Int(8.388608))/1000000)
            let duration = max(self.SecCount, 1)
            let bandwidthPerSec = BandwidthVal/Float(duration)
            lbl_DataLogs.text = "Total Data Transferred : \(messageData.count.byteSize) Throughput Achieved : \(bandwidthPerSec.round(to: 2)) Mbps in  :  \(duration) sec"
            udpWifiSpeedGaugeView.updateView(throughputResult: testre)
            if self.messageData.length > 0 {
                self.activityLogHelper?.logTestCompleted(subDemo: self.wifiThroughputSubDemo,
                                                         totalBytes: self.messageData.length,
                                                         durationSec: duration,
                                                         avgMbps: bandwidthPerSec)
            }
            self.didFinalizeTest = true
            self.SecCount = 0
            self.timerStart = 0
            self.messageData = NSMutableData()
        }
    }
}
