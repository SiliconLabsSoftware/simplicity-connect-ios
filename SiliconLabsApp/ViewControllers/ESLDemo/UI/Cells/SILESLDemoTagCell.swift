//
//  SILESLDemoTagCell.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 27.3.2023.
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import UIKit
//import WYPopoverController

class SILESLDemoTagCell: UITableViewCell, SILCellView {
    @IBOutlet weak var btAddressLabel: UILabel!
    @IBOutlet weak var eslIdLabel: UILabel!
    @IBOutlet weak var pingButton: UIButton!
    @IBOutlet weak var ledButton: UIButton!
    @IBOutlet weak var imageUpdateButton: UIButton!
    @IBOutlet weak var displayImageButton: UIButton!
    @IBOutlet weak var deleteButton: UIButton!
    @IBOutlet weak var chevronButton: UIButton!
    weak var hostingViewController: SILESLDemoViewController?
    
    var viewModel: SILESLDemoTagViewModel? {
        didSet {
            configure()
        }
    }

    override func prepareForReuse() {
        viewModel = nil
    }
    
    func setViewModel(_ viewModel: SILCellViewModel) {
        self.viewModel = viewModel as? SILESLDemoTagViewModel
    }
    
    private func configure() {
        if let viewModel = viewModel {
            btAddressLabel.text = viewModel.btAddress.address
            eslIdLabel.text = "ESL ID: \(viewModel.elsId.rawValue)"
            pingButton.imageView?.tintColor = UIColor.black
            ledButton.imageView?.tintColor = viewModel.isOnLed ? UIColor.appPrimaryBrand : UIColor.black
            imageUpdateButton.imageView?.tintColor = UIColor.black
            displayImageButton.imageView?.tintColor = UIColor.black
            deleteButton.imageView?.tintColor = UIColor.black
            setImageForChevron()
        }
    }
    
    private func setImageForChevron() {
        if viewModel!.isExpanded {
            chevronButton.setImage(UIImage(systemName: "chevron.up"), for: .normal)
        } else {
            chevronButton.setImage(UIImage(systemName: "chevron.down"), for: .normal)
        }
    }
    
    @IBAction func pingButtonWasTapped(_ sender: Any) {
        if let viewModel = viewModel {
            viewModel.onTapPingButton()
        }
    }
    
    @IBAction func ledButtonWasTapped(_ sender: Any) {
        guard let viewModel = viewModel else { return }
        let nextState: SILESLLedState = !viewModel.isOnLed ? .on : .off
        guard let host = hostingViewController else {
            viewModel.onTapLedButton(nextState, .immediate)
            return
        }
        SILESLCommandSchedulePicker.present(from: host, title: "Schedule LED \(nextState.rawValue)") { schedule in
            // Reset clears pending timed LED on the AP; always send `led off … --absolute=0`.
            let ledState = schedule.isCancelTimed ? SILESLLedState.off : nextState
            viewModel.onTapLedButton(ledState, schedule)
        }
    }
    
    @IBAction func updateImageButtonWasTapped(_ sender: Any) {
        guard let viewModel = viewModel else { return }
        let imageUpdatePopup = SILESLImageUpdatePopup()
        let imageUpdateViewModel = SILESLImageUpdatePopupViewModel(maxImageIndex: viewModel.maxImageIndex,
                                                                   imageSlot0: viewModel.knownImages[0],
                                                                   imageSlot1: viewModel.knownImages[1],
                                                                   onCancel: { [weak self] in
            guard let self = self else { return }
            self.hostingViewController?.popover?.dismissPopover(animated: true)
        },
                                                                   onImageUpdate: { [weak self] uploads, showImageAfterUpdate in
            guard let self = self else { return }
            self.viewModel?.onTapImageUpdateButton(uploads, showImageAfterUpdate)
            self.hostingViewController?.popover?.dismissPopover(animated: true)
        })
        
        imageUpdatePopup.viewModel = imageUpdateViewModel
        imageUpdatePopup.documentPickerHost = hostingViewController
        
        if let hostingViewController = hostingViewController {
            hostingViewController.popover = WYPopoverController.sil_presentCenterPopover(withContentViewController: imageUpdatePopup,
                                                                                         presenting: hostingViewController,
                                                                                         delegate: hostingViewController,
                                                                                         animated: true)
        }
    }
    
    @IBAction func displayImageButtonWasTapped(_ sender: Any) {
        guard let viewModel = viewModel else { return }
        // Refresh persisted previews in case files were restored after app restart.
        viewModel.restoreKnownImagesIfNeeded()
        let displayImagePopup = SILESLDisplayImagePopup()
        let displayImageViewModel = SILESLDisplayImagePopupViewModel(maxImageIndex: viewModel.maxImageIndex,
                                                                     imageSlot0: viewModel.knownImages[0],
                                                                     imageSlot1: viewModel.knownImages[1],
                                                                     selectedImageIndex: viewModel.displayedImageIndex ?? 0,
                                                                     onCancel: { [weak self] in
            guard let self = self else { return }
            self.hostingViewController?.popover?.dismissPopover(animated: true)
        },
                                                                     onDisplayImage: { [weak self] index, schedule in
            guard let self = self else { return }
            let host = self.hostingViewController
            let tagVM = self.viewModel
            // Dismiss first, then run the GATT command after the popover is gone (avoids crash).
            host?.popover?.dismissPopover(animated: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                tagVM?.onTapDisplayImageButton(index, schedule)
            }
        })
        
        displayImagePopup.viewModel = displayImageViewModel
        
        if let hostingViewController = hostingViewController {
            hostingViewController.popover = WYPopoverController.sil_presentCenterPopover(withContentViewController: displayImagePopup,
                                                                                         presenting: hostingViewController,
                                                                                         delegate: hostingViewController,
                                                                                         animated: true)
        }
    }
    
    @IBAction func deleteButtonWasTapepd(_ sender: Any) {
        guard let viewModel = viewModel else { return }
        let presenter = hostingViewController
            ?? UIViewController.topViewController()
        let alert = UIAlertController(title: "Delete Tag",
                                      message: "Are you sure you want to delete this tag?",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Delete", style: .destructive, handler: { _ in
            viewModel.onTapDeleteButton()
        }))
        presenter?.present(alert, animated: true)
    }
}
