import SwiftUI

@main
struct HealToolApp: App {
    init() { Guard.antiDebug() }
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
