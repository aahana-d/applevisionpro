import SwiftUI

@main
struct SpatialTrackingApp: App {
    var body: some Scene {
        WindowGroup {
            SpatialTrackingContentView()
        }
        
        ImmersiveSpace(id: "SpatialTrackingSpace") {
            SpatialTrackingView()
        }
    }
}
