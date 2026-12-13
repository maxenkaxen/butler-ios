import SwiftUI

@main
struct ButlernApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var phase
    @State private var chat = ChatModel(demo: ProcessInfo.processInfo.arguments.contains("-demo"))

    var body: some Scene {
        WindowGroup {
            Group {
                if chat.paired { RootView(chat: chat) } else { PairView(chat: chat) }
            }
            .preferredColorScheme(.dark)
            .onChange(of: phase) { if phase == .active { chat.wake() } }
        }
    }
}
