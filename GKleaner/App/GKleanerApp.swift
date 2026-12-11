import SwiftUI

@main
struct GKleanerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = LibraryModel()
    @State private var router = AppRouter.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(router)
                .onOpenURL { router.handle(url: $0) }
        }
    }
}

struct RootView: View {
    @Environment(LibraryModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var router = router
        Group {
            switch model.access {
            case .unknown:
                ProgressView()
            case .notDetermined:
                PermissionView()
            case .denied:
                AccessDeniedView()
            case .limited, .full:
                MainTabView()
            }
        }
        .task { await model.start() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.appBecameActive() }
        }
        .fullScreenCover(isPresented: $router.showCamera) {
            TemporaryCameraView()
                .environment(model)
        }
    }
}

struct MainTabView: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            Tab("Overview", systemImage: "chart.pie", value: AppTab.overview) {
                NavigationStack { DashboardView() }
            }
            Tab("Clean Up", systemImage: "sparkles", value: AppTab.cleanUp) {
                NavigationStack { CleanupsView() }
            }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                NavigationStack { SettingsView() }
            }
        }
    }
}
