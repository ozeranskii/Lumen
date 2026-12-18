import LumenKit
import SwiftUI

/// The main window: the system sidebar beside a dark stage that shows the selection.
///
/// The sidebar and the toolbar float on Liquid Glass; the stage, lit by the lights that
/// are on, is the content layer and extends beneath them.
struct MainView: View {
    @Environment(MatterStack.self) private var stack
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var appState = appState
        NavigationSplitView {
            Sidebar(selection: $appState.selection)
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: Layout.windowMinimumWidth, minHeight: Layout.windowMinimumHeight)
        .containerBackground(Color.canvas, for: .window)
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .sheet(isPresented: $appState.isEnteringSetupCode) {
            AddLightView { light in
                appState.selection = .light(light.id)
            }
        }
        .newRoomPrompt(for: $appState.lightAwaitingNewRoom) { room in
            appState.selection = .room(room)
        }
        .removeLightConfirmation(for: $appState.lightPendingRemoval) { light in
            if case .light(let id) = appState.selection, id.nodeID == light.nodeID { appState.selection = .all }
        }
        .alert(
            "Couldn’t Add Light",
            isPresented: Binding(
                get: { appState.setupError != nil },
                set: { if !$0 { appState.setupError = nil } }
            )
        ) {
            Button("Use Setup Code…") { appState.isEnteringSetupCode = true }
            Button("OK", role: .cancel) {}
        } message: {
            Text(appState.setupError ?? "")
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch stack.status {
        case .idle, .starting:
            StartingView()
        case .failed(let message):
            ControllerFailedView(message: message) { stack.start() }
        case .ready:
            if stack.lights.isEmpty {
                FirstRunView()
            } else {
                switch appState.selection {
                case .light(let id):
                    if let light = stack.light(withID: id) {
                        LightDetailView(light: light)
                            .id(light.id)
                    } else {
                        LightsOverview()
                    }
                case .room(let room) where stack.rooms.contains(room):
                    LightsOverview(room: room)
                        .id(room)
                case .all, .room, nil:
                    LightsOverview()
                }
            }
        }
    }
}

// MARK: - Removal confirmation

extension View {
    /// Asks for confirmation before removing a light.
    ///
    /// Removal can't be undone, so the Human Interface Guidelines call for a confirmation
    /// in which Cancel isn't the default.
    func removeLightConfirmation(
        for light: Binding<LightAccessory?>,
        onRemoved: @escaping (LightAccessory) -> Void = { _ in }
    ) -> some View {
        modifier(RemoveLightConfirmation(light: light, onRemoved: onRemoved))
    }
}

private struct RemoveLightConfirmation: ViewModifier {
    @Environment(MatterStack.self) private var stack
    @Binding var light: LightAccessory?
    let onRemoved: (LightAccessory) -> Void

    @State private var failure: Failure?

    private struct Failure {
        let light: LightAccessory
        let message: String
    }

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                Text("Remove “\(light?.name ?? "")” from Lumen?"),
                isPresented: Binding(get: { light != nil }, set: { if !$0 { light = nil } }),
                presenting: light
            ) { target in
                Button("Remove", role: .destructive) { remove(target, force: false) }
                Button("Cancel", role: .cancel) {}
            } message: { target in
                if target.sharesNode {
                    Text(
                        "The light shares its device, “\(target.deviceName)”, with \(target.siblings.count) other lights. Matter adds and removes whole devices, so Lumen will stop controlling all of them. They stay in any other app they’re set up in."
                    )
                } else {
                    Text("Lumen will stop controlling this light. It stays in any other app it’s set up in.")
                }
            }
            .alert(
                "Couldn’t Remove Light",
                isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } }),
                presenting: failure
            ) { failure in
                Button("Remove from Lumen Only", role: .destructive) { remove(failure.light, force: true) }
                Button("Cancel", role: .cancel) {}
            } message: { failure in
                Text(
                    "\(failure.message) If you remove it from Lumen only, reset the light before adding it to Lumen again."
                )
            }
    }

    private func remove(_ target: LightAccessory, force: Bool) {
        Task {
            do {
                try await stack.remove(target, force: force)
                onRemoved(target)
            } catch {
                failure = Failure(light: target, message: error.localizedDescription)
            }
        }
    }
}

#if DEBUG
    #Preview("Demo lights", traits: .fixedLayout(width: 1280, height: 800)) {
        MainView()
            .environment(MatterStack.demo())
            .environment(AppState())
            .preferredColorScheme(.dark)
    }
#endif
