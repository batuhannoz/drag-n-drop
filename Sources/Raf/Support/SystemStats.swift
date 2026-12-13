import Darwin
import Foundation

/// One snapshot of the machine's live stats, shown by the opt-in
/// closed-island widgets (CPU / memory / network). CPU and network are
/// rates/differences, so the very first sample after sampling starts
/// only establishes the baseline and leaves them `nil`; memory is an
/// absolute reading and is available immediately.
struct SystemStatsSample: Equatable, Sendable {
    /// Overall CPU busy percentage (0...100) since the previous sample.
    var cpuPercent: Double?
    /// Share of physical memory in use (0...100).
    var memoryUsedPercent: Double
    var memoryUsedBytes: UInt64
    var memoryTotalBytes: UInt64
    /// Aggregate download/upload throughput in bytes per second.
    var downloadBytesPerSecond: Double?
    var uploadBytesPerSecond: Double?
}

/// Samples CPU, memory, and network usage straight from Mach/Darwin —
/// no external processes, no entitlements. Rates need two samples, so
/// the sampler remembers the previous tick/counter readings between
/// calls. Feed it from a slow timer (2s is plenty for a wing readout)
/// and only while at least one system widget is enabled.
final class SystemStatsSampler {
    private var previousCPUTicks: [UInt32]?
    private var previousNetwork: (downloaded: UInt64, uploaded: UInt64, date: Date)?

    /// Forgets the baseline, so the next sample behaves like the first
    /// one (CPU/network rates `nil` again).
    func reset() {
        previousCPUTicks = nil
        previousNetwork = nil
    }

    func sample(now: Date = Date()) -> SystemStatsSample {
        // CPU: difference between successive tick counters.
        let currentTicks = Self.readCPUTicks()
        var cpuPercent: Double?
        if let currentTicks {
            if let previousCPUTicks {
                cpuPercent = Self.cpuPercent(previous: previousCPUTicks, current: currentTicks)
            }
            previousCPUTicks = currentTicks
        }

        // Memory: absolute, works on the first sample. "Used" follows
        // Activity Monitor — app (active) + wired + compressed pages.
        // Counting everything that isn't literally free would report
        // ~99% forever, because inactive cache pages (reclaimable on
        // demand) are supposedly "used" by that math.
        let totalBytes = ProcessInfo.processInfo.physicalMemory
        let memoryUsedBytes = min(totalBytes, Self.readUsedMemoryBytes())

        // Network: difference between successive byte counters.
        let (downloaded, uploaded) = Self.readNetworkCounters()
        var downloadRate: Double?
        var uploadRate: Double?
        if let previousNetwork {
            let elapsed = now.timeIntervalSince(previousNetwork.date)
            if let rates = Self.byteRates(
                previousDownloaded: previousNetwork.downloaded,
                previousUploaded: previousNetwork.uploaded,
                currentDownloaded: downloaded,
                currentUploaded: uploaded,
                elapsedSeconds: elapsed
            ) {
                downloadRate = rates.downloadBytesPerSecond
                uploadRate = rates.uploadBytesPerSecond
            }
        }
        previousNetwork = (downloaded: downloaded, uploaded: uploaded, date: now)

        return SystemStatsSample(
            cpuPercent: cpuPercent,
            memoryUsedPercent: Self.memoryUsage(totalBytes: totalBytes, usedBytes: memoryUsedBytes),
            memoryUsedBytes: memoryUsedBytes,
            memoryTotalBytes: totalBytes,
            downloadBytesPerSecond: downloadRate,
            uploadBytesPerSecond: uploadRate
        )
    }

    // MARK: - Pure math (unit-testable)

    /// Overall busy percentage between two `host_cpu_load_info` tick
    /// snapshots (user/system/idle/nice). Tick `2` is idle. Deltas use
    /// wrapping subtraction so a counter wrap reads as a large jump
    /// rather than trapping; `nil` when there is no elapsed tick time.
    static func cpuPercent(previous: [UInt32], current: [UInt32]) -> Double? {
        let count = min(previous.count, current.count)
        guard count > 2 else { return nil }

        var total: UInt64 = 0
        var idle: UInt64 = 0
        for index in 0..<count {
            let delta = UInt64(current[index] &- previous[index])
            total += delta
            if index == 2 { idle = delta }
        }
        guard total > 0 else { return nil }
        let busy = total >= idle ? total - idle : 0
        return Double(busy) / Double(total) * 100
    }

    /// Percentage of `totalBytes` in `usedBytes`, clamped to 0...100
    /// (a used reading can momentarily exceed the reported total on
    /// weird readings, and a zero total must not divide by zero).
    static func memoryUsage(totalBytes: UInt64, usedBytes: UInt64) -> Double {
        guard totalBytes > 0 else { return 0 }
        let percent = Double(usedBytes) / Double(totalBytes) * 100
        return min(100, max(0, percent))
    }

    /// Per-second rates between two cumulative byte counters. A
    /// counter that went backwards (interface reset) contributes 0
    /// for that direction instead of a bogus negative/huge rate.
    static func byteRates(
        previousDownloaded: UInt64,
        previousUploaded: UInt64,
        currentDownloaded: UInt64,
        currentUploaded: UInt64,
        elapsedSeconds: Double
    ) -> (downloadBytesPerSecond: Double, uploadBytesPerSecond: Double)? {
        guard elapsedSeconds > 0 else { return nil }
        let downloaded =
            currentDownloaded >= previousDownloaded
            ? currentDownloaded - previousDownloaded : 0
        let uploaded =
            currentUploaded >= previousUploaded
            ? currentUploaded - previousUploaded : 0
        return (
            downloadBytesPerSecond: Double(downloaded) / elapsedSeconds,
            uploadBytesPerSecond: Double(uploaded) / elapsedSeconds
        )
    }

    /// Compact throughput label for the wing: `512B`, `1.5K`, `2.5M`,
    /// `1.0G` (1024-based, one decimal above the byte range). Anything
    /// non-finite or negative reads as `0B`.
    static func formatRate(_ bytesPerSecond: Double) -> String {
        let value = bytesPerSecond.isFinite ? max(0, bytesPerSecond) : 0
        if value < 1024 {
            return "\(Int(value.rounded()))B"
        } else if value < 1024 * 1024 {
            return oneDecimal(value / 1024) + "K"
        } else if value < 1024 * 1024 * 1024 {
            return oneDecimal(value / (1024 * 1024)) + "M"
        } else {
            return oneDecimal(value / (1024 * 1024 * 1024)) + "G"
        }
    }

    private static func oneDecimal(_ value: Double) -> String {
        String(format: "%.1f", value)
    }

    // MARK: - Mach / Darwin readers

    /// `HOST_CPU_LOAD_INFO` tick counters (user, system, idle, nice)
    /// via the generic `host_statistics` call (the Swift overlay's
    /// `host_cpu_load_info` helper has a tuple signature instead).
    private static func readCPUTicks() -> [UInt32]? {
        var ticks = [integer_t](repeating: 0, count: Int(CPU_STATE_MAX))
        var count = mach_msg_type_number_t(CPU_STATE_MAX)
        let result = host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, &ticks, &count)
        guard result == KERN_SUCCESS else { return nil }
        return ticks.map { UInt32(bitPattern: $0) }
    }

    /// Bytes Activity Monitor counts as used: active (app) pages +
    /// wired pages + compressor pages. Inactive/free/speculative
    /// pages are reclaimable cache, so they count as available —
    /// treating them as used pinned the readout at ~99% permanently.
    private static func readUsedMemoryBytes() -> UInt64 {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        let usedPages =
            UInt64(stats.active_count) + UInt64(stats.wire_count)
            + UInt64(stats.compressor_page_count)
        return usedPages * UInt64(getpagesize())
    }

    /// Cumulative received/sent bytes summed over the machine's real
    /// interfaces. Loopback and virtual links (utun VPN tunnels,
    /// awdl/llw Apple peer-to-peer radios) are excluded so their
    /// traffic is not double-counted alongside the physical link.
    private static func readNetworkCounters() -> (downloaded: UInt64, uploaded: UInt64) {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else {
            return (downloaded: 0, uploaded: 0)
        }
        defer { freeifaddrs(interfaces) }

        var downloaded: UInt64 = 0
        var uploaded: UInt64 = 0
        var node: UnsafeMutablePointer<ifaddrs>? = first
        while let current = node {
            defer { node = current.pointee.ifa_next }
            guard let address = current.pointee.ifa_addr,
                address.pointee.sa_family == sa_family_t(AF_LINK),
                let data = current.pointee.ifa_data
            else { continue }

            let name = String(cString: current.pointee.ifa_name)
            if name == "lo0" || name.hasPrefix("utun") || name.hasPrefix("awdl")
                || name.hasPrefix("llw")
            {
                continue
            }

            let counters = data.assumingMemoryBound(to: if_data.self).pointee
            downloaded += UInt64(counters.ifi_ibytes)
            uploaded += UInt64(counters.ifi_obytes)
        }
        return (downloaded: downloaded, uploaded: uploaded)
    }
}
