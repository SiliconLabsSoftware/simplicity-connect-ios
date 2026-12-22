//
//  SILAppDelegate.swift
//  BlueGecko
//
//  Created by Hubert Drogosz on 23/06/2022.
//  Copyright © 2022 SiliconLabs. All rights reserved.
//

import Foundation
import UIKit
import SwiftUI
//import Fabric
//import Crashlytics
import CoreHaptics
import CocoaLumberjack

class SILAppDelegate : UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    
    static var supportsHaptics: Bool = false
    
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {
        ThemeManager.shared.apply(theme: .red)
        SILAppearance.setupAppearance()
        SILNavBarChrome.installLifecycleHooks()
        
        let hapticCapability = CHHapticEngine.capabilitiesForHardware()
        SILAppDelegate.supportsHaptics = hapticCapability.supportsHaptics
        debugPrint("Device supports haptics? \(SILAppDelegate.supportsHaptics)")
        
        //Fabric.with([Crashlytics.sharedInstance()])
        SILRealmConfiguration.updateRealmConfigurationIfNeeded()
        SILDemoActivityLogService.shared.recoverSessionsInterruptedByTermination()
        // Delete Activity Log sessions older than 10 days (shared across all demos).
        SILDemoActivityLogService.shared.purgeExpiredSessions()
        SILBluetoothModelManager.shared().populateModels()
        SILBrowserLogViewModel.sharedInstance().clearLogs()
        SILBrowserConnectionsViewModel.sharedInstance().centralManager = SILCentralManager(serviceUUIDs: [])
        // ESL Display/Upload image copies must not survive process kill.
        SILESLKnownImagesStore.clearSession()
        
        setupLogs()
        
        return true
    }

    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Default Configuration",
                                                 sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SILSceneDelegate.self
        return configuration
    }

    private func setupLogs() {
        DDLog.add(DDOSLogger.sharedInstance)
        
        let fileLogger: DDFileLogger = DDFileLogger() // File Logger
        fileLogger.rollingFrequency = 60 * 60 * 24 // 24 hours
        fileLogger.logFileManager.maximumNumberOfLogFiles = 30
        fileLogger.maximumFileSize = 1024 * 1024 * 10 // 10 MiB
        DDLog.add(fileLogger)
        //SBMLogger.sharedInstance().delegate = self;
    }
}
