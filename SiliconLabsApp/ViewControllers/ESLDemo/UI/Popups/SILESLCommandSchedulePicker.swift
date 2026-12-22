//
//  SILESLCommandSchedulePicker.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import UIKit

/// Action-sheet flow to pick Now / Delay / At time / Reset LED for LED commands.
enum SILESLCommandSchedulePicker {
    static func present(from viewController: UIViewController,
                        title: String = "When should this run?",
                        includeResetLed: Bool = true,
                        completion: @escaping (SILESLCommandSchedule) -> Void) {
        let sheet = UIAlertController(title: title,
                                      message: "Timed commands are queued on the Access Point. Success means accepted, not already applied.",
                                      preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Now", style: .default, handler: { _ in
            presentAfterDismiss(from: viewController) {
                completion(.immediate)
            }
        }))
        sheet.addAction(UIAlertAction(title: "Delay", style: .default, handler: { _ in
            presentAfterDismiss(from: viewController) {
                presentDelayOptions(from: viewController, completion: completion)
            }
        }))
        sheet.addAction(UIAlertAction(title: "At time", style: .default, handler: { _ in
            presentAfterDismiss(from: viewController) {
                presentTimePicker(from: viewController, completion: completion)
            }
        }))
        if includeResetLed {
            sheet.addAction(UIAlertAction(title: "Reset LED", style: .default, handler: { _ in
                presentAfterDismiss(from: viewController) {
                    completion(.cancelTimed)
                }
            }))
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        
        configurePopover(for: sheet, from: viewController)
        viewController.present(sheet, animated: true)
    }
    
    private static func presentAfterDismiss(from viewController: UIViewController, present: @escaping () -> Void) {
        DispatchQueue.main.async {
            if viewController.presentedViewController != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: present)
            } else {
                present()
            }
        }
    }
    
    private static func presentDelayOptions(from viewController: UIViewController,
                                            completion: @escaping (SILESLCommandSchedule) -> Void) {
        let sheet = UIAlertController(title: "Delay",
                                      message: "Run after this delay (AP clock).",
                                      preferredStyle: .actionSheet)
        let presets: [(String, UInt32)] = [
            ("5 seconds", 5),
            ("10 seconds", 10),
            ("30 seconds", 30),
            ("1 minute", 60),
            ("5 minutes", 300)
        ]
        for preset in presets {
            sheet.addAction(UIAlertAction(title: preset.0, style: .default, handler: { _ in
                guard let schedule = SILESLCommandSchedule.delay(seconds: preset.1) else { return }
                presentAfterDismiss(from: viewController) {
                    completion(schedule)
                }
            }))
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        configurePopover(for: sheet, from: viewController)
        viewController.present(sheet, animated: true)
    }
    
    /// Native time wheels with AM/PM, presented as an action-sheet popup (not a new full screen).
    private static func presentTimePicker(from viewController: UIViewController,
                                          completion: @escaping (SILESLCommandSchedule) -> Void) {
        let alert = UIAlertController(title: "Schedule time",
                                      message: nil,
                                      preferredStyle: .actionSheet)
        
        let picker = makeNativeTimePicker()
        picker.translatesAutoresizingMaskIntoConstraints = false
        alert.view.addSubview(picker)
        
        // Give the action sheet enough room for the wheels + actions.
        let heightConstraint = NSLayoutConstraint(item: alert.view as Any,
                                                  attribute: .height,
                                                  relatedBy: .equal,
                                                  toItem: nil,
                                                  attribute: .notAnAttribute,
                                                  multiplier: 1,
                                                  constant: 320)
        alert.view.addConstraint(heightConstraint)
        
        NSLayoutConstraint.activate([
            picker.centerXAnchor.constraint(equalTo: alert.view.centerXAnchor),
            picker.topAnchor.constraint(equalTo: alert.view.topAnchor, constant: 40),
            picker.leadingAnchor.constraint(greaterThanOrEqualTo: alert.view.leadingAnchor, constant: 8),
            picker.trailingAnchor.constraint(lessThanOrEqualTo: alert.view.trailingAnchor, constant: -8),
            picker.heightAnchor.constraint(equalToConstant: 180)
        ])
        
        alert.addAction(UIAlertAction(title: "Schedule", style: .default, handler: { _ in
            // Strong capture keeps the picker alive; use its calendar for AM/PM wheels.
            let calendar = picker.calendar ?? Calendar.current
            let comps = calendar.dateComponents([.hour, .minute, .second], from: picker.date)
            let schedule = SILESLCommandSchedule.clampedAtTime(hour: comps.hour ?? 0,
                                                              minute: comps.minute ?? 0,
                                                              second: comps.second ?? 0)
            presentAfterDismiss(from: viewController) {
                completion(schedule)
            }
        }))
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        
        configurePopover(for: alert, from: viewController)
        viewController.present(alert, animated: true)
    }
    
    /// 12-hour native wheels with AM/PM (POSIX en_US). Hour is still 0–23 in date components.
    static func makeNativeTimePicker() -> UIDatePicker {
        let picker = UIDatePicker()
        picker.datePickerMode = .time
        if #available(iOS 13.4, *) {
            picker.preferredDatePickerStyle = .wheels
        }
        picker.locale = Locale(identifier: "en_US_POSIX")
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        picker.calendar = calendar
        picker.date = Date()
        return picker
    }
    
    private static func configurePopover(for sheet: UIAlertController, from viewController: UIViewController) {
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = viewController.view
            popover.sourceRect = CGRect(x: viewController.view.bounds.midX,
                                        y: viewController.view.bounds.midY,
                                        width: 1,
                                        height: 1)
            popover.permittedArrowDirections = []
        }
    }
}

/// Compact schedule control embedded in Display Image popup.
final class SILESLCommandScheduleControl: UIView {
    var onModeChanged: (() -> Void)?
    
    private let modeControl = UISegmentedControl(items: ["Now", "Delay", "At time"])
    private let delayControl = UISegmentedControl(items: ["5s", "10s", "30s", "1m", "5m"])
    private let timePicker = SILESLCommandSchedulePicker.makeNativeTimePicker()
    private let noteLabel = UILabel()
    
    private let delaySeconds: [UInt32] = [5, 10, 30, 60, 300]
    
    /// Extra height needed beyond the compact "Now" layout (for popover sizing).
    var preferredExtraHeight: CGFloat {
        switch modeControl.selectedSegmentIndex {
        case 1: return 52
        case 2: return 200 // wheels + AM/PM need more room than compact
        default: return 0
        }
    }
    
    var selectedSchedule: SILESLCommandSchedule {
        switch modeControl.selectedSegmentIndex {
        case 1:
            let index = max(0, min(delayControl.selectedSegmentIndex, delaySeconds.count - 1))
            return SILESLCommandSchedule.delay(seconds: delaySeconds[index]) ?? .immediate
        case 2:
            let calendar = timePicker.calendar ?? Calendar.current
            let comps = calendar.dateComponents([.hour, .minute, .second], from: timePicker.date)
            return SILESLCommandSchedule.clampedAtTime(hour: comps.hour ?? 0,
                                                      minute: comps.minute ?? 0,
                                                      second: comps.second ?? 0)
        default:
            return .immediate
        }
    }
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }
    
    private func setup() {
        modeControl.selectedSegmentIndex = 0
        modeControl.addTarget(self, action: #selector(modeChanged), for: .valueChanged)
        
        delayControl.selectedSegmentIndex = 1
        delayControl.isHidden = true
        
        timePicker.isHidden = true
        
        noteLabel.font = .systemFont(ofSize: 11)
        noteLabel.textColor = .secondaryLabel
        noteLabel.numberOfLines = 0
        noteLabel.text = "Timed commands are queued on the Access Point (AP clock)."
        
        let stack = UIStackView(arrangedSubviews: [modeControl, delayControl, timePicker, noteLabel])
        stack.axis = .vertical
        stack.spacing = 8
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            timePicker.heightAnchor.constraint(equalToConstant: 180)
        ])
    }
    
    @objc private func modeChanged() {
        delayControl.isHidden = modeControl.selectedSegmentIndex != 1
        timePicker.isHidden = modeControl.selectedSegmentIndex != 2
        onModeChanged?()
    }
}
