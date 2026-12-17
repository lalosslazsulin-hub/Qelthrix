import SwiftUI

public struct QelthrixSettingsView: View {
    @ObservedObject private var store: QelthrixSettingsStore
    
    public init(store: QelthrixSettingsStore) {
        self.store = store
    }
    
    public var body: some View {
        Form {
            Section("Timeline & Playback") {
                HStack {
                    Text("Speed")
                    Slider(value: $store.settings.playbackSpeed, in: 0.25...5.0, step: 0.25)
                    Text("\(store.settings.playbackSpeed, specifier: "%.2fx")")
                        .monospacedDigit()
                        .frame(width: 48, alignment: .trailing)
                }
                
                Picker("Frame Rate", selection: $store.settings.targetFPS) {
                    Text("30 FPS").tag(30)
                    Text("60 FPS").tag(60)
                    Text("120 FPS").tag(120)
                }
            }
            
            Section("Layout & Physics") {
                Picker("Layout Mode", selection: $store.settings.layoutMode) {
                    ForEach(QelthrixLayoutMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                
                HStack {
                    Text("Repulsion")
                    Slider(value: $store.settings.repulsionStrength, in: 20...400, step: 10)
                    Text("\(Int(store.settings.repulsionStrength))")
                        .monospacedDigit()
                        .frame(width: 40, alignment: .trailing)
                }
                
                HStack {
                    Text("Damping")
                    Slider(value: $store.settings.physicsDamping, in: 0.60...0.98, step: 0.02)
                    Text("\(store.settings.physicsDamping, specifier: "%.2f")")
                        .monospacedDigit()
                        .frame(width: 40, alignment: .trailing)
                }
            }
            
            Section("Appearance & Overlays") {
                Picker("Color Palette", selection: $store.settings.colorPalette) {
                    ForEach(QelthrixColorPalette.allCases) { palette in
                        Text(palette.rawValue).tag(palette)
                    }
                }
                
                HStack {
                    Text("Node Scale")
                    Slider(value: $store.settings.nodeScale, in: 0.5...2.5, step: 0.1)
                    Text("\(store.settings.nodeScale, specifier: "%.1fx")")
                        .monospacedDigit()
                        .frame(width: 40, alignment: .trailing)
                }
                
                HStack {
                    Text("Edge Opacity")
                    Slider(value: $store.settings.edgeOpacity, in: 0.0...1.0, step: 0.05)
                    Text("\(Int(store.settings.edgeOpacity * 100))%")
                        .monospacedDigit()
                        .frame(width: 40, alignment: .trailing)
                }
                
                HStack {
                    Text("Bloom")
                    Slider(value: $store.settings.bloomIntensity, in: 0.0...1.0, step: 0.05)
                    Text("\(Int(store.settings.bloomIntensity * 100))%")
                        .monospacedDigit()
                        .frame(width: 40, alignment: .trailing)
                }
                
                Toggle("Show File Labels", isOn: $store.settings.showFileLabels)
                Toggle("Show Contributor Avatars", isOn: $store.settings.showContributorAvatars)
                Toggle("Show Activity Edges", isOn: $store.settings.showActivityEdges)
            }
            
            Section {
                Button("Reset to Defaults", role: .destructive) {
                    store.resetToDefaults()
                }
            }
        }
        .formStyle(.grouped)
    }
}
