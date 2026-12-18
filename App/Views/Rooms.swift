import LumenKit
import SwiftUI

/// A menu that puts a light in a room, takes it out, or starts a new room.
///
/// A room exists while it has a light, so there's nothing to delete: moving its last
/// light out removes it.
struct RoomMenu: View {
    @Environment(MatterStack.self) private var stack
    @Environment(AppState.self) private var appState
    let light: LightAccessory
    /// Shows only the room's name on a pill, for a card row that already says "Room".
    var showsRoomOnly = false

    var body: some View {
        Menu {
            Picker(
                "Room",
                selection: Binding(get: { light.room }, set: { stack.setRoom($0, for: light) })
            ) {
                Text("None").tag(String?.none)
                ForEach(stack.rooms, id: \.self) { room in
                    Text(verbatim: room).tag(String?.some(room))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Divider()
            Button("New Room…") { appState.lightAwaitingNewRoom = light }
        } label: {
            if showsRoomOnly {
                MenuPill {
                    if let room = light.room { Text(verbatim: room) } else { Text("None") }
                }
            } else {
                Label {
                    if let room = light.room { Text("Room: \(room)") } else { Text("Room") }
                } icon: {
                    Image(systemName: "square.split.bottomrightquarter")
                }
            }
        }
    }
}

extension View {
    /// Asks for the name of a new room and puts the light in it.
    func newRoomPrompt(
        for light: Binding<LightAccessory?>,
        onCreated: @escaping (String) -> Void = { _ in }
    ) -> some View {
        modifier(NewRoomPrompt(light: light, onCreated: onCreated))
    }
}

private struct NewRoomPrompt: ViewModifier {
    @Environment(MatterStack.self) private var stack
    @Binding var light: LightAccessory?
    let onCreated: (String) -> Void

    @State private var name = ""

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func body(content: Content) -> some View {
        content
            .alert(
                "New Room",
                isPresented: Binding(get: { light != nil }, set: { if !$0 { light = nil } }),
                presenting: light
            ) { target in
                TextField("Name", text: $name, prompt: Text("Living Room"))
                Button("Add") {
                    let room = trimmedName
                    stack.setRoom(room, for: target)
                    name = ""
                    onCreated(room)
                }
                .disabled(trimmedName.isEmpty)
                Button("Cancel", role: .cancel) { name = "" }
            } message: { target in
                Text("“\(target.name)” will move to the new room.")
            }
    }
}

/// The lights of one room, or the lights in no room when ``room`` is `nil`.
struct RoomSection: Identifiable {
    let room: String?
    let lights: [LightAccessory]

    var id: String? { room }
}

extension MatterStack {
    /// The lights grouped by room, rooms first in alphabetical order, then the lights in no room.
    var roomSections: [RoomSection] {
        let sections = rooms.map { RoomSection(room: $0, lights: lights(in: $0)) }
        let unassigned = lights.filter { $0.room == nil }
        return unassigned.isEmpty ? sections : sections + [RoomSection(room: nil, lights: unassigned)]
    }
}
