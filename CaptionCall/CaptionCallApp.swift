import SwiftUI

@main
struct CaptionCallApp: App {
    @StateObject private var callSession = CallSession()

    var body: some Scene {
        WindowGroup {
            CallScreen()
                .environmentObject(callSession)
        }
    }
}
