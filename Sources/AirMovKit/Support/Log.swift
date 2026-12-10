import Foundation
import os

/// Lightweight logging facade.
public enum Log {
    private static let logger = Logger(subsystem: "com.airmov.app", category: "AirMov")

    public static func debug(_ message: @autoclosure () -> String) {
        let text = message()
        logger.debug("\(text, privacy: .public)")
        #if DEBUG
        FileHandle.standardError.write(Data(("[AirMov] " + text + "\n").utf8))
        #endif
    }

    public static func info(_ message: @autoclosure () -> String) {
        let text = message()
        logger.info("\(text, privacy: .public)")
        #if DEBUG
        FileHandle.standardError.write(Data(("[AirMov] " + text + "\n").utf8))
        #endif
    }

    public static func error(_ message: @autoclosure () -> String) {
        let text = message()
        logger.error("\(text, privacy: .public)")
        #if DEBUG
        FileHandle.standardError.write(Data(("[AirMov] error: " + text + "\n").utf8))
        #endif
    }
}
