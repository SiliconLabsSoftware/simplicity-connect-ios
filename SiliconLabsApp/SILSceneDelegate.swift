//
//  SILSceneDelegate.swift
//  BlueGecko
//
//  Copyright © SiliconLabs. All rights reserved.
//

import UIKit
import SwiftUI

class SILSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }

        let window = UIWindow(windowScene: windowScene)
        window.tintColor = UIColor.appPrimaryBrand
        window.rootViewController = UIHostingController(rootView: MainNavigationView())
        window.makeKeyAndVisible()
        self.window = window

        // Keep AppDelegate.window in sync for legacy UIApplication.shared.windows / delegate lookups.
        if let appDelegate = UIApplication.shared.delegate as? SILAppDelegate {
            appDelegate.window = window
        }
    }
}
