import Flutter
import UIKit
import FirebaseCore
import FirebaseAuth

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    openURLContexts URLContexts: Set<UIOpenURLContext>
  ) {
    var unhandled = Set<UIOpenURLContext>()
    for context in URLContexts {
      if FirebaseApp.app() != nil && Auth.auth().canHandle(context.url) {
        continue
      }
      unhandled.insert(context)
    }
    if !unhandled.isEmpty {
      super.scene(scene, openURLContexts: unhandled)
    }
  }
}
