import Flutter
import UIKit
import XCTest

class RunnerTests: XCTestCase {
  @MainActor
  func testLaunchConnectsFlutterWindowToScene() throws {
    let app = try XCTUnwrap(UIApplication.shared.delegate as? FlutterAppDelegate)
    let window = try XCTUnwrap(app.window)
    let scene = try XCTUnwrap(window.windowScene)
    let delegate = try XCTUnwrap(scene.delegate as? UIWindowSceneDelegate)
    XCTAssertTrue(delegate.window == window)
    XCTAssertTrue(window.rootViewController is FlutterViewController)
  }
}
