//
//  SILESLImageUpdatePopup.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 30.3.2023.
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import UIKit

class SILESLImageUpdatePopup: UIViewController, UIDocumentPickerDelegate {
    @IBOutlet weak var uploadButton: UIButton!
    @IBOutlet weak var slot0ImageView: UIImageView!
    @IBOutlet weak var slot1ImageView: UIImageView!
    @IBOutlet weak var showImageAfterUpdateButton: UIButton!
    @IBOutlet weak var notesLabel: UILabel!
    private let selectedImage = UIImage(named: "checkBoxActive")
    private let deselectedImage = UIImage(named: "checkBoxInactive")
    var viewModel: SILESLImageUpdatePopupViewModel!
    /// Present document picker from a VC in the hierarchy (WYPopover content is detached).
    weak var documentPickerHost: UIViewController?
    
    override var preferredContentSize: CGSize {
        get {
            if UIDevice.current.userInterfaceIdiom == .pad {
                return CGSize(width: 350, height: 480)
            } else {
                return CGSize(width: 350, height: 450)
            }
        }
        set {
            super.preferredContentSize = newValue
        }
    }
    
    private let notesText = """
Notes: Images larger than 640 px on the long edge are optimized by default for faster upload.
Presented image info may be outdated if you controlled ESL Access Point outside of the app (e.g. through Command Line Interface).
"""
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        notesLabel.text = notesText
        let tapSlot0 = UITapGestureRecognizer(target: self, action: #selector(slot0WasTapped))
        slot0ImageView.addGestureRecognizer(tapSlot0)
        let tapSlot1 = UITapGestureRecognizer(target: self, action: #selector(slot1WasTapped))
        slot1ImageView.addGestureRecognizer(tapSlot1)
        
        slot0ImageView.layer.borderColor = UIColor.sil_regularBlue().cgColor
        slot0ImageView.layer.masksToBounds = true
        slot0ImageView.contentMode = .scaleToFill
        
        if viewModel.maxImageIndex == 1 {
            slot1ImageView.layer.borderColor = UIColor.sil_regularBlue().cgColor
            slot1ImageView.layer.masksToBounds = true
            slot1ImageView.contentMode = .scaleToFill
        }
        setSelectedImage()
        showAvailableImages()
        setImagesForSelectionCheckbox()
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        cleanUpIfNoContinuationTapped()
        super.viewWillDisappear(animated)
    }
    
    private func cleanUpIfNoContinuationTapped() {
        if !viewModel.wasTapContinuation {
            viewModel.onCancel()
        }
    }
    
    private func setImagesForSelectionCheckbox() {
        showImageAfterUpdateButton.setImage(selectedImage, for: .selected)
        showImageAfterUpdateButton.setImage(deselectedImage, for: .normal)
        showImageAfterUpdateButton.isSelected = viewModel.showImageAfterUpdate
    }
    
    @objc func slot0WasTapped(_ gestureRecognizer: UITapGestureRecognizer) {
        viewModel.lastTappedSlot = 0
        showDocumentPicker()
    }
    
    @objc func slot1WasTapped(_ gestureRecognizer: UITapGestureRecognizer) {
        viewModel.lastTappedSlot = 1
        showDocumentPicker()
    }
    
    @IBAction func showImageAfterUpdateTapped(_ sender: Any) {
        viewModel.showImageAfterUpdate.toggle()
        showImageAfterUpdateButton.isSelected = viewModel.showImageAfterUpdate
    }
    
    @IBAction func cancelButtonWasTapped(_ sender: Any) {
        viewModel.wasTapContinuation = true
        viewModel.onCancel()
    }
    
    @IBAction func uploadButtonWasTapped(_ sender: Any) {
        let jobs = viewModel.pendingUploads()
        guard !jobs.isEmpty else { return }
        
        let needingOptimization = jobs.contains { job in
            SILESLImageOptimizer.info(for: job.1)?.needsOptimization == true
        }
        
        if needingOptimization {
            showOptimizationChoices(for: jobs)
        } else {
            proceedWithUploads(jobs)
        }
    }
    
    private func showOptimizationChoices(for jobs: [(UInt, URL)]) {
        let largeCount = jobs.filter { SILESLImageOptimizer.info(for: $0.1)?.needsOptimization == true }.count
        let message = largeCount == 1
            ? "At least one image is larger than 640 px on the long edge. Optimize for faster upload?"
            : "\(largeCount) images are larger than 640 px on the long edge. Optimize for faster upload?"
        
        let alert = UIAlertController(title: "Optimize Images?", message: message, preferredStyle: .alert)
        
        alert.addAction(UIAlertAction(title: "Optimize & Upload", style: .default, handler: { [weak self] _ in
            guard let self = self else { return }
            var prepared: [(UInt, URL)] = []
            for job in jobs {
                if let info = SILESLImageOptimizer.info(for: job.1), info.needsOptimization,
                   let optimized = SILESLImageOptimizer.writeOptimizedVariant(from: job.1) {
                    prepared.append((job.0, optimized))
                } else {
                    prepared.append(job)
                }
            }
            self.proceedWithUploads(prepared)
        }))
        
        alert.addAction(UIAlertAction(title: "Upload Original", style: .destructive, handler: { [weak self] _ in
            guard let self = self else { return }
            let warning = UIAlertController(
                title: "Upload Original?",
                message: "Large images can take a long time and may destabilize the demo if interrupted. Continue?",
                preferredStyle: .alert
            )
            warning.addAction(UIAlertAction(title: "Upload Original", style: .destructive, handler: { _ in
                self.proceedWithUploads(jobs)
            }))
            warning.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            self.presentFromHost(warning)
        }))
        
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        presentFromHost(alert)
    }
    
    private func proceedWithUploads(_ uploads: [(UInt, URL)]) {
        viewModel.wasTapContinuation = true
        viewModel.onImageUpdate(uploads, viewModel.showImageAfterUpdate)
    }
    
    private func presentationHost() -> UIViewController {
        return documentPickerHost ?? parent ?? self
    }
    
    private func presentFromHost(_ viewController: UIViewController) {
        presentationHost().present(viewController, animated: true)
    }
    
    private func showDocumentPicker() {
        let documentPickerViewController = SILDocumentPickerViewController(documentTypes: ["public.image"], in: .import)
        documentPickerViewController.setupDocumentPickerView()
        documentPickerViewController.delegate = self
        presentationHost().present(documentPickerViewController, animated: true, completion: nil)
    }
    
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        debugPrint("DID PICK")
        if let url = urls.first {
            let fileWriter = SILFileWriter(exportDirName: "EslDemo", baseLocation: .temporary)
            let filePath = fileWriter.getFilePath(withName: url.lastPathComponent)
            if fileWriter.openFile(filePath: filePath) {
                if fileWriter.write(data: try? Data(contentsOf: url)) {
                    let url = fileWriter.getFileUrl(filePath: filePath)
                    fileWriter.closeFile()
                        
                    if viewModel.lastTappedSlot == 0 {
                        viewModel.imageSlot0 = url
                    } else {
                        viewModel.imageSlot1 = url
                    }
                    viewModel.selectedImageIndex = viewModel.lastTappedSlot
                    showAvailableImages()
                    setSelectedImage()
                }
            }
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        debugPrint("DID CANCEL")
        controller.dismiss(animated: true, completion: nil)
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
        let hasPending = !viewModel.pendingUploads().isEmpty
            && (viewModel.isDifferentImageOnSlot0() || viewModel.isDifferentImageOnSlot1())
        uploadButton.isEnabled = hasPending
        
        slot0ImageView.layer.borderWidth = viewModel.isDifferentImageOnSlot0() ? 5 : 0
        slot1ImageView.layer.borderWidth = viewModel.isDifferentImageOnSlot1() ? 5 : 0
    }
}
