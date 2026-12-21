//
//  SILWifiThroughputDemoConfiguration.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation

enum SILWifiThroughputDemoConfiguration {
    static let demoName = "Wi-Fi Throughput"
    static let demoLabel = "Wi-Fi Throughput"

    enum SubDemo: String, CaseIterable {
        case tcpDownload = "TCP Download"
        case tcpUpload = "TCP Upload"
        case udpDownload = "UDP Download"
        case udpUpload = "UDP Upload"
        case tlsDownload = "TLS Download"
        case tlsUpload = "TLS Upload"
    }

    enum ServerRole: String {
        case client = "Client"
        case server = "Server"
    }

    static func sessionLabel(subDemo: SubDemo) -> String {
        "Wi-Fi Throughput (\(subDemo.rawValue))"
    }

    static func liveAggregateKey(subDemo: SubDemo) -> String {
        switch subDemo {
        case .tcpDownload: return "wifi_throughput_tcp_download_live"
        case .tcpUpload: return "wifi_throughput_tcp_upload_live"
        case .udpDownload: return "wifi_throughput_udp_download_live"
        case .udpUpload: return "wifi_throughput_udp_upload_live"
        case .tlsDownload: return "wifi_throughput_tls_download_live"
        case .tlsUpload: return "wifi_throughput_tls_upload_live"
        }
    }
}
