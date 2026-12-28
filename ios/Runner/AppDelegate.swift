import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  // Flutter 3.32에서는 첫 창을 만들기 전에 플러그인을 등록할 엔진이 필요하다.
  lazy var engine = FlutterEngine(name: "bottlenote")

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    engine.run()
    GeneratedPluginRegistrant.register(with: engine)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?

  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    guard let windowScene = scene as? UIWindowScene,
          let app = UIApplication.shared.delegate as? AppDelegate else { return }

    let window = UIWindow(windowScene: windowScene)
    window.rootViewController = FlutterViewController(engine: app.engine, nibName: nil, bundle: nil)
    self.window = window
    app.window = window
    window.makeKeyAndVisible()
    self.scene(scene, openURLContexts: connectionOptions.urlContexts)
  }

  func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    guard let app = UIApplication.shared.delegate as? AppDelegate else { return }
    for context in contexts {
      var options: [UIApplication.OpenURLOptionsKey: Any] = [:]
      options[.sourceApplication] = context.options.sourceApplication
      options[.annotation] = context.options.annotation
      options[.openInPlace] = context.options.openInPlace
      _ = app.application(UIApplication.shared, open: context.url, options: options)
    }
  }

  func sceneDidDisconnect(_ scene: UIScene) {
    guard let app = UIApplication.shared.delegate as? AppDelegate,
          app.window === window else { return }
    app.window = nil
    window = nil
  }
}
