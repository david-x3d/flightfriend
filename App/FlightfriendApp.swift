import SwiftUI

@main
struct FlightfriendApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView().environment(model).preferredColorScheme(.dark).tint(Ink.touch).toggleStyle(GreenSwitch())
                .task { await model.start() }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            Tab("tab_map", systemImage: "map", value: AppTab.map) { MapScreen() }
            Tab("tab_vision", systemImage: "mountain.2", value: AppTab.vision) { VisionScreen() }
            Tab("tab_plan", systemImage: "point.topleft.down.to.point.bottomright.curvepath", value: AppTab.plan) { PlanScreen() }
            Tab("tab_briefing", systemImage: "cloud.sun", value: AppTab.briefing) { BriefingScreen() }
            Tab("tab_more", systemImage: "ellipsis.circle", value: AppTab.more) { MoreScreen() }
        }
        .onChange(of: phase) {
            model.location.setActive(phase != .background)
            if phase == .active { model.receiver.restart(); model.power.noteUse() }
        }
    }
}
