import SwiftData
import SwiftUI

@main
struct ElenaApp: App {
    var body: some Scene {
        WindowGroup { RootView() }
    }
}

private struct RootView: View {
    @State private var container: ModelContainer?
    @State private var model: ChatModel?
    @State private var failed = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if let model, let container {
                ChatScreen(model: model)
                    .modelContainer(container)
                    #if DEBUG
                    .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-TestDark") ? .dark : nil)
                    #endif
                    .tint(.indigo)
            } else if failed {
                ContentUnavailableView {
                    Label("История недоступна", systemImage: "externaldrive.badge.exclamationmark")
                } actions: {
                    Button("Повторить", action: open)
                }
            } else {
                ProgressView().onAppear(perform: open)
            }
        }
        .onChange(of: phase) {
            if phase != .active { model?.save() }
        }
    }

    private func open() {
        do {
            var service: any ChatService = GroqClient()
            var config = ModelConfiguration()
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-UITestChat") {
                service = PreviewService()
                config = ModelConfiguration(isStoredInMemoryOnly: true)
            }
            #endif
            let store = try ModelContainer(for: Conversation.self, Turn.self, configurations: config)
            model = try ChatModel(history: History(store), service: service)
            container = store
        } catch {
            failed = true
        }
    }
}
