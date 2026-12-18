import LumenKit
import WidgetKit

/// Keeps the light snapshots that widgets and controls show in step with the lights.
@MainActor
enum WidgetSync {
    /// Stores a snapshot of the lights whenever one changes, and reloads the widgets and
    /// controls when the stored snapshots differ.
    ///
    /// Snapshots are taken only while the controller runs, so a launch doesn't replace the
    /// last known state with an empty list before the lights load.
    static func keepSnapshotsCurrent(of stack: MatterStack, in store: LightSnapshotStore = LightSnapshotStore()) async {
        let snapshots = Observations { [stack] in
            stack.status == .ready ? stack.lights.map(LightSnapshot.init) : nil
        }
        for await current in snapshots {
            guard let current, store.store(current) else { continue }
            reload()
        }
    }

    /// Asks widgets and controls to show the stored snapshots again.
    static func reload() {
        WidgetCenter.shared.reloadAllTimelines()
        ControlCenter.shared.reloadAllControls()
    }
}
