import SwiftUI

@main
struct AstraHUDApp: App {
    var body: some Scene {
        WindowGroup {
            HUDView()
                .preferredColorScheme(.dark)
        }
    }
}
