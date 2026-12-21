//
//  SILWifiOTAConfigViewController..swift
//  BlueGecko
//
//  Created by Subhojit Mandal on 22/02/24.
//  Copyright © 2024 SiliconLabs. All rights reserved.
//

import UIKit
import SVProgressHUD


protocol SILWifiOTAConfigViewControllerDelegate {
 
    func didDismissSILWifiOTAConfigViewController()
}
//SILWifiOTAFileTranferViewControllerDelegate
class SILWifiOTAConfigViewController: UIViewController, WYPopoverControllerDelegate {

    @IBOutlet weak var lbl_IP_Address: UILabel!
    
    @IBOutlet weak var txtFld_ServerPort: UITextField!
    
    @IBOutlet weak var btn_FilePicker: UIButton!
    
    @IBOutlet weak var btn_cancel: UIButton!
    
    @IBOutlet weak var btn_StartUpdate: UIButton!
    
    private var devicePopoverController: WYPopoverController?
    private(set) var pendingTransferViewController: SILWifiOTAFileTranferViewController?
    var progressViewModel: SILOTAProgressViewModel?
    var popoverViewController: SILPopoverViewController?
    var silCentralManager: SILCentralManager?
    weak var peripheral: CBPeripheral?
    var progressViewController: SILOTAProgressViewController?
    let getIPAddressObj = SILGetIPAddress.sharedInstance()
    var delegate: SILWifiOTAConfigViewControllerDelegate?

    private let activityLogHelper = SILWifiOTAActivityLogHelper()
    private var didEndSession = false
    var isActivityLogSessionActive: Bool { activityLogHelper.isSessionActive }

    func dismissNestedTransferPopoverIfPresent(completion: @escaping () -> Void) {
        guard devicePopoverController != nil else {
            completion()
            return
        }
        devicePopoverController?.dismissPopover(animated: true)
        devicePopoverController = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: completion)
    }

    func restoreTransferPopoverIfNeeded() {
        guard let transferViewController = pendingTransferViewController,
              devicePopoverController == nil,
              let popover = WYPopoverController(contentViewController: transferViewController) else {
            return
        }
        popover.delegate = self
        transferViewController.devicePopoverController = popover
        devicePopoverController = popover
        popover.presentPopoverAsDialog(animated: true)
    }

    func clearPendingTransferViewController() {
        pendingTransferViewController = nil
        devicePopoverController = nil
    }

    var file_Url: URL?
    var file_name: String? = ""
    var fileData: Data?
    var fileLenth: Int = 0
    var ipAddress: String = ""
    
    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
    }
    
    init() {
        super.init(nibName: "SILWifiOTAConfigViewController", bundle: nil)
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()

        let tap = UITapGestureRecognizer(target: self, action: #selector(self.dismissKeyboard))
            view.addGestureRecognizer(tap)

        ipAddress = getIPAddressObj.getIPAddresses(toDo: true)

        activityLogHelper.startSession()
        activityLogHelper.logDemoStarted()

        title = SILWifiOTADemoConfiguration.demoLabel
        setupActivityLogBarButton()
        syncPopoverNavigationContentSize()

        self.setupTextLabels()
        self.setupTextView()
        // Add observer for wifi network check
        NotificationCenter.default.addObserver(self, selector: #selector(SILWifiOTAConfigViewController.networkStatusChanged(_:)), name: Notification.Name(rawValue: ReachabilityStatusChangedNotification), object: nil)
        Reachability().monitorReachabilityChanges()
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

    func presentActivityLogFromTransfer() {
        dismissNestedTransferPopoverIfPresent { [weak self] in
            self?.openActivityLog()
        }
    }

    static var popoverNavigationContentSize: CGSize {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let width: CGFloat = isPad ? 540 : 346
        let contentHeight: CGFloat = isPad ? 450 : 390
        return CGSize(width: width, height: contentHeight + 44)
    }

    private func syncPopoverNavigationContentSize() {
        navigationController?.preferredContentSize = Self.popoverNavigationContentSize
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        syncPopoverNavigationContentSize()
        guard navigationController?.topViewController === self else { return }
        restoreTransferPopoverIfNeeded()
    }

    func tearDownSessionIfNeeded(reason: String, logStopped: Bool = true) {
        guard !didEndSession else { return }
        didEndSession = true
        if logStopped {
            activityLogHelper.logDemoStopped()
        }
        activityLogHelper.endSession(reason: reason)
    }

    @objc func dismissKeyboard() {
        txtFld_ServerPort.resignFirstResponder()
    }
    
    override var preferredContentSize: CGSize {
        get {
            if UIDevice.current.userInterfaceIdiom == .pad {
                return CGSize(width: 540, height: 450)
            } else {
                return CGSize(width: 346, height: 390)
            }
        }
        set {
            super.preferredContentSize = newValue
        }
    }
    
    // MARK: - Setup Methods
    
    func setupTextLabels() {
        
        btn_cancel.layer.cornerRadius = 8
        btn_cancel.setupOutlineButton()
        btn_cancel.layer.borderWidth = 2.0
        btn_cancel.layer.borderColor = UIColor.appPrimaryBrand.cgColor
        btn_cancel.layer.masksToBounds = true
        btn_StartUpdate.layer.cornerRadius = 8
        
        btn_FilePicker.backgroundColor = .clear
        btn_FilePicker.layer.cornerRadius = 6
        btn_FilePicker.layer.borderWidth = 1.0
        btn_FilePicker.layer.borderColor = UIColor.sil_boulder().cgColor
        btn_FilePicker.layer.masksToBounds = true
        btn_FilePicker.contentEdgeInsets = UIEdgeInsets(top: 0, left: 5, bottom: 0, right: 5)
        
        txtFld_ServerPort.borderStyle = .none
        txtFld_ServerPort.layer.cornerRadius = 6
        txtFld_ServerPort.layer.borderWidth = 1.0
        txtFld_ServerPort.layer.borderColor = UIColor.sil_boulder().cgColor
        txtFld_ServerPort.layer.masksToBounds = true
        let portLeftPadding = UIView(frame: CGRect(x: 0, y: 0, width: 8, height: 1))
        txtFld_ServerPort.leftView = portLeftPadding
        txtFld_ServerPort.leftViewMode = .always
        
        let ip = ipAddress
        if ip == "0.0.0.0"{
             lbl_IP_Address.text = ip
        }else{
            lbl_IP_Address.text = ip
        }
    }
    
    func setupTextView() {
        self.txtFld_ServerPort.delegate = self
    }
    
    func adjustUITextViewHeight(textView : UITextView) {
        textView.translatesAutoresizingMaskIntoConstraints = true
        textView.sizeToFit()
        textView.isScrollEnabled = false
    }
    
    private func showWifiDisabledAlert() {
        let message = "Please check your Wi-Fi connection to use Wi-Fi OTA Demo"
        self.alertWithOKButton(title: "Wi-Fi Disabled", message: message, completion: { _ in
            self.activityLogHelper.logWifiDisabled()
            self.tearDownSessionIfNeeded(reason: "wifi_disabled", logStopped: false)
            self.delegate?.didDismissSILWifiOTAConfigViewController()
        })
    }
    
    @objc func networkStatusChanged(_ notification: Notification) {
        let status = Reachability().connectionStatus()
        switch status {
        case .unknown, .offline:
            showWifiDisabledAlert()
        case .online(.wwan):
            break
        case .online(.wiFi):
            break
        }
    }

    @IBAction func didPressCancelButton(_ sender: Any) {
        txtFld_ServerPort.resignFirstResponder()
        tearDownSessionIfNeeded(reason: "user_exit")
        delegate?.didDismissSILWifiOTAConfigViewController()
    }
    
    @IBAction func didPressStartUpdate(_ sender: Any) {
        txtFld_ServerPort.resignFirstResponder()
        if lbl_IP_Address.text == "0.0.0.0"{
            activityLogHelper.logValidationFailed(reason: "Could not find a valid en0/ipv4 address to initiate TCP server.")
            SVProgressHUD.showError(withStatus: "Could not find a valid en0/ipv4 address to initiate TCP server. Please connect your phone with your local network.")
        }else if txtFld_ServerPort.text!.count < 4 {
            activityLogHelper.logValidationFailed(reason: "Please enter a valid server port to initiate TCP server.")
            SVProgressHUD.showError(withStatus: "Please enter a valid server port to initiate TCP server.")
        }else if file_name == "" {
            activityLogHelper.logValidationFailed(reason: "Please select .rps file.")
            SVProgressHUD.showError(withStatus: "Please select .rps file.")
        }else{
            let ip = lbl_IP_Address.text ?? ipAddress
            let port = txtFld_ServerPort.text ?? ""
            let name = file_name ?? ""

            let transferViewController = SILWifiOTAFileTranferViewController()
            transferViewController.file_name = file_name
            transferViewController.server_port = txtFld_ServerPort.text
            transferViewController.ip_address = lbl_IP_Address.text
            transferViewController.file_path = file_Url
            transferViewController.file_length = Float(fileLenth)
            transferViewController.activityLogHelper = activityLogHelper
            transferViewController.onPresentActivityLog = { [weak self] in
                self?.presentActivityLogFromTransfer()
            }
            transferViewController.onTransferFlowEnded = { [weak self] in
                self?.clearPendingTransferViewController()
            }
            pendingTransferViewController = transferViewController
            if let port = Int32(txtFld_ServerPort.text!){
                let network_Obj = NetTest(port: port, fileData: fileData!, hostIP: ipAddress)
                transferViewController.network_Obj = network_Obj
            }
            guard let transferPopover = WYPopoverController(contentViewController: transferViewController) else {
                return
            }
            self.devicePopoverController = transferPopover
            transferPopover.delegate = self
            transferViewController.devicePopoverController = transferPopover
            transferPopover.presentPopoverAsDialog(animated: true)
        }

    }
    
    func presentOTAProgress(completion: (() -> Void)?) {
        self.progressViewModel = SILOTAProgressViewModel(peripheral: peripheral, with: silCentralManager)
        self.progressViewController = SILOTAProgressViewController(viewModel: self.progressViewModel)
        self.popoverViewController = SILPopoverViewController(nibName: nil, bundle: nil, contentViewController: self.progressViewController)
        guard let topVC = UIViewController.topViewController() else { return }
        if topVC.isKind(of: UIAlertController.self) {
            topVC.dismiss(animated: true) {
                guard let newTopVC = UIViewController.topViewController() else { return }
                newTopVC.present(self.popoverViewController!, animated: true, completion: completion)
            }
        } else {
            topVC.present(self.popoverViewController!, animated: true, completion: completion)
        }
    }
    
    func showOTAProgressForFirmwareFile(totalNumber: Int, completion: (() -> Void)?) {
        self.presentOTAProgress {
            self.progressViewModel?.totalNumberOfFiles = totalNumber
         //   self.progressViewModel?.file = file
            self.progressViewModel?.uploadingFile = true
            if let block = completion {
                block()
            }
        }
    }

    func dismissPopoverWithCompletion(completion: (() -> Void)?) {
        self.popoverViewController?.dismiss(animated: true, completion: completion)
    }

    func handleFileUploadProgress(progress: Double, uploadedBytes bytes: Int) {
        self.progressViewModel?.progressFraction = CGFloat(progress)
        self.progressViewModel?.progressBytes = bytes
    }
    
    func handleAppFileUploadCompletionForPeripheral(peripheral: CBPeripheral?, error: Error?) {
        self.progressViewModel?.uploadingFile = false
        if error == nil {
            self.progressViewModel?.finished = true
        }
    }
    
    @IBAction func select_Firmware_File(_ sender: Any) {
        self.showDocumentPickerView()
    }
    
    func showDocumentPickerView() {
        let documentPickerViewController = SILDocumentPickerViewController(documentTypes: ["public.rps"], in: .import)
        documentPickerViewController.setupDocumentPickerView()
        documentPickerViewController.delegate = self
        self.present(documentPickerViewController, animated: false, completion: nil)
    }
    
    //MARK: WYPopoverControllerDelegate
        func popoverControllerShouldDismissPopover(_ popoverController: WYPopoverController!) -> Bool {
            return false
        }
}
extension SILWifiOTAConfigViewController: UITextFieldDelegate {
    
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
    
    func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {

        // Verify all the conditions
        if let sdcTextField = textField as? TextField_Util {
            return sdcTextField.verifyFields(shouldChangeCharactersIn: range, replacementString: string)
        }
        return false
    }
}


extension SILWifiOTAConfigViewController: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        debugPrint("DID PICK")
        self.sendChosenUrl(urls: urls)
    }
    
    private func sendChosenUrl(urls: [URL]) {
        if let rpsFile = urls.first {
            
            if let filename =  urls.first?.lastPathComponent {
                file_Url = rpsFile
                do {
                    fileData = try Data(contentsOf: rpsFile)
                    fileLenth = fileData?.count ?? 0
                    print(fileLenth)
                    file_name = filename
                    self.btn_FilePicker.setTitle(filename, for: .normal)
                    activityLogHelper.logFirmwareSelected(name: filename, size: fileLenth)
                } catch {
                    print ("loading image file error")
                    activityLogHelper.logFirmwareLoadFailed(message: error.localizedDescription)
                }
            }
            
           
        }
    }
    
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        debugPrint("DID CANCEL")
        activityLogHelper.logFileSelectionCancelled()
        NotificationCenter.default.post(Notification(name: .SILIOPFileUrlChosen, object: nil, userInfo: nil))
        controller.dismiss(animated: true, completion: nil)
    }
}
