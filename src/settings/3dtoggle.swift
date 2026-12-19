import Foundation
import SwiftUI
import WebKit

// MARK: - Configuration Model

struct Qelthrix3DConfig: Codable, Equatable {
    var isEnabled: Bool = true
    var maxTilt: Double = 18
    var glare: Bool = true
    var gyroscope: Bool = false
    var smooth: Bool = true

    static var disabled: Qelthrix3DConfig {
        Qelthrix3DConfig(
            isEnabled: false,
            maxTilt: 0,
            glare: false,
            gyroscope: false,
            smooth: false
        )
    }
}

// MARK: - Observable Controller

@Observable
final class QelthrixEffectController {
    private let storageKey = "qelthrix.3d.enabled"

    var is3DEffectEnabled: Bool {
        didSet {
            UserDefaults.standard.set(is3DEffectEnabled, forKey: storageKey)
            onConfigChange?(currentConfig)
        }
    }

    var onConfigChange: ((Qelthrix3DConfig) -> Void)?

    init(defaults: UserDefaults = .standard) {
        if defaults.object(forKey: storageKey) == nil {
            self.is3DEffectEnabled = true
        } else {
            self.is3DEffectEnabled = defaults.bool(forKey: storageKey)
        }
    }

    var currentConfig: Qelthrix3DConfig {
        is3DEffectEnabled ? Qelthrix3DConfig() : .disabled
    }

    func turnOff() {
        is3DEffectEnabled = false
    }

    func turnOn() {
        is3DEffectEnabled = true
    }

    func jsonPayload() throws -> String {
        let data = try JSONEncoder().encode(currentConfig)
        return String(decoding: data, as: UTF8.self)
    }
}

// MARK: - WebView Bridge (Syncs with Solid Qelthrix3D)

enum QelthrixWebBridge {
    static func syncConfig(_ config: Qelthrix3DConfig, in webView: WKWebView) {
        guard let data = try? JSONEncoder().encode(config),
              let json = String(data: data, encoding: .utf8) else {
            return
        }

        let script = """
        window.dispatchEvent(new CustomEvent('qelthrix:config', { detail: \(json) }));
        """
        webView.evaluateJavaScript(script, completionHandler: nil)
    }
}

// MARK: - SwiftUI Toggle Example

struct QelthrixEffectToggleView: View {
    @Bindable var controller: QelthrixEffectController

    var body: some View {
        Toggle("Qelthrix 3D Effect", isOn: $controller.is3DEffectEnabled)
            .accessibilityHint("Turns off tilt, glare, and gyroscope depth on visualizations.")
    }
}
