//
//  SILTimeoutTimer.swift
//  BlueGecko
//
//  Created by Grzegorz Janosz on 06/12/2021.
//  Copyright © 2021 SiliconLabs. All rights reserved.
//

import Foundation

class SILTimeoutTimer {
    private var readTimer: WeakTimer?
    private var timeoutTimer: WeakTimer?

    private(set) var isRunning = false
    
    private let timeoutExceedAction: () -> ()
    private let action: () -> ()
    private let interval: TimeInterval
    private let timeout: TimeInterval
    
    init(action: @escaping () -> (), timeoutExceedAction: @escaping () -> (), interval: TimeInterval , timeout: TimeInterval) {
        self.action = action
        self.timeoutExceedAction = timeoutExceedAction
        self.timeout = timeout
        self.interval = interval
    }

    /// Starts the timeout watchdog and optionally fires the interval action on a repeating timer.
    public func start(repeating: Bool = true, fireImmediately: Bool = false) {
        guard !isRunning else { return }
        isRunning = true
        self.setTimeout()
        if repeating {
            self.readTimer = WeakTimer.scheduledTimer(interval, repeats: true) {
                self.action()
            }
            self.readTimer?.start()
        }
        if fireImmediately {
            self.action()
        }
    }
    
    public func stop() {
        isRunning = false
        stopTimeout()
        stopReadTimer()
    }
    
    private func stopReadTimer() {
        self.readTimer?.stop()
        self.readTimer = nil
    }
    
    private func setTimeout() {
        self.timeoutTimer = WeakTimer.scheduledTimer(timeout, repeats: false) {
            self.stopReadTimer()
            self.timeoutExceedAction()
        }
    }
    
    private func stopTimeout() {
        self.timeoutTimer?.stop()
        self.timeoutTimer = nil
    }
}
