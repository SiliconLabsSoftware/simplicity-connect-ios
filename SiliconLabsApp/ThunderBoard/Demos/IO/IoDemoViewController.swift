//
//  IODemoViewController.swift
//  Thunderboard
//
//  Copyright © 2016 Silicon Labs. All rights reserved.
//

import UIKit
import SVProgressHUD

fileprivate struct IOSectionViewData {
    enum SectionType {
        case switches
        case leds
        case rgb
    }
    
    let type: SectionType
    let rows: [IORowViewData]
}

fileprivate struct IORowViewData {
    var identifier: String
    var height: CGFloat
}

@IBDesignable
class IoDemoViewController: DemoViewController, IoDemoInteractionOutput, ConnectedDeviceDelegate,
                            SILThunderboardConnectedDeviceBar {

    var connectedDeviceView: ConnectedDeviceBarView?
    var connectedDeviceBarHeight: CGFloat = 70.0
    
    @IBOutlet weak var tableView: UITableView!
    
    @IBOutlet weak var colorSlider: UISlider?
    @IBOutlet weak var brightnessSlider: UISlider?
    
    @IBOutlet weak var tableLeftInset: NSLayoutConstraint!
    @IBOutlet weak var tableRightInset: NSLayoutConstraint!
    
    let tableInset: CGFloat = 16.0
    
    let onString         = "ON"
    let offString        = "OFF"
    let colorString      = "COLOR"
    let brightnessString = "BRIGHTNESS"
    let switchesString   = "SWITCHES"
    let lightsString     = "LIGHTS"
    
    let rgbLEDPositionNo = 2
    let switchMaxNo = 2

    var interaction: IoDemoInteraction?
    var deviceConnector: DeviceConnection?

    private let activityLogHelper = SILIoActivityLogHelper()
    private var didTearDown = false
    private var isExitingIntentionally = false
    
    private var rgbLedSection: Int {
        get {
            guard let rgbLedSectionIndex = cellsData.firstIndex(where: { $0.type == .rgb }) else {
                return 2
            }
            return rgbLedSectionIndex
        }
    }
    
    private var cellsData = [
        IOSectionViewData(type: .switches, rows: [IORowViewData(identifier: "SwitchStatusCell", height: 85)]),
        IOSectionViewData(type: .leds, rows: [IORowViewData(identifier: "LightsCell", height: 64)]),
        IOSectionViewData(type: .rgb, rows: [
            IORowViewData(identifier: "RGBCell", height: 64),
            IORowViewData(identifier: "StrengthCell", height: 64),
            IORowViewData(identifier: "ColorCell", height: 70),
            IORowViewData(identifier: "BrightnessCell", height: 90)
        ])
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        activityLogHelper.startSession()
        interaction?.configureActivityLogging(with: activityLogHelper)
        let deviceName = interaction?.connectedDeviceName ?? "Unknown"
        activityLogHelper.logDemoStarted(deviceName: deviceName)
        if let bleDevice = interaction?.connectedBleDevice {
            activityLogHelper.logGATTDiscoverySummary(from: bleDevice)
        }
        setupTableView()
        setupNavigationBar()
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        addRedLineBelowNavigationBar()
        self.navigationController?.navigationBar.tintColor = .white
        interaction?.checkMissingSensors()
        interaction?.updateView()
        tableView.reloadData()
        self.navigationController?.tabBarController?.hideTabBarAndUpdateFrames()
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard isMovingFromParent || isBeingDismissed else { return }

        if showRGB {
            interaction?.toggleLed(2)
        }
        showRGB = false
        UserDefaults.standard.removeObject(forKey: "switchButtonCount")
        self.navigationController?.tabBarController?.showTabBarAndUpdateFrames()
    }
    
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if (isMovingFromParent || isBeingDismissed) && !didTearDown {
            exitDemoFromUserBackAction(shouldNavigateHome: false)
        }
    }
    
    func displayInfoAbout(missingCapabilities: Set<DeviceCapability>) {
        let alertMessage = "The device has broken sensors: \(missingCapabilities.map { $0.name }.joined(separator: ", "))"
        self.alertWithOKButton(title: "Broken sensors", message: alertMessage)
    }
    
    override var preferredStatusBarStyle : UIStatusBarStyle {
        return .default
    }
    
    func setupTableView() {
        if #available(iOS 13, *) {
            tableView.separatorStyle = .none;
        } else {
            tableLeftInset.constant = tableInset;
            tableRightInset.constant = tableInset;
        }
    }
    
    //MARK: - Actions
    @IBAction func lightsSwitched(_ sender: UISwitch) {
        self.interaction?.toggleLed(sender.tag)
    }
    
    var showRGB: Bool = false
    
    @IBAction func showRGB(_ sender: UISwitch) {
        activityLogHelper.logRgbSectionEnabled(sender.isOn)
        interaction?.toggleLed(2)
        showRGB = sender.isOn
        tableView.reloadData()
    }
    // Slider Values
    @IBAction func colorSliderChanged(_ sender: UISlider) {
        guard let color = colorForSliderValues() else {
            return
        }
        
        interaction?.setColor(2, color: color)
    }
    
    @IBAction func brightnessSliderChanged(_ sender: UISlider) {
        guard let color = colorForSliderValues(   ) else {
            return
        }
        
        interaction?.setColor(2, color: color)
    }
    
    @IBAction func backButton() {
        exitDemoFromUserBackAction()
    }

    // MARK: - Activity Log

    private func setupNavigationBar() {
        setLeftAlignedTitle("Blinky")

        let activityLogButton = UIBarButtonItem(image: UIImage(named: "logsIcon"),
                                                style: .plain,
                                                target: self,
                                                action: #selector(activityLogBarButtonTapped(_:)))
        navigationItem.rightBarButtonItem = activityLogButton
    }

    @objc private func activityLogBarButtonTapped(_ sender: UIBarButtonItem) {
        openActivityLog()
    }

    private func openActivityLog() {
        let logViewController = SILDemoActivityLogViewController(source: .currentSession)
        navigationController?.pushViewController(logViewController, animated: true)
    }

    override func handleBluetoothDisabledNotification() {
        guard !didTearDown else { return }
        let bluetoothDisabledAlert = SILBluetoothDisabledAlert.environment
        self.alertWithOKButton(title: bluetoothDisabledAlert.title, message: bluetoothDisabledAlert.message) { [weak self] _ in
            guard let self = self, !self.didTearDown else { return }
            self.activityLogHelper.logBluetoothDisabled()
            self.tearDown(endReason: "bluetooth_disabled", disconnectDevice: false)
            self.popToDemoHome()
        }
    }

    override func handleDeviceDisconnectNotification() {
        guard !didTearDown, !isExitingIntentionally else { return }
        let deviceName = interaction?.connectedDeviceName ?? "Device"
        SVProgressHUD.dismiss()
        activityLogHelper.logDisconnected()
        tearDown(endReason: "device_disconnected", disconnectDevice: false)
        popToDemoHome(andShowMessage: "\(deviceName) disconnected.", toastType: .disconnectionError)
    }

    private func exitDemoFromUserBackAction(shouldNavigateHome: Bool = true) {
        guard !didTearDown else { return }
        isExitingIntentionally = true
        let deviceName = interaction?.connectedDeviceName ?? "Device"
        tearDown(endReason: "user_exit", disconnectDevice: true, logDemoStopped: true, deviceName: deviceName)
        if shouldNavigateHome {
            popToDemoHome()
        }
    }

    private func tearDown(endReason: String,
                          disconnectDevice: Bool,
                          logDemoStopped: Bool = false,
                          deviceName: String? = nil) {
        guard !didTearDown else { return }
        didTearDown = true

        let resolvedDeviceName = deviceName ?? interaction?.connectedDeviceName ?? "Device"

        if logDemoStopped, disconnectDevice {
            activityLogHelper.logDemoStopped(deviceName: resolvedDeviceName)
        }

        if let bleConnection = interaction?.demoConnection as? BleIoDemoConnection {
            bleConnection.activityLogHelper = nil
        }
        if let bleDevice = interaction?.connectedBleDevice {
            bleDevice.ioActivityLogHelper = nil
        }

        if disconnectDevice {
            shutdownIoOutputs()
            deviceConnector?.disconnectAllDevices()
        }

        activityLogHelper.endSession(reason: endReason)
    }

    private func shutdownIoOutputs() {
        if showRGB {
            interaction?.toggleLed(2)
        }
        showRGB = false
        interaction?.turnOffLed(0)
        interaction?.turnOffLed(1)
        interaction?.turnOffLed(2)
        tableView.reloadData()
        if let cell: LightsCell = tableView.cellForRow(at: IndexPath(row: 0, section: 1)) as? LightsCell {
            cell.lights[0].isOn = false
            cell.lights[1].isOn = false
        }
    }

    private func popToDemoHome(andShowMessage message: String? = nil, toastType: ToastType = .disconnectionError) {
        guard let navigationController = navigationController else { return }

        if let demoHome = navigationController.viewControllers.first(where: { $0 is SILAppSelectionViewController }) {
            navigationController.popToViewController(demoHome, animated: true)
        } else {
            navigationController.popToRootViewController(animated: true)
        }

        guard let message = message else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            navigationController.showToast(message: message, toastType: toastType) {}
        }
    }
    
    //MARK: - IoDemoInteractionOutput
    
    func showButtonState(_ button: Int, pressed: Bool) {
        
        if let cell: SwitchStatusCell = tableView.cellForRow(at: IndexPath(row: 0, section: 0)) as? SwitchStatusCell {
            if let switchView: SwitchView = cell.switches?[button] {
                switchView.switchStatus = pressed ? .on : .off
            }
        }
        setUpSwitchCount()
    }
    
    func setUpSwitchCount() {
        let savedValue = UserDefaults.standard.string(forKey: "switchButtonCount")
        guard let savedValue = savedValue else { return }
        let intValue = Int(savedValue)!
        if intValue == 1 {
            hideSwitchButton(intValue)
        }
    }
    
    func hideSwitchButton(_ button: Int) {
        if let cell: SwitchStatusCell = tableView.cellForRow(at: IndexPath(row: 0, section: 0)) as? SwitchStatusCell {
            cell.switches[button].isHidden = true
            cell.switchConstraint.constant = 27.0
        }
    }
    
    func showLedState(_ led: Int, state: LedState) {
        
        switch state {
        case .digital(let on, let color):
            showDigital(led, on: on, color: color)
        case .rgb(let on, let color):
            showRgbState(on, color: color)
        }
    }
    
    fileprivate func showDigital(_ index: Int, on: Bool, color: LedStaticColor? = nil) {
        log.debug("showLedState \(index) \(on)")
    }
    
    fileprivate func showRgbState(_ on: Bool, color: LedRgb) {
        let color = color.uiColor
        var brightness: CGFloat = 0.0
        var hue: CGFloat = 0.0
        color.getHue(&hue, saturation: nil, brightness: &brightness, alpha: nil)
        let imageColor = UIColor(hue: hue, saturation: 1.0, brightness: 1.0, alpha: brightness)
        guard let cell: StrengthCell = tableView.cellForRow(at: IndexPath(row: 1, section: rgbLedSection)) as? StrengthCell else { return }
        cell.barView.color = on ? imageColor : StyleColor.gray
    }
    
    func disableRgb() {
        if let rgbCellIndex = cellsData.firstIndex(where: { $0.type == .rgb }) {
            cellsData.remove(at: rgbCellIndex)
        }
        self.tableView.reloadData()
    }
    
    func disableLeds() {
        if let ledsCellIndex = cellsData.firstIndex(where: { $0.type == .leds }) {
            cellsData.remove(at: ledsCellIndex)
        }
        self.tableView.reloadData()
    }
    
    var ledOn: Bool = true
    var ledNo: Int = 0
    
    func enable(_ enable: Bool, led ledNo: Int) {
        self.ledOn = enable
        self.ledNo = ledNo
    }
    
    var switchOn: Bool = true
    var switchNo: Int = 0
    
    func enable(_ enable: Bool, switch switchNo: Int) {
        self.switchOn = enable
        self.switchNo = switchNo
    }

    //MARK: - Internal
    
    fileprivate func colorForSliderValues() -> LedRgb? {
        guard let colorCell: ColorCell = tableView?.cellForRow(at: IndexPath(row: 2, section: rgbLedSection)) as? ColorCell else { return  nil}
        guard let brightnessCell: BrightnessCell = tableView?.cellForRow(at: IndexPath(row: 3, section: rgbLedSection)) as? BrightnessCell else { return nil }
        guard let hue = colorCell.colorSlider?.value, let brightness = brightnessCell.slider?.value else { return nil }
        
        let color = UIColor(hue: CGFloat(hue), saturation: 1.0, brightness: CGFloat(brightness), alpha: 1.0)
        var r = CGFloat(0)
        var g = CGFloat(0)
        var b = CGFloat(0)
        
        color.getRed(&r, green: &g, blue: &b, alpha: nil)
        
        return LedRgb(red: Float(r), green: Float(g), blue: Float(b))
    }
    
    @objc @IBAction func brightnessSliderTapped(_ recognizer: UITapGestureRecognizer) {
        brightnessSlider?.tb_updateSliderValueWithTap(recognizer)
    }
    
    @objc @IBAction func colorSliderTapped(_ recognizer: UITapGestureRecognizer) {
        colorSlider?.tb_updateSliderValueWithTap(recognizer)
    }
}

extension LedRgb {
    var uiColor: UIColor {
        return UIColor(red: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: 1.0)
    }
}

extension UISlider {
    @IBAction func tb_updateSliderValueWithTap(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: self)
        self.value = Float(point.x / self.frame.size.width)
        self.sendActions(for: UIControl.Event.valueChanged)
    }
}

extension IoDemoViewController: UITableViewDataSource {
    
    func numberOfSections(in tableView: UITableView) -> Int {
        return cellsData.count
    }
    
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return cellsData[section].rows.count
    }
    
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cellData = cellsData[indexPath.section].rows[indexPath.row]
        let identifier = cellData.identifier
        switch identifier {
        case "SwitchStatusCell":
            if let cell: SwitchStatusCell = tableView.dequeueReusableCell(withIdentifier: "SwitchStatusCell", for: indexPath) as? SwitchStatusCell {                
                return cell
            }
        case "LightsCell":
            if let cell: LightsCell = tableView.dequeueReusableCell(withIdentifier: "LightsCell", for: indexPath) as? LightsCell {
                cell.titleLabel.text = NSLocalizedString("led", comment: "")
                for led in cell.lights {
                    led.isHidden = true
                }
                if ledNo == 0 {
                    cell.lights[0].isHidden = false
                    cell.lights[0].tag = 0
                } else {
                    for led in cell.lights {
                        led.isHidden = false
                    }
                    cell.titleLabel.text = NSLocalizedString("leds", comment: "")
                }
                return cell
            }
        case "RGBCell":
            if let cell: RGBCell = tableView.dequeueReusableCell(withIdentifier: "RGBCell", for: indexPath) as? RGBCell {
                cell.titleLabel.text = NSLocalizedString("rgb_leds", comment: "")
                cell.lightSwitch.isOn = showRGB
                cell.layer.maskedCorners = [.layerMinXMinYCorner,.layerMaxXMinYCorner]
                return cell
            }
        case "StrengthCell":
            if let cell: StrengthCell = tableView.dequeueReusableCell(withIdentifier: "StrengthCell", for: indexPath) as? StrengthCell {
                cell.barView.isUserInteractionEnabled = showRGB
                return cell
            }
        case "ColorCell":
            if let cell: ColorCell = tableView.dequeueReusableCell(withIdentifier: "ColorCell", for: indexPath) as? ColorCell {
                cell.colorSlider.isEnabled = showRGB
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    self.colorSliderChanged(cell.colorSlider)
                }
                return cell
            }
        case "BrightnessCell":
            if let cell: BrightnessCell = tableView.dequeueReusableCell(withIdentifier: "BrightnessCell", for: indexPath) as? BrightnessCell {
                cell.slider.isEnabled = showRGB
                cell.layer.maskedCorners = [.layerMinXMaxYCorner,.layerMaxXMaxYCorner]
                return cell
            }
        default:
            break
        }
        return UITableViewCell()
    }
}

extension IoDemoViewController: UITableViewDelegate {
    
    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return cellsData[indexPath.section].rows[indexPath.row].height
    }
    
    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        SILTableViewWithShadowCells.tableView(tableView, willDisplay: cell, forRowAt: indexPath)
    }
}
