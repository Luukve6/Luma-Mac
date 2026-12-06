//
//  Log.swift
//  MacShift
//
//  Unified logging at .debug level: not persisted by default and close to
//  free when nobody is streaming it. Inspect with:
//    log stream --level debug --predicate 'subsystem == "nl.macshift.app"'
//

import os

enum Log {
    static let subsystem = "nl.macshift.app"
    static let core = Logger(subsystem: subsystem, category: "core")
    static let dock = Logger(subsystem: subsystem, category: "dock")
    static let switcher = Logger(subsystem: subsystem, category: "switcher")
    static let window = Logger(subsystem: subsystem, category: "window")
    static let permissions = Logger(subsystem: subsystem, category: "permissions")
}
