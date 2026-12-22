//
//  UITextField+DoneButton.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 05/10/2020.
//  Copyright © 2020 SiliconLabs. All rights reserved.
//

import Foundation
import UIKit

extension UIToolbar {
    /// Opaque gray keyboard accessory with bordered black "Done"
    /// (avoids iOS 26+ liquid-glass blue pill).
    @objc static func silKeyboardDoneToolbar(target: Any?, action: Selector) -> UIToolbar {
        let toolbar = UIToolbar()
        toolbar.sizeToFit()
        toolbar.isTranslucent = false

        let barColor = UIColor(red: 0.82, green: 0.835, blue: 0.855, alpha: 1)
        let appearance = UIToolbarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = barColor
        appearance.shadowColor = .clear
        toolbar.standardAppearance = appearance
        toolbar.compactAppearance = appearance
        toolbar.scrollEdgeAppearance = appearance
        toolbar.barTintColor = barColor
        toolbar.backgroundColor = barColor
        toolbar.tintColor = .label

        // Rounded toolbar corners
        toolbar.layer.cornerRadius = 10
        toolbar.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        toolbar.clipsToBounds = true

        let doneFont = UIFont.stolzlMedium(size: 15) ?? UIFont.systemFont(ofSize: 15, weight: .semibold)
        let doneButton = UIButton(type: .system)
        doneButton.setTitle("Done", for: .normal)
        doneButton.setTitleColor(.label, for: .normal)
        doneButton.titleLabel?.font = doneFont
        doneButton.backgroundColor = UIColor(white: 0.96, alpha: 1)
        doneButton.layer.cornerRadius = 8
        doneButton.layer.borderWidth = 1
        doneButton.layer.borderColor = UIColor.separator.cgColor
        doneButton.contentEdgeInsets = UIEdgeInsets(top: 6, left: 14, bottom: 6, right: 14)
        doneButton.addTarget(target, action: action, for: .touchUpInside)
        doneButton.sizeToFit()

        // Keep a stable tap target even after sizeToFit.
        var frame = doneButton.frame
        frame.size.height = max(frame.size.height, 32)
        frame.size.width = max(frame.size.width, 64)
        doneButton.frame = frame

        let doneButtonItem = UIBarButtonItem(customView: doneButton)
        if #available(iOS 26.0, *) {
            doneButtonItem.hidesSharedBackground = true
            doneButtonItem.sharesBackground = false
        }

        toolbar.items = [
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            doneButtonItem
        ]
        return toolbar
    }
}

@objc extension UITextField {
    func addDoneButton() {
        inputAccessoryView = UIToolbar.silKeyboardDoneToolbar(
            target: self,
            action: #selector(doneButtonTapped)
        )
    }

    @objc func doneButtonTapped() {
        resignFirstResponder()
    }
}
