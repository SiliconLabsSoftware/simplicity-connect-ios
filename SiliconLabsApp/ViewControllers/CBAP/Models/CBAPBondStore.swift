import Foundation
import CoreBluetooth

/// Remembers centrals that completed authenticated Digital after CBAP pairing.
///
/// In-memory only for the current peripheral server lifetime. Persisting across
/// Stop/Disconnect / app relaunch caused stale skips after the user forgot the
/// device in Settings or reset the peer (passkey never shown again until app delete).
enum CBAPBondStore {
    private static let legacyDefaultsKey = "CBAPBondedCentralIdentifiers"
    private static var bondedIds = Set<String>()

    static func isBonded(_ central: CBCentral) -> Bool {
        bondedIds.contains(central.identifier.uuidString)
    }

    /// Exact central id only — do not migrate arbitrary new ids (device reset must re-pair).
    static func resolveBonded(_ central: CBCentral) -> Bool {
        isBonded(central)
    }

    static func remember(_ central: CBCentral) {
        bondedIds.insert(central.identifier.uuidString)
    }

    static func forget(_ central: CBCentral) {
        bondedIds.remove(central.identifier.uuidString)
    }

    /// Call when tearing down / starting a fresh `CBPeripheralManager`.
    static func forgetAll() {
        bondedIds = []
        // Drop any pre-fix persisted ids so old installs cannot keep skipping passkey.
        UserDefaults.standard.removeObject(forKey: legacyDefaultsKey)
    }
}

/// Remembers EFR peripherals that this phone authenticated as central.
///
/// Persisted, because iOS keeps the bond across app launches. A stale entry
/// (bond deleted on either side) is dropped by `CentralSession` after the
/// encrypted Digital write fails or the link closes, so the next attempt runs CBAP.
enum CBAPPeripheralBondStore {
    private static let defaultsKey = "CBAPBondedPeripheralIdentifiers"

    private static var bondedIds: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: defaultsKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: defaultsKey) }
    }

    static func isBonded(_ peripheral: CBPeripheral) -> Bool {
        bondedIds.contains(peripheral.identifier.uuidString)
    }

    static func remember(_ peripheral: CBPeripheral) {
        bondedIds.insert(peripheral.identifier.uuidString)
    }

    static func forget(_ peripheral: CBPeripheral) {
        bondedIds.remove(peripheral.identifier.uuidString)
    }
}
