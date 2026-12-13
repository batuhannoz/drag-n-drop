import Combine
import EventKit
import Foundation
import IOKit.ps

/// Live activities shown in the collapsed island's right wing when no timer
/// or music is active: the next calendar event (within two hours) takes
/// precedence over the battery level.
@MainActor
final class ClosedIslandController: ObservableObject {
    @Published private(set) var batteryPercent: Int?
    @Published private(set) var isCharging = false
    @Published private(set) var nextEventStart: Date?
    @Published private(set) var nextEventTitle: String?
    /// Latest CPU/memory/network snapshot for the opt-in system-stat
    /// widgets; `nil` while none of them is enabled (no sampling then).
    @Published private(set) var systemStats: SystemStatsSample?

    private let eventStore = EKEventStore()
    private var batteryPollTimer: Timer?
    private var calendarPollTimer: Timer?
    private var systemStatsTimer: Timer?
    private var systemStatsEnabled = false
    private var systemStatsRefreshIntervalValue: TimeInterval = 2
    private var statsSampler = SystemStatsSampler()
    private var powerSourceRunLoopSource: CFRunLoopSource?
    private var calendarRequested = false
    private var calendarLookahead: TimeInterval = 2 * 60 * 60

    func start() {
        guard batteryPollTimer == nil else { return }
        refreshBattery()
        refreshNextEvent()
        installPowerSourceObserver()

        // Battery changes are also pushed via IOKit; polling is a safety net.
        let batteryTimer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshBattery()
            }
        }
        RunLoop.main.add(batteryTimer, forMode: .common)
        batteryPollTimer = batteryTimer

        let calendarTimer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshNextEvent()
            }
        }
        RunLoop.main.add(calendarTimer, forMode: .common)
        calendarPollTimer = calendarTimer
    }

    func stop() {
        batteryPollTimer?.invalidate()
        batteryPollTimer = nil
        calendarPollTimer?.invalidate()
        calendarPollTimer = nil
        systemStatsTimer?.invalidate()
        systemStatsTimer = nil
        systemStatsEnabled = false
        systemStats = nil
        statsSampler.reset()

        if let powerSourceRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSourceRunLoopSource, .commonModes)
            self.powerSourceRunLoopSource = nil
        }
    }

    func setCalendarLookahead(minutes: Int) {
        calendarLookahead = TimeInterval(max(15, minutes) * 60)
        refreshNextEvent()
    }

    /// Starts/stops CPU/memory/network sampling for the opt-in
    /// closed-island widgets, at the user's chosen refresh interval.
    /// Sampling only runs while at least one of those widgets is
    /// enabled; turning the last one off clears the snapshot (and
    /// the sampler baseline) immediately. Changing the interval
    /// while running restarts the timer at the new cadence.
    func setSystemStatsEnabled(_ enabled: Bool, refreshInterval: TimeInterval = 2) {
        let intervalChanged =
            abs(refreshInterval - systemStatsRefreshIntervalValue) > 0.001
        guard enabled != systemStatsEnabled || (enabled && intervalChanged) else { return }
        systemStatsEnabled = enabled
        systemStatsRefreshIntervalValue = refreshInterval
        systemStatsTimer?.invalidate()
        systemStatsTimer = nil

        if enabled {
            refreshSystemStats()
            let statsTimer = Timer(timeInterval: refreshInterval, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.refreshSystemStats()
                }
            }
            RunLoop.main.add(statsTimer, forMode: .common)
            systemStatsTimer = statsTimer
        } else {
            systemStatsTimer?.invalidate()
            systemStatsTimer = nil
            systemStats = nil
            statsSampler.reset()
        }
    }

    private func refreshSystemStats() {
        systemStats = statsSampler.sample()
    }

    /// Asks for calendar access when the user enabled the calendar widget.
    /// Called from the controller whenever that preference turns on.
    func requestCalendarAccessIfNeeded() {
        refreshCalendarAccess()
        refreshNextEvent()
    }

    private func installPowerSourceObserver() {
        guard powerSourceRunLoopSource == nil else { return }
        guard
            let unmanagedSource = IOPSNotificationCreateRunLoopSource(
                rafPowerSourceChanged,
                Unmanaged.passUnretained(self).toOpaque()
            )
        else { return }

        let source = unmanagedSource.takeUnretainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        powerSourceRunLoopSource = source
    }

    /// Compact "HH:mm" label for the next event, if one starts soon.
    var nextEventTimeText: String? {
        guard let start = nextEventStart else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: start)
    }

    // MARK: - Battery

    /// Internal (not private) so the file-scope IOKit callback can reach it.
    fileprivate func refreshBattery() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
            let first = sources.first,
            let description = IOPSGetPowerSourceDescription(info, first)?.takeUnretainedValue() as? [String: Any]
        else {
            batteryPercent = nil
            isCharging = false
            return
        }

        let current = description[kIOPSCurrentCapacityKey as String] as? Int
        let maximum = description[kIOPSMaxCapacityKey as String] as? Int

        if let current, let maximum, maximum > 0 {
            batteryPercent = min(100, max(0, Int((Double(current) / Double(maximum) * 100).rounded())))
        } else {
            batteryPercent = current
        }

        isCharging = description[kIOPSIsChargingKey as String] as? Bool ?? false
    }

    // MARK: - Calendar

    private func refreshCalendarAccess() {
        guard !calendarRequested else { return }
        calendarRequested = true

        if #available(macOS 14.0, *) {
            Task { @MainActor [weak self] in
                _ = try? await self?.eventStore.requestFullAccessToEvents()
                self?.refreshNextEvent()
            }
        }
    }

    private func refreshNextEvent() {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            nextEventStart = nil
            nextEventTitle = nil
            return
        }

        let now = Date()
        let windowEnd = now.addingTimeInterval(calendarLookahead)
        let predicate = eventStore.predicateForEvents(withStart: now, end: windowEnd, calendars: nil)
        let upcoming = eventStore.events(matching: predicate)
            .filter { $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }

        if let next = upcoming.first {
            nextEventStart = next.startDate
            nextEventTitle = next.title
        } else {
            nextEventStart = nil
            nextEventTitle = nil
        }
    }
}

/// C callback for `IOPSNotificationCreateRunLoopSource`. Must be a plain
/// function (not a static method) to convert to a C function pointer.
private func rafPowerSourceChanged(_ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let controller = Unmanaged<ClosedIslandController>.fromOpaque(context).takeUnretainedValue()
    Task { @MainActor in
        controller.refreshBattery()
    }
}
