//
//  SILESLDisplayImagePopup.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 30.3.2023.
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import UIKit

class SILESLDisplayImagePopup: UIViewController {
    @IBOutlet weak var displayButton: SILPrimaryButton!
    @IBOutlet weak var slot0ImageView: UIImageView!
    @IBOutlet weak var slot1ImageView: UIImageView!
    var viewModel: SILESLDisplayImagePopupViewModel!
    
    private let scheduleControl = SILESLCommandScheduleControl()
    /// Title + description + slots + note + schedule (Now) + buttons + margins.
    private let baseContentHeight: CGFloat = 520
    private var isSubmitting = false
    
    override var preferredContentSize: CGSize {
        get {
            return CGSize(width: 350, height: baseContentHeight + scheduleControl.preferredExtraHeight)
        }
        set {
            super.preferredContentSize = newValue
        }
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        guard displayButton != nil else { return }
        scheduleControl.translatesAutoresizingMaskIntoConstraints = false
        scheduleControl.onModeChanged = { [weak self] in
            guard let self = self else { return }
            self.updateDisplayButtonTitle()
            // Resize the hosting popover after the mode change layout settles.
            DispatchQueue.main.async {
                self.preferredContentSize = CGSize(width: 350,
                                                   height: self.baseContentHeight + self.scheduleControl.preferredExtraHeight)
            }
        }
        embedScheduleControlInContentStack()
    }
    
    /// Places the schedule control in the XIB stack between the note and the button row
    /// so it participates in Auto Layout instead of floating over the note.
    private func embedScheduleControlInContentStack() {
        guard let stack = view.subviews.compactMap({ $0 as? UIStackView }).first,
              let buttonRowIndex = stack.arrangedSubviews.firstIndex(where: { subview in
                  subview.subviews.contains(where: { $0 === displayButton })
              }) else {
            // Fallback: keep previous bottom pinning if hierarchy changes.
            view.addSubview(scheduleControl)
            NSLayoutConstraint.activate([
                scheduleControl.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
                scheduleControl.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
                scheduleControl.bottomAnchor.constraint(equalTo: displayButton.topAnchor, constant: -12)
            ])
            return
        }
        stack.insertArrangedSubview(scheduleControl, at: buttonRowIndex)
        stack.setCustomSpacing(12, after: scheduleControl)
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        let tapSlot0 = UITapGestureRecognizer(target: self, action: #selector(slot0WasTapped))
        slot0ImageView.addGestureRecognizer(tapSlot0)
        let tapSlot1 = UITapGestureRecognizer(target: self, action: #selector(slot1WasTapped))
        slot1ImageView.addGestureRecognizer(tapSlot1)
        slot0ImageView.layer.borderColor = UIColor.appPrimaryBrand.cgColor
        slot0ImageView.layer.masksToBounds = true
        slot0ImageView.contentMode = .scaleToFill
        
        if viewModel.maxImageIndex == 1 {
            slot1ImageView.layer.borderColor = UIColor.appPrimaryBrand.cgColor
            slot1ImageView.layer.masksToBounds = true
            slot1ImageView.contentMode = .scaleToFill
        }
        
        showAvailableImages()
        setSelectedImage()
        updateDisplayButtonTitle()
    }
    
    @objc func slot0WasTapped(_ gestureRecognizer: UITapGestureRecognizer) {
        viewModel.selectedImageIndex = 0
        setSelectedImage()
    }
    
    @objc func slot1WasTapped(_ gestureRecognizer: UITapGestureRecognizer) {
        viewModel.selectedImageIndex = 1
        setSelectedImage()
    }
    
    @IBAction func cancelButtonWasTapped(_ sender: Any) {
        viewModel.onCancel()
    }
    
    @IBAction func displayButtonWasTapped(_ sender: Any) {
        guard !isSubmitting else { return }
        isSubmitting = true
        displayButton.isEnabled = false
        viewModel.selectedSchedule = scheduleControl.selectedSchedule
        let index = viewModel.selectedImageIndex
        let schedule = viewModel.selectedSchedule
        // Hand off on the next runloop so WYPopover teardown cannot race the callback.
        DispatchQueue.main.async { [weak self] in
            self?.viewModel.onDisplayImage(index, schedule)
        }
    }
    
    private func updateDisplayButtonTitle() {
        let title = scheduleControl.selectedSchedule.isImmediate ? "Display" : "Schedule"
        displayButton.setTitle(title, for: .normal)
    }
    
    private func showAvailableImages() {
        if viewModel.maxImageIndex == 0 {
            slot1ImageView.isHidden = true
            
            if let imageSlot0 = viewModel.imageSlot0, let data = try? Data(contentsOf: imageSlot0) {
                slot0ImageView.image = UIImage(data: data)
            }
        } else {
            if let imageSlot0 = viewModel.imageSlot0, let data = try? Data(contentsOf: imageSlot0) {
                slot0ImageView.image = UIImage(data: data)
            }
            
            if let imageSlot1 = viewModel.imageSlot1, let data = try? Data(contentsOf: imageSlot1) {
                slot1ImageView.image = UIImage(data: data)
            }
        }
    }
    
    private func setSelectedImage() {
        if viewModel.selectedImageIndex == 0 {
            slot0ImageView.layer.borderWidth = 5
            slot1ImageView.layer.borderWidth = 0
        } else {
            slot1ImageView.layer.borderWidth = 5
            slot0ImageView.layer.borderWidth = 0
        }
    }
}
