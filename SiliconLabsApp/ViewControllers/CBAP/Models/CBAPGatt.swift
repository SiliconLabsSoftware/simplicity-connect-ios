import Foundation
import CoreBluetooth

/// CBAP GATT UUIDs for the EFR firmware.
struct CBAPServiceUUID {
    static let cbap         = CBUUID(string: "D8818CC6-8147-414D-918E-DD40D0285610")
    /// 16-bit form matches board ATT discovery.
    static let automationIO = CBUUID(string: "1815")
}

struct CBAPCharUUID {
    /// Batch Certificate Server (indicate)
    static let batchCertServer  = CBUUID(string: "31186937-191A-402E-81B5-9E8E5B3D4CE9")
    /// Batch Certificate Client (write)
    static let batchCertClient  = CBUUID(string: "315FD0F9-08AA-4A69-B6BD-DAF6A2F325CA")
    /// Device Certificate Server (indicate)
    static let deviceCertServer = CBUUID(string: "BB980811-8CE7-48C3-9B64-DC9BCEA6EF16")
    /// Device Certificate Client (write)
    static let deviceCertClient = CBUUID(string: "0CF6DA9E-16F5-4FC9-99A2-AD4D84FD5066")
    /// Session key of the peripheral (indicate). 129 bytes: 04‖X‖Y ‖ ECDSA(r‖s).
    static let sessionKeyServer = CBUUID(string: "1E8D4B2F-3E9D-5FCC-AB5B-9E6F4D4C7288")
    /// Session key of the central (write).
    static let sessionKeyClient = CBUUID(string: "0D7C3A1F-2D8C-4EBB-9AA4-8F5E3C2B6177")
    /// Encrypted pairing parameters of the peripheral (indicate). 21 bytes.
    static let pairingParametersServer = CBUUID(string: "30AF514F-50BF-61EE-CDD7-B091906F946E")
    /// Automation IO Digital
    static let digital          = CBUUID(string: "2A56")

    static let allCBAP: [CBUUID] = [
        batchCertServer, batchCertClient,
        deviceCertServer, deviceCertClient,
        sessionKeyServer, sessionKeyClient,
        pairingParametersServer
    ]
}

extension CBManagerState {
    var bleLogLabel: String {
        switch self {
        case .unknown:      return "unknown"
        case .resetting:    return "resetting"
        case .unsupported:  return "unsupported"
        case .unauthorized: return "unauthorized"
        case .poweredOff:   return "poweredOff"
        case .poweredOn:    return "poweredOn"
        @unknown default:   return "other(\(rawValue))"
        }
    }
}
