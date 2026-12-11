import Foundation

/// Checks whether the app was started with a debugger attached (e.g. via StikDebug).
/// Only then iOS allows the memory tricks a JIT needs.
enum JIT {
    @_silgen_name("csops")
    private static func csops(_ pid: pid_t, _ ops: UInt32, _ useraddr: UnsafeMutableRawPointer?, _ usersize: Int) -> Int32

    private static let csOpsStatus: UInt32 = 0
    private static let csDebugged: UInt32 = 0x1000_0000

    static var isAvailable: Bool {
        var flags: UInt32 = 0
        guard csops(getpid(), csOpsStatus, &flags, MemoryLayout<UInt32>.size) == 0 else { return false }
        return flags & csDebugged != 0
    }
}
