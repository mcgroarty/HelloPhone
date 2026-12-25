import SwiftUI

@main
struct HelloPhoneApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        #if os(macOS)
        .defaultSize(width: 560, height: 620)
        .windowResizability(.contentMinSize)
        #endif
    }
}
