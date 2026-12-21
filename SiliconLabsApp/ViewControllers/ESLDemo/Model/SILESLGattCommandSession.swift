//
//  SILESLGattCommandSession.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation
import CoreBluetooth

/// Owns timeout + one-shot completion for a GATT command runner.
/// Prevents late timeouts from clearing a newer runner's `peripheral.delegate`.
final class SILESLGattCommandSession {
    private weak var peripheral: CBPeripheral?
    private weak var owner: (NSObject & CBPeripheralDelegate)?
    private var timer: Timer?
    private(set) var isFinished = false
    
    init(peripheral: CBPeripheral) {
        self.peripheral = peripheral
    }
    
    func attach(owner: NSObject & CBPeripheralDelegate) {
        self.owner = owner
        peripheral?.delegate = owner
    }
    
    func startTimeout(_ timeout: TimeInterval, onTimeout: @escaping () -> Void) {
        cancelTimeout()
        DispatchQueue.main.async { [weak self] in
            guard let self = self, !self.isFinished else { return }
            self.timer = Timer.scheduledTimer(withTimeInterval: timeout, repeats: false) { [weak self] _ in
                guard let self = self, !self.isFinished else { return }
                onTimeout()
            }
        }
    }
    
    func cancelTimeout() {
        timer?.invalidate()
        timer = nil
    }
    
    /// Returns `true` the first time a command completes. Later calls are ignored.
    @discardableResult
    func complete(clearDelegate: Bool = true) -> Bool {
        guard !isFinished else { return false }
        isFinished = true
        cancelTimeout()
        if clearDelegate,
           let owner = owner,
           peripheral?.delegate === owner {
            peripheral?.delegate = nil
        }
        return true
    }
}
