import AppKit
import SwiftUI

final class SlapReliefAppDelegate: NSObject, NSApplicationDelegate {
    var onTerminate: (() -> Void)?

    func applicationWillTerminate(_ notification: Notification) {
        onTerminate?()
    }
}

@main
struct SlapReliefApp: App {
    @NSApplicationDelegateAdaptor(SlapReliefAppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("拍打解压实验室") {
            ContentView(model: model)
                .frame(minWidth: 1160, minHeight: 760)
                .onAppear {
                    appDelegate.onTerminate = {
                        model.stopMonitoring()
                    }
                }
        }
        .defaultSize(width: 1280, height: 820)
    }
}
