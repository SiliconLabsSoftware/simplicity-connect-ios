//
//  SILIOPInfoPopup.swift
//  BlueGecko
//
//  Created by RAVI KUMAR on 10/12/19.
//  Copyright © 2019 SiliconLabs. All rights reserved.
//

import UIKit

@objc
protocol SILIOPPopupDelegate: class {
    func didTappedCancelButton()
}

@objc
@objcMembers
class SILIOPInfoPopup: UIViewController {
    var delegate: SILIOPPopupDelegate?

    private let demoDescription = #"This feature will execute a set of Bluetooth operations against a Silicon Labs device to test for interoperability (IOP). The device name can be read from the display on your Silicon Labs kit where the IOP sample application is running. For more information about IOP and which sample application to use please read:"#

    private let documentationUrlString = "https://www.silabs.com/documents/public/application-notes/an1346-running-ble-iop-test.pdf"

    private let titleLabel = UILabel()
    private let descriptionLabel = UILabel()
    private let docsButton = UIButton(type: .system)
    private let okButton = UIButton(type: .system)

    override var preferredContentSize: CGSize {
        get {
            _ = view // ensure loadView/buildLayout ran
            let width: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 400 : 300
            let font = descriptionLabel.font ?? .systemFont(ofSize: 14)
            let text = (descriptionLabel.text ?? demoDescription) as NSString
            let descHeight = text.boundingRect(
                with: CGSize(width: width - 40, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font],
                context: nil
            ).height
            // top 12 + title ~20 + gap 8 + description + gap 12 + chip 36 + gap 16 + OK row 46
            let height = 12 + 20 + 8 + ceil(descHeight) + 12 + 36 + 16 + 46
            return CGSize(width: width, height: height)
        }
        set {
            super.preferredContentSize = newValue
        }
    }

    override func loadView() {
        let root = UIView()
        root.backgroundColor = .systemBackground
        view = root
        buildLayout(in: root)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationController?.navigationBar.isHidden = true
    }

    private func buildLayout(in root: UIView) {
        titleLabel.text = "About"
        titleLabel.font = UIFont(name: "Stolzl-Bold", size: 16) ?? .boldSystemFont(ofSize: 16)
        titleLabel.textColor = UIColor(red: 0.188, green: 0.188, blue: 0.188, alpha: 1)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        descriptionLabel.text = demoDescription
        descriptionLabel.font = UIFont(name: "HelveticaNeue", size: 14) ?? .systemFont(ofSize: 14)
        descriptionLabel.textColor = UIColor(red: 0.188, green: 0.188, blue: 0.188, alpha: 1)
        descriptionLabel.numberOfLines = 0
        descriptionLabel.translatesAutoresizingMaskIntoConstraints = false

        let brand = UIColor(named: "sil_siliconLabsRedColor") ?? .appPrimaryBrand
        docsButton.setTitle("Interoperability Test", for: .normal)
        docsButton.setTitleColor(brand, for: .normal)
        docsButton.titleLabel?.font = UIFont(name: "Stolzl-Regular", size: 12) ?? .systemFont(ofSize: 12)
        docsButton.backgroundColor = .white
        docsButton.layer.cornerRadius = 10
        docsButton.layer.borderWidth = 2
        docsButton.layer.borderColor = brand.cgColor
        docsButton.translatesAutoresizingMaskIntoConstraints = false
        docsButton.addTarget(self, action: #selector(didTapInfoButton), for: .touchUpInside)

        okButton.setTitle("OK", for: .normal)
        okButton.setTitleColor(UIColor(named: "sil_bgWhiteColor") ?? .white, for: .normal)
        okButton.titleLabel?.font = UIFont(name: "HelveticaNeue-Medium", size: 14) ?? .systemFont(ofSize: 14, weight: .medium)
        okButton.backgroundColor = UIColor(named: "sil_siliconLabsRedColor") ?? .appPrimaryBrand
        okButton.layer.cornerRadius = 10
        okButton.translatesAutoresizingMaskIntoConstraints = false
        okButton.addTarget(self, action: #selector(didTappedCancelBtn), for: .touchUpInside)

        root.addSubview(titleLabel)
        root.addSubview(descriptionLabel)
        root.addSubview(docsButton)
        root.addSubview(okButton)

        NSLayoutConstraint.activate([
            // About — 12pt from top (tight), 20pt leading
            titleLabel.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            titleLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -20),

            // Description — 8pt under About
            descriptionLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            descriptionLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            descriptionLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            // Docs chip — 12pt under description
            docsButton.topAnchor.constraint(equalTo: descriptionLabel.bottomAnchor, constant: 12),
            docsButton.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            docsButton.widthAnchor.constraint(equalToConstant: 180),
            docsButton.heightAnchor.constraint(equalToConstant: 36),

            // OK — bottom trailing
            okButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -15),
            okButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -15),
            okButton.widthAnchor.constraint(equalToConstant: 100),
            okButton.heightAnchor.constraint(equalToConstant: 30),
            okButton.topAnchor.constraint(greaterThanOrEqualTo: docsButton.bottomAnchor, constant: 16)
        ])
    }

    @objc private func didTappedCancelBtn() {
        delegate?.didTappedCancelButton()
    }

    @objc private func didTapInfoButton() {
        guard let url = URL(string: documentationUrlString) else { return }
        UIApplication.shared.open(url)
    }
}
