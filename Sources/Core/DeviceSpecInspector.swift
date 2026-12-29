import Foundation
import UIKit

enum DeviceAITier: String {
    case compact = "Compact (4 GB RAM)"
    case balanced = "Balanced (6 GB RAM)"
    case pro = "Pro (8 GB+ RAM)"

    var safeMaxModelGB: Double {
        switch self {
        case .compact: return 1.2
        case .balanced: return 2.3
        case .pro: return 2.8 // Safe sideload Jetsam cap without Increased Memory Limit entitlement
        }
    }

    var recommendationSummary: String {
        switch self {
        case .compact:
            return "Best fit: 1B–1.7B Q4_K_M models (~0.8–1.1 GB) for fast, crash-free offline chat."
        case .balanced:
            return "Best fit: 1.5B–3B Q4_K_M models (~1.0–2.1 GB) for strong reasoning & fast Metal speed."
        case .pro:
            return "Best fit: 3B Q4_K_M (~2.0 GB) for zero-crash sideloaded speed; 7B+ requires Increased Memory Limit."
        }
    }
}

struct DeviceHardwareProfile {
    let machineId: String
    let friendlyModel: String
    let totalRAMGB: Double
    let cpuCores: Int
    let freeStorageGB: Double
    let tier: DeviceAITier

    static func current() -> DeviceHardwareProfile {
        let machine = hardwareMachineId()
        let ramBytes = ProcessInfo.processInfo.physicalMemory
        let ramGB = Double(ramBytes) / 1_073_741_824.0
        let cores = ProcessInfo.processInfo.activeProcessorCount

        var freeGB: Double = 0
        if let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
           let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let avail = values.volumeAvailableCapacityForImportantUsage {
            freeGB = Double(avail) / 1_073_741_824.0
        }

        let tier: DeviceAITier
        if ramGB >= 7.2 {
            tier = .pro
        } else if ramGB >= 5.2 {
            tier = .balanced
        } else {
            tier = .compact
        }

        return DeviceHardwareProfile(
            machineId: machine,
            friendlyModel: friendlyDeviceName(for: machine),
            totalRAMGB: ramGB,
            cpuCores: cores,
            freeStorageGB: freeGB,
            tier: tier
        )
    }

    private static func hardwareMachineId() -> String {
        var size: Int = 0
        sysctlbyname("hw.machine", nil, &size, nil, 0)
        var machine = [CChar](repeating: 0, count: max(1, size))
        sysctlbyname("hw.machine", &machine, &size, nil, 0)
        return String(cString: machine)
    }

    private static func friendlyDeviceName(for id: String) -> String {
        let map: [String: String] = [
            "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max",
            "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12", "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
            "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max", "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13",
            "iPhone14,6": "iPhone SE (3rd gen)", "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
            "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max", "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
            "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
            "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max", "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus"
        ]
        return map[id] ?? id
    }
}
