import DeviceActivity

/// Zet het slot er weer op als een tijdelijke opening voorbij is, ook als Zerophone niet draait.
final class Klok: DeviceActivityMonitor {
    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        guard LockBox.shouldRelock(openUntil: LockBox.openUntil) else { return }
        LockBox.close()
        LockBox.openUntil = nil
    }
}
