import SwiftUI

// MARK: - Models & State
struct RecentItem: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let subtitle: String
    let iconName: String
    let lastOpened: String
}

@Observable
class StartViewModel {
    var inputText: String = ""
    var isLoading: Bool = false
    var selectedItem: RecentItem?
    
    var recentItems: [RecentItem] = [
        RecentItem(title: "Project Alpha", subtitle: "Local Workspace", iconName: "folder.fill", lastOpened: "2h ago"),
        RecentItem(title: "Core Engine", subtitle: "Remote Source", iconName: "shippingbox.fill", lastOpened: "Yesterday"),
        RecentItem(title: "UI Prototype", subtitle: "Template", iconName: "sparkles", lastOpened: "3d ago")
    ]
    
    func startSession() {
        guard !inputText.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        isLoading = true
        
        // Simulate loading or navigation trigger
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            self.isLoading = false
        }
    }
}

// MARK: - Starting Page UI
struct ContentView: View {
    @State private var viewModel = StartViewModel()
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 28) {
                    headerSection
                    actionInputSection
                    recentItemsSection
                }
                .padding(24)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .background(Color(.systemGroupedBackground))
            .navigationDestination(item: $viewModel.selectedItem) { item in
                DetailPlaceholderView(title: item.title)
            }
        }
    }
    
    // MARK: - Subviews
    private var headerSection: some View {
        VStack(spacing: 12) {
            Image(systemName: "cube.transparent.fill")
                .font(.system(size: 52))
                .foregroundStyle(.tint)
                .padding(.top, 16)
            
            Text("Welcome")
                .font(.largeTitle)
                .fontWeight(.bold)
            
            Text("Enter a URL, path, or select a recent workspace to begin.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }
    
    private var actionInputSection: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                
                TextField("Paste link or enter name...", text: $viewModel.inputText)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                
                if !viewModel.inputText.isEmpty {
                    Button {
                        viewModel.inputText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
            .background(.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.primary.opacity(0.1), lineWidth: 1)
            )
            
            Button(action: viewModel.startSession) {
                HStack {
                    if viewModel.isLoading {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    } else {
                        Text("Get Started")
                            .fontWeight(.semibold)
                        Image(systemName: "arrow.right")
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.inputText.trimmingCharacters(in: .whitespaces).isEmpty || viewModel.isLoading)
        }
    }
    
    private var recentItemsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recent")
                .font(.headline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
            
            VStack(spacing: 8) {
                ForEach(viewModel.recentItems) { item in
                    Button {
                        viewModel.selectedItem = item
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: item.iconName)
                                .font(.title3)
                                .foregroundStyle(.tint)
                                .frame(width: 36, height: 36)
                                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                            
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.body)
                                    .fontWeight(.medium)
                                    .foregroundStyle(.primary)
                                
                                Text(item.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            
                            Spacer()
                            
                            Text(item.lastOpened)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(12)
                        .background(.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Destination Placeholder
struct DetailPlaceholderView: View {
    let title: String
    
    var body: some View {
        Text("Workspace: \(title)")
            .font(.title2)
            .navigationTitle(title)
    }
}

#Preview {
    ContentView()
}
