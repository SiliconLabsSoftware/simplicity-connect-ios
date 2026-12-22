//
//  UIViewController+Toast.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 11/05/2020.
//  Copyright © 2020 SiliconLabs. All rights reserved.
//

import UIKit

@objc
public enum ToastPosition: Int {
    case top
    case bottom
}

@objc
public enum ToastType: Int {
    case disconnectionError
    case gattPropertiesError
    case info
    case characteristicPasteAlert
    case characteristicError
    case advertiserTimeLimitError
    case internetInfo
}

@objc
extension UIViewController {
    /// True for `UIHostingController` and subclasses (e.g. `CBAPDemoHostingController`).
    private var isHostingController: Bool {
        var current: AnyClass? = type(of: self)
        while let cls = current {
            if String(describing: cls).contains("UIHostingController") { return true }
            current = class_getSuperclass(cls)
        }
        // Fallback: SwiftUI root view type name contains HostingView.
        return String(describing: type(of: view)).contains("HostingView")
    }

    /// Avoid adding UIKit subviews directly to UIHostingController.view (unsupported by SwiftUI).
    private func toastHostView() -> UIView {
        if isHostingController {
            return navigationController?.view ?? view.window ?? view
        }
        return view
    }

    @objc
    func showToast(message: String, toastType: ToastType, completion: @escaping () -> ()) {
        showToast(message: message, toastType: toastType, shouldHasSizeOfText: false, completion: completion)
    }
    
    @objc
    func showToast(message : String, toastType: ToastType, shouldHasSizeOfText: Bool, completion: @escaping () -> ()) {
        let animationDuration = 5.0
        let hostView = toastHostView()
        let toastLabel = getToastLabel(shouldHasSizeOfText: shouldHasSizeOfText, withMessage: message, toastType: toastType, hostView: hostView)
        hostView.addSubview(toastLabel)
                
        UIView.animate(withDuration: 1, delay: 0.2, options: .curveEaseOut, animations: {
            toastLabel.alpha = 1
        }) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + animationDuration) {
                UIView.animate(withDuration: 1) {
                    toastLabel.alpha = 0
                    toastLabel.removeFromSuperview()
                }
                completion()
            }
        }
    }
    
    @objc
    func getToastLabel(shouldHasSizeOfText:Bool, withMessage message: String, toastType: ToastType) -> UILabel {
        getToastLabel(shouldHasSizeOfText: shouldHasSizeOfText, withMessage: message, toastType: toastType, hostView: toastHostView())
    }

    private func getToastLabel(shouldHasSizeOfText: Bool, withMessage message: String, toastType: ToastType, hostView: UIView) -> UILabel {
        let values = displayParameters(for: toastType)
        let toastMargin = values.margin
        let toastTopSpacing = values.topSpacing
        let toastLabel = UILabel()
        if shouldHasSizeOfText {
            let toastSize = countSizeOfText(message, withFont: UIFont.helveticaNeueMedium(size: 14.0)!)
            toastLabel.frame =  CGRect(x: (hostView.frame.width - toastSize.width - toastMargin) / 2, y: hostView.safeAreaInsets.top + toastTopSpacing, width: toastSize.width + toastMargin, height: toastSize.height + toastMargin)
        }
        else {
            let toastHeight = values.height
            toastLabel.frame = CGRect(x: toastMargin, y: hostView.safeAreaInsets.top + toastTopSpacing, width: hostView.frame.size.width - 2 * toastMargin, height: toastHeight)
        }
        toastLabel.backgroundColor = values.backgroundColor.withAlphaComponent(0.8)
        toastLabel.textColor = values.labelTextColor
        toastLabel.font = UIFont.helveticaNeueMedium(size: 14.0)
        toastLabel.textAlignment = .center
        toastLabel.numberOfLines = 0
        toastLabel.text = message
        toastLabel.alpha = 0.0
        toastLabel.layer.cornerRadius = CornerRadiusStandardValue
        toastLabel.clipsToBounds = true
        return toastLabel
    }
    
      func showToast(message: String, toastType: ToastType, shouldHasSizeOfText: Bool, position: ToastPosition = .top, completion: @escaping () -> ()) {
          let animationDuration = 5.0
          let hostView = toastHostView()
          let toastLabel = getToastLabel(shouldHasSizeOfText: shouldHasSizeOfText, withMessage: message, toastType: toastType, position: position, hostView: hostView)
          hostView.addSubview(toastLabel)
          
          UIView.animate(withDuration: 1, delay: 0.2, options: .curveEaseOut, animations: {
              toastLabel.alpha = 1
          }) { _ in
              DispatchQueue.main.asyncAfter(deadline: .now() + animationDuration) {
                  UIView.animate(withDuration: 1) {
                      toastLabel.alpha = 0
                      toastLabel.removeFromSuperview()
                  }
                  completion()
              }
          }
      }
    
     func getToastLabel(shouldHasSizeOfText: Bool, withMessage message: String, toastType: ToastType, position: ToastPosition = .top) -> UILabel {
         getToastLabel(shouldHasSizeOfText: shouldHasSizeOfText, withMessage: message, toastType: toastType, position: position, hostView: toastHostView())
     }

     private func getToastLabel(shouldHasSizeOfText: Bool, withMessage message: String, toastType: ToastType, position: ToastPosition, hostView: UIView) -> UILabel {
         let values = displayParameters(for: toastType)
         let toastMargin = values.margin
         let toastTopSpacing = values.topSpacing
         let toastLabel = UILabel()
         let toastHeight = values.height
         let yPosition: CGFloat
         if position == .top {
             yPosition = hostView.safeAreaInsets.top + toastTopSpacing
         } else {
             yPosition = hostView.frame.height - toastHeight - toastMargin - hostView.safeAreaInsets.bottom
         }
         if shouldHasSizeOfText {
             let toastSize = countSizeOfText(message, withFont: UIFont.helveticaNeueMedium(size: 14.0)!)
             toastLabel.frame = CGRect(x: (hostView.frame.width - toastSize.width - toastMargin) / 2, y: yPosition, width: toastSize.width + toastMargin, height: toastSize.height + toastMargin)
         } else {
             toastLabel.frame = CGRect(x: toastMargin, y: yPosition, width: hostView.frame.size.width - 2 * toastMargin, height: toastHeight)
         }
         toastLabel.backgroundColor = values.backgroundColor.withAlphaComponent(0.8)
         toastLabel.textColor = values.labelTextColor
         toastLabel.font = UIFont.helveticaNeueMedium(size: 14.0)
         toastLabel.textAlignment = .center
         toastLabel.numberOfLines = 0
         toastLabel.text = message
         toastLabel.alpha = 0.0
         toastLabel.layer.cornerRadius = CornerRadiusStandardValue
         toastLabel.clipsToBounds = true
         return toastLabel
     }
    
    private func countSizeOfText(_ text: String, withFont font: UIFont) -> CGSize {
        return text.size(withAttributes: [.font: font])
    }
    
    @nonobjc
    private func displayParameters(for toastType: ToastType) -> (delay: Double, height: CGFloat, margin: CGFloat,  topSpacing: CGFloat, labelTextColor: UIColor, backgroundColor: UIColor) {
        switch toastType {
        case .disconnectionError:
            return (3.0, 60.0, 16.0, 24.0, UIColor.white, UIColor.appPrimaryBrand)
        case .gattPropertiesError:
            return (3.0, 60.0, 16.0, 24.0, UIColor.white, UIColor.appPrimaryBrand)
        case .info:
            return (3.0, 40.0, 32.0, 15.0, UIColor.black, UIColor.sil_bgGrey())
        case .characteristicPasteAlert:
            return (3.0, 60.0, 32.0, 24.0, UIColor.white, UIColor.appPrimaryBrand)
        case .characteristicError:
            return (3.0, 60.0, 16.0, 24.0, UIColor.white, UIColor.appPrimaryBrand)
        case .advertiserTimeLimitError:
            return (3.0, 60.0, 32.0, 24.0, UIColor.white, UIColor.appPrimaryBrand)
        case .internetInfo:
            return (3.0, 60.0, 32.0, 24.0, UIColor.white, UIColor.sil_green())
        @unknown default:
            return (0.0, 0.0, 0.0, 0.0, UIColor.white, .white)
        }
    }
    
    private static let navigationAccentLineTag = 99888
    private static let navigationWhiteLineTag = 99889

    @objc
    func addRedLineBelowNavigationBar() {
        addLineBelowNavigationBar(color: UIColor.appPrimaryBrand, tag: Self.navigationAccentLineTag)
    }

    /// Places the red accent line directly under AnchorView
    func addRedLineBelowNavigationBar(below anchorView: UIView) {
        addLineBelowNavigationBar(color: UIColor.appPrimaryBrand,
                                  tag: Self.navigationAccentLineTag,
                                  below: anchorView)
    }

    @objc
    func addWhiteLineBelowNavigationBar() {
        addLineBelowNavigationBar(color: .white, tag: Self.navigationWhiteLineTag)
    }

    func addLineBelowNavigationBar(color: UIColor) {
        addLineBelowNavigationBar(color: color, tag: Self.navigationAccentLineTag)
    }

    func addLineBelowNavigationBar(color: UIColor, tag: Int, below anchorView: UIView? = nil) {
        // UIHostingController.view must not gain UIKit subviews (iOS runtime warning / broken hierarchy).
        // Draw the accent on the navigation bar instead; SwiftUI screens can also paint their own line.
        if isHostingController {
            addNavigationAccentLine(to: navigationController?.navigationBar, color: color, tag: tag)
            return
        }

        view.viewWithTag(tag)?.removeFromSuperview()

        let line = UIView()
        line.tag = tag
        line.backgroundColor = color
        line.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(line)

        let top = anchorView.map { line.topAnchor.constraint(equalTo: $0.bottomAnchor) }
            ?? line.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor)

        NSLayoutConstraint.activate([
            top,
            line.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            line.heightAnchor.constraint(equalToConstant: 1.0)
        ])
        view.bringSubviewToFront(line)
    }

    /// Removes accent lines previously attached to the navigation bar (hosting-controller path).
    @objc
    func removeNavigationAccentLinesFromNavigationBar() {
        guard let navigationBar = navigationController?.navigationBar else { return }
        navigationBar.viewWithTag(Self.navigationAccentLineTag)?.removeFromSuperview()
        navigationBar.viewWithTag(Self.navigationWhiteLineTag)?.removeFromSuperview()
    }

    private func addNavigationAccentLine(to navigationBar: UINavigationBar?, color: UIColor, tag: Int) {
        guard let navigationBar else { return }
        navigationBar.viewWithTag(tag)?.removeFromSuperview()
        // Clear any legacy line that may have been added to the hosting view before this fix.
        view.viewWithTag(tag)?.removeFromSuperview()

        let line = UIView()
        line.tag = tag
        line.backgroundColor = color
        line.translatesAutoresizingMaskIntoConstraints = false
        navigationBar.addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: navigationBar.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: navigationBar.trailingAnchor),
            line.bottomAnchor.constraint(equalTo: navigationBar.bottomAnchor),
            line.heightAnchor.constraint(equalToConstant: 1.0)
        ])
    }

    class func topViewController(controller: UIViewController? = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first?.rootViewController) -> UIViewController? {
        if let navigationController = controller as? UINavigationController {
            return topViewController(controller: navigationController.visibleViewController)
        }
        if let tabController = controller as? UITabBarController {
            if let selected = tabController.selectedViewController {
                return topViewController(controller: selected)
            }
        }
        if let presented = controller?.presentedViewController {
            return topViewController(controller: presented)
        }
        return controller
    }
    
    func addObserverForDisplayToastResponse() {
        NotificationCenter.default.addObserver(self, selector:#selector(displayToast(_:)), name: NSNotification.Name(rawValue: SILNotificationDisplayToastResponse), object: nil)
    }
    
    @objc private func displayToast(_ notification: Notification) {
        let ErrorMessage = notification.userInfo?[SILNotificationKeyDescription] as? String ?? ""
        self.showToast(message: ErrorMessage, toastType: .disconnectionError) {
            NotificationCenter.default.post(name: NSNotification.Name(rawValue: SILNotificationDisplayToastRequest), object: nil)
        }
    }
}
