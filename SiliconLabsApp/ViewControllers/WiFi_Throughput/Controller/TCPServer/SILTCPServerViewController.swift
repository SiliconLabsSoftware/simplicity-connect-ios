//
//  SILTCPServerViewController.swift
//  BlueGecko
//
//  Created by Subhojit Mandal on 09/08/24.
//  Copyright © 2024 SiliconLabs. All rights reserved.
//

import UIKit

class SILTCPServerViewController: UIViewController,ITcpServer, UITableViewDelegate, UITableViewDataSource, SILWifiThroughputLoggingViewController{
    @IBOutlet weak var lbl_Data_Logs: UILabel!

    @IBOutlet weak var lbl_status: UILabel!
    @IBOutlet weak var transerTableView: UITableView!
    @IBOutlet weak var wifiSpeedGaugeView: SILWifiThroughputGaugeView!
    
    
    //var network_Obj: TCPServer?
    var ip_address: String? = ""
    var server_port: String? = ""
    var  tcpServer = TCPServer.sharedInstance()
    
    var messageData = NSMutableData()
    
    var timerStart = 0
    
    var timer = Timer()
    
    var SecCount = 0
    
    var dataTransferSpeedArray: [[String: String]] = []

    var activityLogHelper: SILWifiThroughputActivityLogHelper?
    var wifiThroughputSubDemo: SILWifiThroughputDemoConfiguration.SubDemo = .tcpDownload
    private var didLogServerStart = false
    private var previousIntervalBytes = 0
    private var didFinalizeTest = false
    private var speedZeroCount = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        addRedLineBelowNavigationBar()
        setLeftAlignedTitle("TCP Download")

        tcpServer.setDelegateI(self)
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

    private func stopTimer() {
        timer.invalidate()
    }

    private func finishTestBecauseTransferEnded() {
        guard !didFinalizeTest else { return }
        didFinalizeTest = true
        stopTimer()
        timerStart = 0

        let duration = max(SecCount, 1)
        let bandwidth: Float = Float(Float((messageData.count * Int(8.388608)) / 1_000_000).round(to: 2))
        let bandwidthPerSec = bandwidth / Float(duration)
        lbl_Data_Logs.text = "Result :: Total Data received : \(messageData.count.byteSize) Throughput Achieved : \(bandwidthPerSec.round(to: 2)) Mbps in  :  \(duration) sec"
        activityLogHelper?.logTestAutoStopped(subDemo: wifiThroughputSubDemo, reason: "No more data received from board")
        activityLogHelper?.logTestCompleted(subDemo: wifiThroughputSubDemo,
                                            totalBytes: messageData.length,
                                            durationSec: duration,
                                            avgMbps: bandwidthPerSec)
        updateTable(bandWidht: 0)
        closeServer()
    }
    
    func startSrerver(){
        if !didLogServerStart {
            didLogServerStart = true
            activityLogHelper?.logConnectionStarted(subDemo: wifiThroughputSubDemo,
                                                  transport: "TCP",
                                                  ip: ip_address ?? "",
                                                  port: server_port ?? "",
                                                  direction: "Phone Server (Download)")
        }
        tcpServer.creatrCerver()

    }


    func onDidAcceptNewSocket(_ newSocket: GCDAsyncSocket!) {
       
        lbl_Data_Logs.text = "Did connect with client"
        
    }
    
    func onDidConnect(toHost host: String!, port: UInt16) {
        
        lbl_Data_Logs.text = "Did connect with client with IP :\(String(describing: host)) to Port :\(port)"
        activityLogHelper?.logClientConnected(host: host ?? "", port: port)
        activityLogHelper?.logConnectionEstablished(subDemo: wifiThroughputSubDemo,
                                                    transport: "TCP",
                                                    ip: host,
                                                    port: "\(port)")
    }
    
    func onDidRead(_ data: Data!, withTag tag: Int) {
        guard !didFinalizeTest else { return }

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
    
    func onSocketDidDisconnectWithError(_ err: (any Error)!) {
        if didFinalizeTest {
            SecCount = 0
            timerStart = 0
            messageData = NSMutableData()
            return
        }

        if messageData.length == 0{
           
            stopTimer()
            activityLogHelper?.logConnectionFailed(error: err?.localizedDescription ?? "TCP connection error",
                                                   retryOffered: false)
            let alertController = UIAlertController(title: "Alert!", message: "TCP connection Error! Please Try again.", preferredStyle: .alert)

            let cancelAction = UIAlertAction(title: "Ok", style: .cancel, handler: nil)
            alertController.addAction(cancelAction)

            self.present(alertController, animated: true, completion: nil)
            
        }else{
            
            let Bandwidth : Float = Float(Float((messageData.count*Int(8.388608))/1000000).round(to: 2))
            let duration = max(SecCount, 1)
            let bandwidthPerSec = Bandwidth/Float(duration)

            lbl_Data_Logs.text = "Result :: Total Data received : \(messageData.count.byteSize) Throughput Achieved : \(bandwidthPerSec.round(to: 2)) Mbps in  :  \(duration) sec"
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
       
    }

}

extension SILTCPServerViewController {
    
    func updateTable(bandWidht: Float){
     let testre =   SILWifiThroughputResult(wifiSender: .wifiEFRToPhone, wifiTestType: .wifiNone, wifiValueInBits: Int(bandWidht))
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
