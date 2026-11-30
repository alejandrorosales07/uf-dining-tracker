import SwiftUI

@main
struct UFDiningTrackerApp: App {
    var body: some Scene {
        WindowGroup { DiningTabs() }
    }
}

private struct DiningTabs: View {
    @StateObject private var model = DiningModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            CampusDirectoryView(model: model)
                .tabItem { Label("Menus", systemImage: "fork.knife") }
            TodayLogView(model: model)
                .tabItem { Label("My Day", systemImage: "chart.bar.xaxis") }
            HistoryView(model: model)
                .tabItem { Label("History", systemImage: "clock") }
        }
        .tint(Color(red: 0.05, green: 0.26, blue: 0.70))
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await model.refresh(force: true)
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(60))
                } catch {
                    return
                }
                await model.refresh()
            }
        }
    }
}
