import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Main", sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private let main = MainViewController()

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = main
        window.makeKeyAndVisible()
        self.window = window
        open(options.urlContexts)
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [main] in
            if arguments.contains("-selftest") { Task { await main.runSelfTest() } }
            if arguments.contains("-sample") { main.showSample(landscape: !arguments.contains("-upright"), full: arguments.contains("-full")) }
        }
        #endif
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        open(contexts)
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        main.enterBackground()
    }

    private func open(_ contexts: Set<UIOpenURLContext>) {
        if let url = contexts.first?.url { main.open(url) }
    }
}
