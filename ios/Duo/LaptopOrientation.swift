import UIKit

@MainActor
final class LaptopAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application:UIApplication,didFinishLaunchingWithOptions options:[UIApplication.LaunchOptionsKey:Any]? = nil)->Bool {WatchLink.shared.activate();return true}
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = LaptopSceneDelegate.self
        return configuration
    }

    // Compatibility for older simulator runtimes.
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        guard let scene = window?.windowScene else { return .allButUpsideDown }
        return LaptopSceneDelegate.mask(for: scene)
    }
}

@MainActor
final class LaptopSceneDelegate: NSObject, UIWindowSceneDelegate {
    private static var locks: [String: UIInterfaceOrientationMask] = [:]

    static func mask(for scene: UIWindowScene) -> UIInterfaceOrientationMask {
        locks[scene.session.persistentIdentifier] ?? .allButUpsideDown
    }

    @available(iOS 27.0, *)
    func supportedInterfaceOrientations(for windowScene: UIWindowScene) -> UIInterfaceOrientationMask {
        Self.mask(for: windowScene)
    }

    static func setLock(_ target: UIInterfaceOrientationMask?, in scene: UIWindowScene) {
        let key = scene.session.persistentIdentifier
        guard locks[key] != target else { return }
        locks[key] = target
        var controller = scene.keyWindow?.rootViewController
        while let current = controller {
            current.setNeedsUpdateOfSupportedInterfaceOrientations()
            controller = current.presentedViewController
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask(for: scene))) { _ in
            // Console also rotates locally if the system declines the request.
        }
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        Self.locks.removeValue(forKey: scene.session.persistentIdentifier)
    }
}
