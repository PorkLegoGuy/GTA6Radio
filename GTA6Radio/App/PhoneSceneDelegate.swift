import SwiftUI
import UIKit

final class PhoneSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.overrideUserInterfaceStyle = .dark
        if NSClassFromString("XCTestCase") != nil {
            window.rootViewController = UIViewController()
            self.window = window
            window.makeKeyAndVisible()
            return
        }
        window.rootViewController = UIHostingController(rootView: MainRadioView())
        self.window = window
        window.makeKeyAndVisible()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        Task { @MainActor in
            RadioAudioController.shared.refreshNowPlayingOnBackground()
        }
    }
}
