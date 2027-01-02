import SwiftUI
import UIKit

@main
struct ActuallyFreeHealthDataApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    @StateObject private var tips = TipJar()
    @Environment(\.scenePhase) private var scenePhase

    @State private var pending: Invitation?

    var body: some Scene {
        WindowGroup {
            RootView(pairing: pending?.link != nil)
                .environmentObject(model)
                .environmentObject(tips)
                .tint(Brand.accent)
                .onOpenURL { url in
                    guard !model.demo, pending == nil else { return }
                    pending = Invitation(link: PairingLink(url))
                }
                .sheet(item: Binding<Invitation?>(
                    get: { model.settings.onboarded ? pending : nil },
                    set: { pending = $0 }
                )) { invitation in
                    PairingView(link: invitation.link)
                        .environmentObject(model)
                }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: model.appBecameActive()
            case .background: SyncCoordinator.scheduleRefresh()
            default: break
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        guard !Launch.isRunningTests, !Launch.isDemo else { return true }
        // Both must be set up before launch finishes, so iOS can hand us background work.
        SyncCoordinator.registerBackgroundTask()
        SyncCoordinator.startObservers()
        return true
    }
}

enum Launch {
    static let args = ProcessInfo.processInfo.arguments
    static var isRunningTests: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }
    /// Screenshot mode: seeded sample state, no HealthKit, nothing saved or sent.
    static var isDemo: Bool { args.contains("-demo") }
    static var forceOnboarding: Bool { args.contains("-onboarding") }
    static var initialTab: Int {
        guard let i = args.firstIndex(of: "-tab"), i + 1 < args.count else { return 0 }
        return Int(args[i + 1]) ?? 0
    }
}

/// Feature flags read from Info.plist.
enum Flags {
    /// Hide the tip jar entirely (for builds where the IAPs aren't approved yet).
    /// Set with the FMH_TIP_JAR_ENABLED build setting (YES/NO).
    static var tipJarEnabled: Bool {
        let v = (Bundle.main.object(forInfoDictionaryKey: "FMHTipJarEnabled") as? String ?? "YES").uppercased()
        return v != "NO" && v != "FALSE" && v != "0"
    }
}

private struct Invitation: Identifiable {
    let id = UUID()
    let link: PairingLink?
}
