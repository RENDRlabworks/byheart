import BackgroundTasks
import ByheartCore
import ByheartKit
import SwiftData
import SwiftUI
import UserNotifications

@main
struct ByheartApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(ByheartTheme.key, store: ByheartTheme.defaults) private var theme: ByheartTheme = .system
    private let store: Result<ModelContainer, Error>

    init() {
        Geist.register()
        PrimerChrome.apply()
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        ByheartTheme.defaults.set(UserDefaults.standard.integer(forKey: "probe-modal"), forKey: "probe-modal")
        #if DEBUG
        if DemoLibrary.isRequested {
            store = Result { try DemoLibrary.open() }
            return
        }
        #endif
        #if BYHEART_LOCAL_PREVIEW
        // Use the extension's on-device configuration so both processes share one store.
        store = Result { try ByheartStore.open(.shareExtension) }
        #else
        store = Result { try ByheartStore.open(.app) }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            let palette = theme.palette
            Group {
                switch store {
                case .success(let container): RootView(theme: $theme).modelContainer(container)
                case .failure(let error): StoreProblemView(error: error)
                }
            }
            .environment(\.byheartPalette, palette)
            .preferredColorScheme(palette.scheme)
            .tint(palette.tint)
            .onChange(of: theme) { DailyQuote.reloadWidget() }
        }
        #if !BYHEART_LOCAL_PREVIEW
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { BackgroundSync.schedule() }
        }
        .backgroundTask(.appRefresh(BackgroundSync.identifier)) {
            await BackgroundSync.run()
        }
        #endif
    }
}

/// The share extension cannot upload to iCloud itself. Waking the app now and then means quotes
/// saved from other apps still reach iCloud when Byheart has not been opened.
enum BackgroundSync {
    static let identifier = (Bundle.main.bundleIdentifier ?? "") + ".sync"

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = .now.addingTimeInterval(60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Opening the store at launch already starts the sync. This keeps the app awake while it runs.
    static func run() async {
        schedule()
        try? await Task.sleep(for: .seconds(20))
    }
}

private struct StoreProblemView: View {
    @Environment(\.byheartPalette) private var palette
    let error: Error

    var body: some View {
        Notice(.danger, symbol: "exclamationmark.octagon") {
            Text("Byheart could not open your library").font(.geist(14, .semibold))
            if SaveFailure.isOutOfSpace(error) {
                Text("Your iPhone is out of storage. Nothing was deleted. Free up some space, then restart the app.")
            } else {
                Text("Nothing was deleted. Restart the app, and if this keeps happening, restart your iPhone.")
                Text(error.localizedDescription).foregroundStyle(palette.textMuted)
            }
        }
        .padding(16)
        .primerScreen()
    }
}
