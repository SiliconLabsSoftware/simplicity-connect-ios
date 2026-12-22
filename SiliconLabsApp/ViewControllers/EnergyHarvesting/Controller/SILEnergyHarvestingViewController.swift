import Foundation
import UIKit
import RxSwift
import RxCocoa
import SVProgressHUD

class SILEnergyHarvestingViewController: UIViewController, UIGestureRecognizerDelegate {
    
    @IBOutlet weak var chartView: SILEHGraphView!
    @IBOutlet weak var deviceName: UILabel!
    @IBOutlet weak var uuidLabel: UILabel!
    @IBOutlet weak var voltageLabel: UILabel!
    @IBOutlet weak var currentTimeLabel: UILabel!
    @IBOutlet weak var timeDifferanceLabel: UILabel!
    @IBOutlet weak var rssiLabel: UILabel!
        
    private let viewModel = SILEHGraphViewModel()
    private var disposeBag = DisposeBag()
        
    private var voltageTimer: Timer?
    var energyHarvestingViewModelOBj: SILEnergyHarvestingViewModel!
    private var activityLogHelper: SILEnergyHarvestingActivityLogHelper?
    private var didTearDown = false
    
    override func viewDidLoad() {
        super.viewDidLoad()
        setLeftAlignedTitle("Energy Harvesting")
        setupActivityLogBarButton()

        let helper = SILEnergyHarvestingActivityLogHelper()
        helper.startSession()
        helper.logDemoStarted()
        activityLogHelper = helper

        energyHarvestingViewModelOBj = SILEnergyHarvestingViewModel(delegate: self,
                                                                    activityLogHelper: helper)
        subscribeChartToViewModel()
        setupScanningAction()
        resetGraphState()
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        addRedLineBelowNavigationBar()
        navigationController?.navigationBar.tintColor = .white
        navigationController?.tabBarController?.hideTabBarAndUpdateFrames()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        chartView.scrollToLatestData()
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // Only stop scanning / tear down when leaving the demo — not when pushing Activity Log.
        guard isMovingFromParent || isBeingDismissed else { return }
        tearDown()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isMovingFromParent || isBeingDismissed {
            tearDown()
        }
    }

    private func tearDown(endReason: String = "user_exit") {
        guard !didTearDown else { return }
        didTearDown = true

        viewModel.isScanning.accept(false)
        stopVoltageSimulation()
        chartView.resetGraphCompletely()

        energyHarvestingViewModelOBj?.stopScanning()
        activityLogHelper?.logScanStopped()
        activityLogHelper?.logDemoStopped()
        activityLogHelper?.endSession(reason: endReason)
        activityLogHelper = nil
        energyHarvestingViewModelOBj = nil
    }

    private func setupActivityLogBarButton() {
        let barButton = UIBarButtonItem(image: UIImage(named: "logsIcon"),
                                        style: .plain,
                                        target: self,
                                        action: #selector(activityLogBarButtonTapped(_:)))
        navigationItem.rightBarButtonItem = barButton
    }

    @objc private func activityLogBarButtonTapped(_ sender: UIBarButtonItem) {
        let logViewController = SILDemoActivityLogViewController(source: .currentSession)
        navigationController?.pushViewController(logViewController, animated: true)
    }
    
    private func resetGraphState() {
        chartView.resetGraphCompletely()
        chartView.setStartTime(time: Date())
    }
    
    // MARK: Voltage Simulation
    
    private func startVoltageSimulation() {
        guard voltageTimer == nil else { return } // prevent duplicates
        // Immediate first sample at t = 0
//        chartView.addRandomVoltagePoint(voltageValue: 0.0)
        voltageTimer = Timer.scheduledTimer(timeInterval: 4.0,
                                            target: self,
                                            selector: #selector(generateVoltagePoint),
                                            userInfo: nil,
                                            repeats: true)
        if let t = voltageTimer {
            RunLoop.main.add(t, forMode: .common)
        }
    }
    
    @objc private func generateVoltagePoint() {
        let voltageValue = Double.random(in: 2000...3000)
        chartView.addRandomVoltagePoint(voltageValue: voltageValue)
    }
    
    private func stopVoltageSimulation() {
        voltageTimer?.invalidate()
        voltageTimer = nil
    }
    
    private func subscribeChartToViewModel() {
        viewModel.refresh.asObservable()
            .bind(to: chartView.refresh)
            .disposed(by: disposeBag)
        
//        viewModel.peripherals.asObservable()
//            .bind(to: chartView.input)
//            .disposed(by: disposeBag)
    }
    
    private func setupScanningAction() {
        viewModel.blutoothDisabled
            .startWith(false)
            .bind(with: self) { _self, disabled in
                if disabled {
                    _self.showBluetoothDisabledDialog()
                }
            }
            .disposed(by: disposeBag)
    }
    
    private func showProgressView(status: String) { SVProgressHUD.show(withStatus: status) }
    private func hideProgressView() { SVProgressHUD.dismiss() }
    
    private func showSharingExportFiles(filesToShare: [URL]) {
        let rssiGraphSubject = "RSSI Graph Export"
        showSharingExportFiles(filesToShare: filesToShare,
                               subject: rssiGraphSubject,
                               sourceView: view,
                               sourceRect: view.bounds,
                               completionWithItemsHandler: nil)
    }
    
    private func showBluetoothDisabledDialog() {
        let alert = SILBluetoothDisabledAlert.rssiGraph
        alertWithOKButton(title: alert.title, message: alert.message) { _ in
            self.navigationController?.popViewController(animated: true)
        }
    }
}
//MARK: SILEnergyHarvestingViewModelDelegate

extension SILEnergyHarvestingViewController: SILEnergyHarvestingViewModelDelegate {
    func energyHarvestingViewModel(didReceiveVoltage value: Int,
                                   RSSI: NSNumber,
                                   peripheralName: String,
                                   peripheralUUID: String,
                                   timeStamp: String,
                                   advertisingInterval: Double) {
        let timeVal = advertisingInterval * 1000
        DispatchQueue.main.async {
            self.deviceName.text = peripheralName
            self.uuidLabel.text = peripheralUUID
            self.voltageLabel.text = "\(value) mV"
            self.timeDifferanceLabel.text = "\(String(format: "%.2f", timeVal)) ms"
            self.currentTimeLabel.text = timeStamp
            self.rssiLabel.text = "\(RSSI) RSSI"
            self.chartView.addRandomVoltagePoint(voltageValue: Double(value))
        }
    }
}
