import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        #if DEBUG
        // Hosted unit tests install their own SKTestSession after launch. Opening StoreKit
        // first can leave the test process connected to the wrong product catalogue.
        if NSClassFromString("XCTestCase") != nil { return true }
        #endif
        // Starts listening for purchases straight away, so an Ask to Buy approval or a refund that arrives at
        // launch isn't missed.
        _ = Store.shared
        // Muted videos and previews must never stop someone's music or podcast.
        VideoSound.prepareAtLaunch()
        return true
    }

    /// The menu bar on iPad. Amber has no text to edit or format, so the Format menu and Edit's text commands go.
    /// The View menu starts with the library's levels, with ⌘1, ⌘2 and ⌘3, and its sort order. Those commands
    /// travel up the responder chain to `LibraryViewController`, which carries them out.
    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .main else { return }
        let unused: [UIMenu.Identifier] = [.format, .undoRedo, .standardEdit, .find, .spelling, .substitutions, .transformations, .speech]
        unused.forEach(builder.remove(menu:))

        // Most detailed first, as in the bar button's menu. The menu bar uses title case, as on the Mac.
        let levels = Timescale.allCases.reversed().enumerated().map { index, level in
            UIKeyCommand(title: level.title.localizedCapitalized, image: UIImage(systemName: level.symbol),
                         action: #selector(LibraryViewController.showTimescale(_:)), input: "\(index + 1)",
                         modifierFlags: .command, propertyList: level.rawValue)
        }
        let sort = [(title: "Newest on Top", oldest: false), (title: "Oldest on Top", oldest: true)].map { option in
            UICommand(title: option.title, action: #selector(LibraryViewController.sortOldestFirst(_:)), propertyList: option.oldest)
        }
        builder.insertChild(UIMenu(options: .displayInline, children: sort), atStartOfMenu: .view)
        builder.insertChild(UIMenu(options: .displayInline, children: levels), atStartOfMenu: .view)
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Amber", sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private let library = PhotoLibrary()

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        #if DEBUG
        // The library UI also starts Store.shared. UI tests run in a separate process.
        if NSClassFromString("XCTestCase") != nil { return }
        #endif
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
