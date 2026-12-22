//
//  SILNavBarChrome.swift
//  BlueGecko
//
//  Flattens Liquid Glass shared backgrounds on navigation bar items so
//  left-aligned titles are not truncated, and replaces the system glass
//  back button with a flat white chevron (WiFi Throughput style).
//

import UIKit
import SwiftUI

enum SILNavBarChrome {

    static func hideSharedBackground(on item: UINavigationItem?) {
        guard let item else { return }
        let buttons = (item.leftBarButtonItems ?? []) + (item.rightBarButtonItems ?? [])
        for button in buttons {
            hideSharedBackground(on: button)
        }
        if let back = item.backBarButtonItem {
            hideSharedBackground(on: back)
        }
        if let left = item.leftBarButtonItem {
            hideSharedBackground(on: left)
        }
        if let right = item.rightBarButtonItem {
            hideSharedBackground(on: right)
        }
        if let pinned = item.pinnedTrailingGroup {
            for button in pinned.barButtonItems {
                hideSharedBackground(on: button)
            }
        }
    }

    static func hideSharedBackground(on barButtonItem: UIBarButtonItem) {
        if #available(iOS 26.0, *) {
            barButtonItem.hidesSharedBackground = true
            barButtonItem.sharesBackground = false
            barButtonItem.style = .plain
        }
        // Keep nav icons (e.g. logsIcon) white on the dark bar.
        if let image = barButtonItem.image {
            barButtonItem.image = image.withRenderingMode(.alwaysTemplate)
        }
        barButtonItem.tintColor = .white
        if let button = barButtonItem.customView as? UIButton {
            if let image = button.image(for: .normal) {
                button.setImage(image.withRenderingMode(.alwaysTemplate), for: .normal)
            }
            button.tintColor = .white
        }
    }

    static func flatten(on navigationBar: UINavigationBar) {
        hideSharedBackground(on: navigationBar.topItem)
        hideSharedBackground(on: navigationBar.backItem)
    }

    /// Replaces the system Liquid Glass back button with a flat white chevron.
    static func installFlatBackButtonIfNeeded(on viewController: UIViewController) {
        guard let navigationController = viewController.navigationController,
              navigationController.viewControllers.count > 1 else { return }

        let item = viewController.navigationItem
        guard !item.hidesBackButton else { return }

        let hasCustomLeft = item.leftBarButtonItem != nil
            || !(item.leftBarButtonItems?.isEmpty ?? true)
        guard !hasCustomLeft else {
            hideSharedBackground(on: item)
            return
        }

        let backButton = UIButton(type: .system)
        backButton.frame = CGRect(x: 0, y: 0, width: 36, height: 44)
        let config = UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        if let chevron = UIImage(systemName: "chevron.backward", withConfiguration: config) {
            backButton.setImage(chevron.withRenderingMode(.alwaysTemplate), for: .normal)
        }
        backButton.tintColor = .white
        backButton.addTarget(viewController,
                             action: #selector(UIViewController.sil_navBarChrome_popBack),
                             for: .touchUpInside)

        let backItem = UIBarButtonItem(customView: backButton)
        hideSharedBackground(on: backItem)
        item.hidesBackButton = true
        item.leftBarButtonItem = backItem
    }

    // MARK: - Lifecycle swizzle

    private static var didInstallLifecycleHooks = false

    static func installLifecycleHooks() {
        guard !didInstallLifecycleHooks else { return }
        didInstallLifecycleHooks = true

        swizzle(UIViewController.self,
                original: #selector(UIViewController.viewWillAppear(_:)),
                swizzled: #selector(UIViewController.sil_navBarChrome_viewWillAppear(_:)))
        swizzle(UIViewController.self,
                original: #selector(UIViewController.viewDidAppear(_:)),
                swizzled: #selector(UIViewController.sil_navBarChrome_viewDidAppear(_:)))
    }

    private static func swizzle(_ cls: AnyClass, original: Selector, swizzled: Selector) {
        guard
            let originalMethod = class_getInstanceMethod(cls, original),
            let swizzledMethod = class_getInstanceMethod(cls, swizzled)
        else { return }
        method_exchangeImplementations(originalMethod, swizzledMethod)
    }
}

extension ToolbarContent {
    @ToolbarContentBuilder
    func silHideSharedBackground() -> some ToolbarContent {
        if #available(iOS 26.0, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}

private extension UIViewController {
    @objc func sil_navBarChrome_viewWillAppear(_ animated: Bool) {
        sil_navBarChrome_viewWillAppear(animated)
        SILNavBarChrome.installFlatBackButtonIfNeeded(on: self)
        SILNavBarChrome.hideSharedBackground(on: navigationItem)
        if let navigationBar = navigationController?.navigationBar {
            SILNavBarChrome.flatten(on: navigationBar)
        }
    }

    @objc func sil_navBarChrome_viewDidAppear(_ animated: Bool) {
        sil_navBarChrome_viewDidAppear(animated)
        // Re-apply after screens configure bar items in viewWillAppear / viewDidLoad.
        SILNavBarChrome.installFlatBackButtonIfNeeded(on: self)
        SILNavBarChrome.hideSharedBackground(on: navigationItem)
        if let navigationBar = navigationController?.navigationBar {
            SILNavBarChrome.flatten(on: navigationBar)
        }
    }

    @objc func sil_navBarChrome_popBack() {
        navigationController?.popViewController(animated: true)
    }
}
