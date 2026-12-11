//
//  AirPodsMonitor.swift
//  MacShift
//
//  Notices AirPods (and Beats) connecting, through IOBluetooth's public
//  connect notifications. Battery levels come from `system_profiler
//  SPBluetoothDataType`, Apple's own reporting tool, run once per
//  connection — there is no public API for them.
//

import AppKit
import IOBluetooth

struct AirPodsInfo: Equatable {
    var name: String
    var symbol: String
    /// Lowest of the buds (or the single level for AirPods Max / Beats).
    var battery: Int?
    var caseBattery: Int?
}

final class AirPodsMonitor: NSObject {
    var onConnect: (AirPodsInfo) -> Void = { _ in }
    var onBattery: (AirPodsInfo) -> Void = { _ in }

    private var connectNote: IOBluetoothUserNotification?
    private var startedAt = Date()

    func start() {
        guard connectNote == nil else { return }
        startedAt = Date()
        connectNote = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
    }

    func stop() {
        connectNote?.unregister()
        connectNote = nil
    }

    @objc private func connected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        // Registering reports devices that are already connected: skip those.
        guard Date().timeIntervalSince(startedAt) > 3 else { return }
        let name = device.name ?? ""
        guard Self.isHeadphones(name: name, majorClass: device.deviceClassMajor) else { return }
        var info = AirPodsInfo(name: name, symbol: Self.symbol(for: name), battery: nil, caseBattery: nil)
        onConnect(info)
        let address = Self.normalize(device.addressString ?? "")
        // Levels appear a moment after the link is up.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let levels = Self.batteryLevels(address: address) else { return }
            info.battery = levels.0
            info.caseBattery = levels.1
            DispatchQueue.main.async { self?.onBattery(info) }
        }
    }

    static func isHeadphones(name: String, majorClass: BluetoothDeviceClassMajor) -> Bool {
        let n = name.lowercased()
        return n.contains("airpods") || n.contains("beats") || n.contains("powerbeats")
    }

    static func symbol(for name: String) -> String {
        let n = name.lowercased()
        let candidates: [String]
        if n.contains("max") { candidates = ["airpodsmax"] }
        else if n.contains("pro") { candidates = ["airpods.pro", "airpodspro"] }
        else if n.contains("beats") { candidates = ["beats.headphones", "headphones"] }
        else { candidates = ["airpods.gen4", "airpods.gen3", "airpods"] }
        return candidates.first { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil } ?? "headphones"
    }

    static func normalize(_ address: String) -> String {
        address.lowercased().replacingOccurrences(of: "-", with: ":")
    }

    /// (buds, case) percentages for the device with this address.
    static func batteryLevels(address: String) -> (Int?, Int?)? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let root = (json["SPBluetoothDataType"] as? [[String: Any]])?.first,
              let connected = root["device_connected"] as? [[String: Any]] else { return nil }
        let percent = { (v: Any?) -> Int? in (v as? String).flatMap { Int($0.trimmingCharacters(in: CharacterSet(charactersIn: "% "))) } }
        for entry in connected {
            for (_, value) in entry {
                guard let info = value as? [String: Any],
                      normalize(info["device_address"] as? String ?? "") == address else { continue }
                let buds = [percent(info["device_batteryLevelLeft"]), percent(info["device_batteryLevelRight"]),
                            percent(info["device_batteryLevelMain"])].compactMap { $0 }
                return (buds.min(), percent(info["device_batteryLevelCase"]))
            }
        }
        return nil
    }
}
