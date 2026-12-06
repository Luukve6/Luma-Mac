//
//  AppInfo.swift
//  MacShift
//

import Foundation
import ServiceManagement

enum AppInfo {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    static var architecture: String {
        #if arch(arm64)
        let compiled = "arm64 (native Apple Silicon)"
        #else
        let compiled = "x86_64"
        #endif
        return isTranslated ? "\(compiled), running under Rosetta" : compiled
    }

    /// True when running under Rosetta translation.
    static var isTranslated: Bool {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("sysctl.proc_translated", &value, &size, nil, 0) == 0 && value == 1
    }

    static var isNativeAppleSilicon: Bool {
        #if arch(arm64)
        return !isTranslated
        #else
        return false
        #endif
    }

    /// Same figure Activity Monitor shows as "Memory".
    static var physicalFootprintMB: Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
}

/// Launch at login through the native ServiceManagement login item.
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    static var requiresApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    @discardableResult
    static func set(_ enabled: Bool) -> Bool {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return true
        } catch {
            Log.core.error("login item: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
