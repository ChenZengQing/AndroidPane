import Foundation

enum HostInfo {
    static var hardwareVirtualizationAvailable: Bool {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let result = sysctlbyname("kern.hv_support", &value, &size, nil, 0)
        return result == 0 && value == 1
    }

    static var physicalMemoryBytes: UInt64 {
        ProcessInfo.processInfo.physicalMemory
    }

    static var physicalMemoryMB: Int { Int(physicalMemoryBytes / 1_048_576) }
    static var coreCount: Int { ProcessInfo.processInfo.processorCount }

    static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    static let chipName = sysctlString("machdep.cpu.brand_string") ?? "Apple Silicon"

    static var recommendedGuestRAMMB: Int {
        let gb = Double(physicalMemoryBytes) / 1_073_741_824.0
        if gb >= 32 { return 4096 }
        if gb >= 16 { return 3072 }
        if gb >= 12 { return 2048 }
        return 1536
    }

    static var recommendedCores: Int {
        let cores = ProcessInfo.processInfo.processorCount
        if !hardwareVirtualizationAvailable {
            return max(2, min(4, cores - 1))
        }
        return max(2, min(4, cores / 2))
    }
}
