//
//  WifiThroughputVC.swift
//  BlueGecko
//
//  Created by Subhojit Mandal on 06/08/24.
//  Copyright © 2024 SiliconLabs. All rights reserved.
//

import UIKit

class WifiThroughputVC: UIViewController, ITcpClient, UITableViewDelegate, UITableViewDataSource, SILWifiThroughputLoggingViewController {
    
    @IBOutlet weak var lbl_DataLogs: UILabel!
    
    @IBOutlet weak var transerTableView: UITableView!

    @IBOutlet weak var showAlert: UIView!
    
    var messageData = NSMutableData()
    
    var  tcp = TcpClient.sharedInstance()!
    
    var timerStart = 0
    
    var timer = Timer()
    
    var SecCount = 0
    
    var ip_address: String? = ""
    var server_port: String? = ""
    
    var dataTransferSpeedArray: [[String: String]] = []
    @IBOutlet weak var wifiSpeedGaugeView: SILWifiThroughputGaugeView!

    var activityLogHelper: SILWifiThroughputActivityLogHelper?
    var wifiThroughputSubDemo: SILWifiThroughputDemoConfiguration.SubDemo = .tcpUpload
    private var didLogConnectionStart = false
    private var previousIntervalBytes = 0
    /// Prevents reconnecting when returning from Activity Logs (viewDidAppear fires again).
    private var hasStartedConnection = false
    private var didFinalizeTest = false
    private var speedZeroCount = 0
    private let maxTestDurationSeconds = 30

    override func viewDidLoad() {
        super.viewDidLoad()
        addRedLineBelowNavigationBar()
        setLeftAlignedTitle("TCP Upload")
        showAlert.isHidden = true
        tcp.setDelegate_I(self)
        transerTableView.backgroundColor = UIColor.clear
        transerTableView.delegate = self
        transerTableView.dataSource =  self
        transerTableView.showsVerticalScrollIndicator = false
        transerTableView.showsHorizontalScrollIndicator = false
        dataTransferSpeedArray = []
        SILWifiThroughputActivityLogUI.configureBarButton(on: self, action: #selector(activityLogBarButtonTapped(_:)))
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.tabBarController?.hideTabBarAndUpdateFrames()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Only start once. Returning from Activity Logs must not reopen TCP mid-test.
        guard !hasStartedConnection else { return }
        hasStartedConnection = true
        lbl_DataLogs.text = "Connecting to server ...."
        logConnectionStartedIfNeeded()
        ConnectServer()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard isMovingFromParent || isBeingDismissed else { return }
        activityLogHelper?.logTestStopped(subDemo: wifiThroughputSubDemo, reason: "User navigated back")
        stopTimer()
        tcp.asyncSocket?.disconnect()
    }

    @objc private func activityLogBarButtonTapped(_ sender: UIBarButtonItem) {
        SILWifiThroughputActivityLogUI.openActivityLog(from: self)
    }

    private func logConnectionStartedIfNeeded() {
        guard !didLogConnectionStart else { return }
        didLogConnectionStart = true
        activityLogHelper?.logConnectionStarted(subDemo: wifiThroughputSubDemo,
                                                transport: "TCP",
                                                ip: ip_address ?? "",
                                                port: server_port ?? "",
                                                direction: "Phone → Server (Upload)")
    }

    func ConnectServer(){
        if let port = Int(server_port ?? "5000"){
            tcp.openTcpConnection(ip_address, port: port)
        }
    }
    
    @IBAction func yesBtn(_ sender: UIButton) {
        showAlert.isHidden = true
        didFinalizeTest = false
        activityLogHelper?.logRetrySelected()
        ConnectServer()
    }
    @IBAction func cancelBtn(_ sender: UIButton) {
        showAlert.isHidden = true
        activityLogHelper?.logRetryCancelled()
        self.navigationController?.popViewController(animated: true)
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
                 
                   self.lbl_DataLogs.text =  "Test in progress. Total data sent :\(self.messageData.count.byteSize)"
                   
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
           
           let dataToSend = randomBytes(length: 10240)
           
           messageData.append(dataToSend!)
          
           tcp.write(dataToSend)
        
    }

    private func finishTest(reason: String) {
        guard !didFinalizeTest else { return }
        didFinalizeTest = true
        stopTimer()
        timerStart = 0

        let duration = max(SecCount, 1)
        let bandwidth: Float = Float(Float((messageData.count * Int(8.388608)) / 1_000_000).round(to: 2))
        let bandwidthPerSec = bandwidth / Float(duration)
        lbl_DataLogs.text = "Total Data Transferred : \(messageData.count.byteSize) Throughput Achieved : \(bandwidthPerSec.round(to: 2)) Mbps in  :  \(duration) sec"
        activityLogHelper?.logTestAutoStopped(subDemo: wifiThroughputSubDemo,
                                              reason: reason)
        activityLogHelper?.logTestCompleted(subDemo: wifiThroughputSubDemo,
                                            totalBytes: messageData.length,
                                            durationSec: duration,
                                            avgMbps: bandwidthPerSec)
        updateTable(bandWidht: 0)
        tcp.asyncSocket?.disconnect()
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
    
    func onSendDataSuccess(_ sendedTxt: String!) {
        guard !didFinalizeTest else { return }

        if messageData.length == 0{
            lbl_DataLogs.text = "Connection established ...."
            activityLogHelper?.logConnectionEstablished(subDemo: wifiThroughputSubDemo,
                                                        transport: "TCP",
                                                        ip: ip_address,
                                                        port: server_port)
        }
        self.SendData()        
    }
    
    func onReciveData(_ recivedTxt: String!) {
        
    }
    
    func onConnectionError(_ err: (any Error)!) {
        if didFinalizeTest {
            SecCount = 0
            timerStart = 0
            messageData = NSMutableData()
            return
        }

        if messageData.length == 0{
           
            stopTimer()
            showAlert.isHidden = false
            activityLogHelper?.logConnectionFailed(error: err?.localizedDescription ?? "TCP connection failed",
                                                   retryOffered: true)
           
        }else{
            
            let Bandwidth : Float = Float(Float((messageData.count*Int(8.388608))/1000000).round(to: 2))
            let duration = max(SecCount, 1)
            let bandwidthPerSec = Bandwidth/Float(duration)

            lbl_DataLogs.text = "Total Data Transferred : \(messageData.count.byteSize) Throughput Achieved : \(bandwidthPerSec.round(to: 2)) Mbps in  :  \(duration) sec"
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
        }
    }
    
    func onConnectionSucess() {
        guard !didFinalizeTest else { return }

        if tcp.asyncSocket?.isConnected == true {
            SendData()
        } else {
             let alertController = UIAlertController(title: "Alert!", message: "Failed to establish TCP connection. Do you want to retry ?", preferredStyle: .alert)

             let RetryAction = UIAlertAction(title: "Yes", style: .default, handler: { [weak self] _ in
                 guard let self = self else { return }
                 self.didFinalizeTest = false
                 self.activityLogHelper?.logRetrySelected()
                 self.ConnectServer()
             })
             let cancelAction = UIAlertAction(title: "Cancel", style: .default, handler: { [weak self] _ in
                 self?.activityLogHelper?.logRetryCancelled()
                 self?.navigationController?.popViewController(animated: true)
             })
            
             alertController.addAction(RetryAction)
             alertController.addAction(cancelAction)

             self.present(alertController, animated: true, completion: nil)
             activityLogHelper?.logConnectionFailed(error: "Failed to establish TCP connection",
                                                    retryOffered: true)
         }
    }

    func updateCounting(){
    
    }
    
 
    
}

extension WifiThroughputVC {
    
    func updateTable(bandWidht: Float){
        let testre =   SILWifiThroughputResult(wifiSender: .wifiPhoneToEFR, wifiTestType: .wifiNone, wifiValueInBits: Int(bandWidht))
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

extension Int {
    var byteSize: String {
        return ByteCountFormatter().string(fromByteCount: Int64(self))
    }
}

extension Float {
    var byteSize: String {
        return ByteCountFormatter().string(fromByteCount: Int64(self))
    }
}
extension Float {
    func round(to places: Int) -> Float {
        let divisor = pow(10.0, Float(places))
        return (Float(self) * divisor).rounded() / divisor
    }
}
