import SwiftUI

@main
struct RoomMapperApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        
        ImmersiveSpace(id: "RoomMappingSpace") {
            RoomMappingView()
        }
    }
}

