import SwiftUI

@main
struct ButlernApp: App {
    @State private var chat = ChatModel(demo: ProcessInfo.processInfo.arguments.contains("-demo"))

    var body: some Scene {
        WindowGroup {
            Group {
                if chat.paired { RootView(chat: chat) } else { PairView(chat: chat) }
            }
            .preferredColorScheme(.dark)
        }
    }
}
