import AppKit
import Foundation
import Logger

class AppDelegate: NSObject, NSApplicationDelegate {}

let extensionServiceURL = Bundle.main.bundleURL.appendingPathComponent(
    "GitHub Copilot for Xcode Extension.app"
)
let bundleIdentifierBase = Bundle(url: extensionServiceURL)?.object(forInfoDictionaryKey: "BUNDLE_IDENTIFIER_BASE") as? String ?? "com.github.CopilotForXcode"

let serviceIdentifier = bundleIdentifierBase + ".CommunicationBridge"
let appDelegate = AppDelegate()
let delegate = ServiceDelegate()
let listener = NSXPCListener(machServiceName: serviceIdentifier)
listener.delegate = delegate
listener.resume()
let app = NSApplication.shared
app.delegate = appDelegate
Logger.communicationBridge.info("Communication bridge started")
app.run()

