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

    private let eventStore = EKEventStore()
    private var pollTimer: Timer?
    private var calendarRequested = false

    func start() {
        guard pollTimer == nil else { return }
        refreshBattery()
        refreshCalendarAccess()

        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshBattery()
                self?.refreshNextEvent()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    /// Compact "HH:mm" label for the next event, if one starts soon.
    var nextEventTimeText: String? {
        guard let start = nextEventStart else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: start)
    }

    // MARK: - Battery

    private func refreshBattery() {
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
        let windowEnd = now.addingTimeInterval(2 * 60 * 60)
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
