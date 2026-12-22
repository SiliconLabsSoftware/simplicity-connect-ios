//
//  SILTCPServerViewController.swift
//  BlueGecko
//
//  Created by Subhojit Mandal on 09/08/24.
//  Copyright © 2024 SiliconLabs. All rights reserved.
//

import UIKit

class SIL_TLS_Tx_ViewController: UIViewController,ITLS_TxServer, UITableViewDelegate, UITableViewDataSource, SILWifiThroughputLoggingViewController{

    
    @IBOutlet weak var lbl_Data_Logs: UILabel!

    @IBOutlet weak var lbl_status: UILabel!
    @IBOutlet weak var transerTableView: UITableView!
    @IBOutlet weak var wifiSpeedGaugeView: SILWifiThroughputGaugeView!
    
    var ip_address: String? = ""
    var server_port: String? = ""
    
    var TLS_TX_RX: String = ""
  
    var  tcpServer = TLS_Tx.sharedInstance()
    
    var messageData = NSMutableData()
    
    var timerStart = 0
    
    var timer = Timer()
    
    var SecCount = 0
    
    var dataTransferSpeedArray: [[String: String]] = []

    var activityLogHelper: SILWifiThroughputActivityLogHelper?
    var wifiThroughputSubDemo: SILWifiThroughputDemoConfiguration.SubDemo = .tlsDownload
    private var didLogServerStart = false
    private var previousIntervalBytes = 0
    private var didFinalizeTest = false
    private var speedZeroCount = 0
    private let maxTestDurationSeconds = 30

    private var resolvedSubDemo: SILWifiThroughputDemoConfiguration.SubDemo {
        TLS_TX_RX == "DOWNLOAD" ? .tlsDownload : .tlsUpload
    }

    private var tlsModeLabel: String {
        TLS_TX_RX == "DOWNLOAD" ? "TLS Download" : "TLS Upload"
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        addRedLineBelowNavigationBar()
        wifiThroughputSubDemo = resolvedSubDemo
      if TLS_TX_RX == "DOWNLOAD" {
          setLeftAlignedTitle("TLS Download")
      }else if TLS_TX_RX == "UPLOAD" {
          setLeftAlignedTitle("TLS Upload")
      }

        tcpServer.setDelegateI_TLS_TxServer(self)
        transerTableView.backgroundColor = UIColor.clear
        transerTableView.delegate = self
        transerTableView.dataSource =  self
        transerTableView.showsVerticalScrollIndicator = false
        transerTableView.showsHorizontalScrollIndicator = false
        dataTransferSpeedArray = []
        
        lbl_Data_Logs.text = "Waiting for client to connect..."
        SILWifiThroughputActivityLogUI.configureBarButton(on: self, action: #selector(activityLogBarButtonTapped(_:)))
        startSrerver()
        
        
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.tabBarController?.hideTabBarAndUpdateFrames()
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // Keep transfer alive when pushing Activity Logs; only tear down on real exit.
        guard isMovingFromParent || isBeingDismissed else { return }
        activityLogHelper?.logTestStopped(subDemo: wifiThroughputSubDemo, reason: "User navigated back")
        stopTimer()
        closeServer()
    }

    @objc private func activityLogBarButtonTapped(_ sender: UIBarButtonItem) {
        SILWifiThroughputActivityLogUI.openActivityLog(from: self)
    }
    
    func closeServer(){
        
        tcpServer.closeSocket()

    }
    
    func startSrerver(){
        if !didLogServerStart {
            didLogServerStart = true
            activityLogHelper?.logTLSServerStarted(ip: ip_address ?? "",
                                                  port: server_port ?? "",
                                                  mode: tlsModeLabel)
            activityLogHelper?.logConnectionStarted(subDemo: wifiThroughputSubDemo,
                                                  transport: "TLS",
                                                  ip: ip_address ?? "",
                                                  port: server_port ?? "",
                                                  direction: TLS_TX_RX == "DOWNLOAD" ? "Phone Server (Download)" : "Phone → Server (Upload)")
        }
        tcpServer.creatrCerver()

    }

    private func stopTimer() {
        timer.invalidate()
    }

    private func finishTest(reason: String) {
        guard !didFinalizeTest else { return }
        didFinalizeTest = true
        stopTimer()
        timerStart = 0

        let duration = max(SecCount, 1)
        let bandwidth: Float = Float((messageData.count * Int(8.388608)) / 1_000_000).round(to: 2)
        let bandwidthPerSec = bandwidth / Float(duration)

        if TLS_TX_RX == "DOWNLOAD" {
            lbl_Data_Logs.text = "Result :: Total Data received : \(messageData.count.byteSize) Throughput Achieved : \(bandwidthPerSec.round(to: 2)) Mbps in  :  \(duration) sec"
        } else {
            lbl_Data_Logs.text = "Result :: Total Data Transferred : \(messageData.count.byteSize) Throughput Achieved : \(bandwidthPerSec.round(to: 2)) Mbps in  :  \(duration) sec"
        }
        activityLogHelper?.logTestAutoStopped(subDemo: wifiThroughputSubDemo,
                                              reason: reason)
        activityLogHelper?.logTestCompleted(subDemo: wifiThroughputSubDemo,
                                            totalBytes: messageData.length,
                                            durationSec: duration,
                                            avgMbps: bandwidthPerSec)
        updateTable(bandWidht: 0)
        closeServer()
    }


    func onDidAcceptNewSocket(_ newSocket: GCDAsyncSocket!) {
       
        lbl_Data_Logs.text = "Did connect with client"
        
    }
    
    func onDidConnect(toHost host: String!, port: UInt16) {
        
        lbl_Data_Logs.text = "Did connect with client with IP :\(String(describing: host)) to Port :\(port)"
        activityLogHelper?.logClientConnected(host: host ?? "", port: port)
        activityLogHelper?.logConnectionEstablished(subDemo: wifiThroughputSubDemo,
                                                    transport: "TLS",
                                                    ip: host,
                                                    port: "\(port)")
    }
    
    func onDidRead(_ data: Data!, withTag tag: Int) {
        guard !didFinalizeTest else { return }
        
        if TLS_TX_RX == "DOWNLOAD" {
            
            if timerStart == 0{
                
                
                self.timerStart = 1
                activityLogHelper?.logTestStarted(subDemo: wifiThroughputSubDemo,
                                                  ip: ip_address ?? "",
                                                  port: server_port ?? "")
                previousIntervalBytes = 0
                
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
                    let dataTransferSpeedDic = [
                        "Inteval": "\(self.SecCount - 1) - \(self.SecCount) Sec",
                        "Transfer": intervalBytes.byteSize,
                        "Bandwidth": "\(bandwidthMbps.round(to: 2)) Mbits/sec"
                    ]
                    
                    self.dataTransferSpeedArray.append(dataTransferSpeedDic)
                    
                    
                    self.lbl_Data_Logs.text =  "Test in progress. Total data received :\(self.messageData.count.byteSize)"
                    
                    self.updateTable(bandWidht: bandwidthMbps)
                    self.activityLogHelper?.logLiveThroughput(subDemo: self.wifiThroughputSubDemo,
                                                              intervalSec: self.SecCount,
                                                              intervalBytes: intervalBytes,
                                                              bandwidthMbps: bandwidthMbps,
                                                              totalBytes: totalBytes)
                })
                
            }
            messageData.append(data!)
        }
    }
    
    func onSocketDidDisconnectWithError(_ err: (any Error)!) {
        if didFinalizeTest {
            SecCount = 0
            timerStart = 0
            messageData = NSMutableData()
            return
        }

        if messageData.length == 0{
           
            stopTimer()
            activityLogHelper?.logConnectionFailed(error: err?.localizedDescription ?? "TLS connection error",
                                                   retryOffered: false)
            let alertController = UIAlertController(title: "Alert!", message: "TLS connection Error! Please Try again.", preferredStyle: .alert)

            let cancelAction = UIAlertAction(title: "Ok", style: .cancel, handler: nil)
            alertController.addAction(cancelAction)

            self.present(alertController, animated: true, completion: nil)
            
        }else{
            
            let Bandwidth : Float = Float((messageData.count*Int(8.388608))/1000000).round(to: 2)
            let duration = max(SecCount, 1)
            let bandwidthPerSec = Bandwidth/Float(duration)

            if TLS_TX_RX == "DOWNLOAD" {
                lbl_Data_Logs.text = "Result :: Total Data received : \(messageData.count.byteSize) Throughput Achieved : \(bandwidthPerSec.round(to: 2)) Mbps in  :  \(duration) sec"
            }else if TLS_TX_RX == "UPLOAD" {
                lbl_Data_Logs.text = "Result :: Total Data Transferred : \(messageData.count.byteSize) Throughput Achieved : \(bandwidthPerSec.round(to: 2)) Mbps in  :  \(duration) sec"
            }
            activityLogHelper?.logTestCompleted(subDemo: wifiThroughputSubDemo,
                                                totalBytes: messageData.length,
                                                durationSec: duration,
                                                avgMbps: bandwidthPerSec)
            didFinalizeTest = true
            SecCount = 0
            timerStart = 0
            stopTimer()
            messageData = NSMutableData()
            self.updateTable(bandWidht: 0)
            closeServer()
        }
    }
    
    func onDidWriteData(withTag tag: Int) {
        guard !didFinalizeTest else { return }

        if messageData.length == 0{
            self.lbl_Data_Logs.text = "Connection established ...."
            activityLogHelper?.logConnectionEstablished(subDemo: wifiThroughputSubDemo,
                                                        transport: "TLS",
                                                        ip: ip_address,
                                                        port: server_port)
        }
        
        if TLS_TX_RX == "UPLOAD" {
            self.SendData()
        }
        
    }
    
    func onConnectionSucess() {
        guard !didFinalizeTest else { return }

        if messageData.length == 0{
            DispatchQueue.main.async {
                self.lbl_Data_Logs.text = "Connection established ...."
            }
            activityLogHelper?.logConnectionEstablished(subDemo: wifiThroughputSubDemo,
                                                        transport: "TLS",
                                                        ip: ip_address,
                                                        port: server_port)
        }
        
        if TLS_TX_RX == "UPLOAD" {
            self.SendData()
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
                     let dataTransferSpeedDic = [
                         "Inteval": "\(self.SecCount - 1) - \(self.SecCount) Sec",
                         "Transfer": intervalBytes.byteSize,
                         "Bandwidth": "\(bandwidthMbps.round(to: 2)) Mbits/sec"
                     ]
                     
                     self.dataTransferSpeedArray.append(dataTransferSpeedDic)
                     
                     
                     self.lbl_Data_Logs.text =  "Test in progress. Total data sent :\(self.messageData.count.byteSize)"
                     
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
           
           let dataToSend = randomBytes(length: 1370)
           
           messageData.append(dataToSend!)
          
           tcpServer.write(dataToSend!)
           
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

extension SIL_TLS_Tx_ViewController {
    
    func updateTable(bandWidht: Float){
        let sender: SILWiFiThroughputTestDirection = TLS_TX_RX == "DOWNLOAD" ? .wifiEFRToPhone : .wifiPhoneToEFR
        let testre = SILWifiThroughputResult(wifiSender: sender, wifiTestType: .wifiNone, wifiValueInBits: Int(bandWidht))
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.wifiSpeedGaugeView.updateView(throughputResult: testre)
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
