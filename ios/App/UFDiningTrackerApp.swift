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
    @State private var tab = Tab.today
    @State private var draft: FoodDraft?
    @State private var receipt: String?
    @State private var receiptCount = 0

    private enum Tab: Hashable { case today, campus, history, settings }

    var body: some View {
        TabView(selection: $tab) {
            TodayLogView(model: model, browse: { tab = .campus }, edit: openEditor)
                .tabItem { Label("Today", systemImage: "circle.lefthalf.filled") }
                .tag(Tab.today)
            CampusDirectoryView(model: model, edit: openEditor)
                .tabItem { Label("Campus", systemImage: "fork.knife") }
                .tag(Tab.campus)
            HistoryView(model: model, edit: openEditor)
                .tabItem { Label("History", systemImage: "clock") }
                .tag(Tab.history)
            SettingsView(model: model)
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
        .tint(DiningStyle.blue)
        .sheet(item: $draft) { item in
            FoodEditor(draft: item, save: save)
                .tint(DiningStyle.blue)
        }
        .alert("Food log", isPresented: Binding(
            get: { model.saveError != nil },
            set: { if !$0 { model.saveError = nil } }
        )) {
            Button("OK", role: .cancel) { model.saveError = nil }
        } message: {
            Text(model.saveError ?? "")
        }
        .overlay(alignment: .top) {
            if let receipt, draft == nil {
                Label(receipt, systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DiningStyle.green)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .diningPanel(radius: 16)
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .sensoryFeedback(.success, trigger: receiptCount)
        .task(id: receiptCount) {
            guard receipt != nil else { return }
            do {
                try await Task.sleep(for: .seconds(3))
            } catch {
                return
            }
            receipt = nil
        }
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

    private func openEditor(_ item: FoodDraft) { draft = item }

    private func save(_ entry: FoodEntry) -> String? {
        let isEdit = draft?.isEdit == true
        guard model.save(entry) else {
            let message = model.saveError
            model.saveError = nil
            return message ?? "The food log couldn’t be saved."
        }
        let message = isEdit ? "Food updated" : "Food logged"
        receipt = message
        receiptCount += 1
        AccessibilityNotification.Announcement(message).post()
        return nil
    }
}
