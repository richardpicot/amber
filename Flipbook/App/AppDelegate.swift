import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Starts listening for purchases straight away, so an Ask to Buy approval or a refund that arrives at
        // launch isn't missed.
        _ = Store.shared
        // Muted videos and previews must never stop someone's music or podcast.
        VideoSound.prepareAtLaunch()
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Flipbook", sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private let library = PhotoLibrary()

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        // Shown when the whole screen is pulled aside at the end of the levels, as if nothing lies beneath.
        window.backgroundColor = .black
        window.tintColor = Palette.ink
        let root = LibraryViewController(library: library)
        let navigation = UINavigationController(rootViewController: root)
        let appearance = UINavigationBarAppearance()
        // Clear over the page, as in Photos, so the system draws its soft scroll edge behind the title and glass
        // button as photos pass underneath. The title is in the app's typeface.
        appearance.configureWithTransparentBackground()
        appearance.titleTextAttributes = [.foregroundColor: UIColor.label, .font: Typeface.rounded(17, weight: .semibold)]
        navigation.navigationBar.standardAppearance = appearance
        navigation.navigationBar.scrollEdgeAppearance = appearance
        window.rootViewController = navigation
        self.window = window
        window.makeKeyAndVisible()
    }

    func sceneDidBecomeActive(_ scene: UIScene) { library.refreshAuthorization() }
    func sceneDidEnterBackground(_ scene: UIScene) { library.stopCaching() }
}
