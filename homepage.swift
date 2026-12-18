import SwiftUI

struct HomePageView: View {
    @State private var repositoryURL: String = ""
    @State private var selectedPlatform: Platform = .github
    @State private var isVisualizing: Bool = false

    enum Platform: String, CaseIterable, Identifiable {
        case github = "GitHub"
        case gitlab = "GitLab"
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                Spacer()

                // Header / Branding
                VStack(spacing: 10) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.system(size: 52, weight: .semibold))
                        .foregroundStyle(.tint)

                    Text("Qelthrix")
                        .font(.largeTitle.bold())

                    Text("Visualize commit history and codebase evolution over time.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }

                // Input Card
                VStack(spacing: 16) {
                    Picker("Platform", selection: $selectedPlatform) {
                        ForEach(Platform.allCases) { platform in
                            Text(platform.rawValue).tag(platform)
                        }
                    }
                    .pickerStyle(.segmented)

                    TextField(placeholderText, text: $repositoryURL)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        #endif

                    Button(action: startVisualization) {
                        HStack {
                            Image(systemName: "play.fill")
                            Text("Start Visualization")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(repositoryURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(20)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .frame(maxWidth: 480)

                Spacer()
            }
            .padding()
            .navigationTitle("Home")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
    }

    private var placeholderText: String {
        switch selectedPlatform {
        case .github:
            return "https://github.com"
        case .gitlab:
            return "https://gitlab.com"
        }
    }

    private func startVisualization() {
        let trimmed = repositoryURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isVisualizing = true
        // Hook up navigation or Metal canvas trigger here
    }
}

#Preview {
    HomePageView()
}
