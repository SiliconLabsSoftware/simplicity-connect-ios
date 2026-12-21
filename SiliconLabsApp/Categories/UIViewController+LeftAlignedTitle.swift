//
//  UIViewController+LeftAlignedTitle.swift
//  BlueGecko
//
//  Created by Hubert Drogosz on 21/10/2022.
//  Copyright © 2022 SiliconLabs. All rights reserved.
//

import Foundation
import UIKit

/// Hosts nav-bar icon buttons with a fixed size so UIBarButtonItem hit-testing works.
private final class SILNavBarButtonClusterView: UIView {
    override var intrinsicContentSize: CGSize { bounds.size }

    override func sizeThatFits(_ size: CGSize) -> CGSize { bounds.size }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -4, dy: -4).contains(point)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard isUserInteractionEnabled, !isHidden, alpha > 0.01 else { return nil }
        for subview in subviews.reversed() {
            let converted = subview.convert(point, from: self)
            if let hit = subview.hitTest(converted, with: event) {
                return hit
            }
        }
        return bounds.contains(point) ? self : nil
    }
}

extension UIViewController {
    @objc func setLeftAlignedTitle(_ text: String) {
        setLeftAlignedTitle(text, reservedTrailing: Self.activityLogTrailingReserve)
    }

    /// - Parameter reservedTrailing: Space kept clear for trailing nav items.
    ///   Use a smaller value when the screen has fewer right-bar icons (e.g. history: sort + delete).
    func setLeftAlignedTitle(_ text: String, reservedTrailing: CGFloat) {
        self.navigationItem.hidesBackButton = true
        self.navigationItem.title = ""
        self.navigationItem.titleView = nil

        let backButton = UIButton(type: .system)
        backButton.frame = CGRect(x: 0, y: 0, width: 36, height: 44)
        let config = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        if let chevron = UIImage(systemName: "chevron.backward", withConfiguration: config) {
            backButton.setImage(chevron.withRenderingMode(.alwaysTemplate), for: .normal)
        }
        backButton.tintColor = .white
        backButton.addTarget(self, action: #selector(leftAlignedTitleBackAction), for: .touchUpInside)

        let titleLabel = UILabel()
        titleLabel.text = text
        titleLabel.textAlignment = .left
        titleLabel.textColor = .white
        titleLabel.font = UIFont(name: "Stolzl-Medium", size: 17) ?? .systemFont(ofSize: 17)
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        applyCappedFrame(to: titleLabel, reservedTrailing: reservedTrailing)
        titleLabel.frame.origin = CGPoint(x: 36, y: 0)

        let width = 36 + titleLabel.bounds.width
        let container = SILNavBarButtonClusterView(frame: CGRect(x: 0, y: 0, width: width, height: 44))
        container.isUserInteractionEnabled = true
        container.addSubview(backButton)
        container.addSubview(titleLabel)

        let leftItem = UIBarButtonItem(customView: container)
        SILNavBarChrome.hideSharedBackground(on: leftItem)
        self.navigationItem.leftBarButtonItems = [leftItem]
        SILNavBarChrome.hideSharedBackground(on: navigationItem)
        if let navigationBar = navigationController?.navigationBar {
            SILNavBarChrome.flatten(on: navigationBar)
        }
    }

    @objc func leftAlignedTitleBackAction() {
        self.navigationController?.popViewController(animated: true)
    }

    /// Room for the pinned Up / Down / Delete cluster under Liquid Glass.
    private static let activityLogTrailingReserve: CGFloat = 160
    /// Sort + Delete only (Recent Activity Logs history).
    static let recentActivityHistoryTrailingReserve: CGFloat = 100

    /// Updates only the title label when the custom left-aligned nav bar is already in place.
    func updateLeftAlignedTitleText(_ text: String, reservedTrailing: CGFloat = activityLogTrailingReserve) {
        guard let container = navigationItem.leftBarButtonItems?.first?.customView,
              let titleLabel = container.subviews.compactMap({ $0 as? UILabel }).first else {
            setLeftAlignedTitle(text, reservedTrailing: reservedTrailing)
            return
        }
        titleLabel.text = text
        titleLabel.lineBreakMode = .byTruncatingTail
        applyCappedFrame(to: titleLabel, reservedTrailing: reservedTrailing)
        titleLabel.frame.origin = CGPoint(x: 36, y: 0)
        let width = 36 + titleLabel.bounds.width
        container.frame = CGRect(x: 0, y: 0, width: width, height: 44)
        let leftItem = UIBarButtonItem(customView: container)
        SILNavBarChrome.hideSharedBackground(on: leftItem)
        navigationItem.leftBarButtonItems = [leftItem]
    }

    private func applyCappedFrame(to titleLabel: UILabel, reservedTrailing: CGFloat) {
        let screenWidth = view.window?.bounds.width ?? UIScreen.main.bounds.width
        let reservedLeading: CGFloat = 36
        let horizontalPadding: CGFloat = 24
        let maxWidth = max(72, screenWidth - reservedTrailing - reservedLeading - horizontalPadding)
        let fitting = titleLabel.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: 44))
        titleLabel.frame = CGRect(x: titleLabel.frame.origin.x,
                                  y: 0,
                                  width: min(ceil(fitting.width), maxWidth),
                                  height: max(44, ceil(fitting.height)))
    }

    func configureActivityLogNavIconButton(_ button: UIButton,
                                           image: UIImage?,
                                           title: String,
                                           action: Selector) {
        button.isUserInteractionEnabled = true
        button.setImage(image?.withRenderingMode(.alwaysTemplate), for: .normal)
        button.tintColor = .white
        button.accessibilityLabel = title
        button.removeTarget(nil, action: nil, for: .allEvents)
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    /// Left: back + title in one custom view (flush leading — avoids centered `titleView`).
    /// Trailing: Up / Down / Delete via `pinnedTrailingGroup` so Liquid Glass cannot collapse them into ⋯.
    func installActivityLogNavigationBar(title: String,
                                         scrollToTopButton: UIButton,
                                         autoScrollButton: UIButton,
                                         deleteButton: UIButton) {
        setLeftAlignedTitle(title)
        navigationController?.navigationBar.tintColor = .white

        let buttonWidth: CGFloat = 36
        let height: CGFloat = 44
        [scrollToTopButton, autoScrollButton, deleteButton].enumerated().forEach { index, button in
            button.isUserInteractionEnabled = true
            button.tintColor = .white
            button.frame = CGRect(x: CGFloat(index) * buttonWidth, y: 0, width: buttonWidth, height: height)
        }

        let trailing = SILNavBarButtonClusterView(frame: CGRect(x: 0, y: 0, width: buttonWidth * 3, height: height))
        trailing.isUserInteractionEnabled = true
        trailing.addSubview(scrollToTopButton)
        trailing.addSubview(autoScrollButton)
        trailing.addSubview(deleteButton)

        let trailingItem = UIBarButtonItem(customView: trailing)
        SILNavBarChrome.hideSharedBackground(on: trailingItem)

        // Clear movable trailing items so they do not compete with the pinned group.
        navigationItem.rightBarButtonItem = nil
        navigationItem.rightBarButtonItems = nil
        navigationItem.pinnedTrailingGroup = UIBarButtonItemGroup(barButtonItems: [trailingItem],
                                                                  representativeItem: nil)

        SILNavBarChrome.hideSharedBackground(on: navigationItem)
        if let navigationBar = navigationController?.navigationBar {
            SILNavBarChrome.flatten(on: navigationBar)
        }
    }

    func updateActivityLogNavigationTitle(_ text: String) {
        updateLeftAlignedTitleText(text)
    }

    func setCustomBackButton(title: String = "Back", action: Selector) {
        self.navigationItem.hidesBackButton = true
        let backButton = UIButton(type: .system)
        backButton.frame = CGRect(x: 0, y: 0, width: 100, height: 44)
        if let backImage = UIImage(systemName: "chevron.backward") {
            backButton.setImage(backImage, for: .normal)
        }
        backButton.setTitle(title, for: .normal)
        backButton.setTitleColor(.white, for: .normal)
        backButton.titleLabel?.font = UIFont(name: "Stolzl-Medium", size: 17) ?? .systemFont(ofSize: 17)
        backButton.tintColor = .white
        backButton.contentHorizontalAlignment = .left
        backButton.addTarget(self, action: action, for: .touchUpInside)
        backButton.contentEdgeInsets = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 8)
        backButton.imageEdgeInsets = UIEdgeInsets(top: 0, left: -4, bottom: 0, right: 4)
        backButton.titleEdgeInsets = UIEdgeInsets(top: 0, left: 4, bottom: 0, right: -4)
        backButton.titleLabel?.setContentCompressionResistancePriority(.required, for: .horizontal)
        let backBarButton = UIBarButtonItem(customView: backButton)
        SILNavBarChrome.hideSharedBackground(on: backBarButton)
        self.navigationItem.leftBarButtonItem = backBarButton
        if let navigationBar = navigationController?.navigationBar {
            SILNavBarChrome.flatten(on: navigationBar)
        }
    }
}
