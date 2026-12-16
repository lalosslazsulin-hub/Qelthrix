import SwiftUI

@main
struct QelthrixApp: App {
    @State private var appearance = AppAppearance()

    var body: some Scene {
        WindowGroup {
            AppShellView()
                .environment(appearance)
                .preferredColorScheme(appearance.colorScheme)
        }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified)

        Settings {
            SettingsView()
                .environment(appearance)
                .frame(width: 420, height: 320)
        }
        #endif
    }
}

struct AppShellView: View {
    @Environment(AppAppearance.self) private var appearance
    @State private var selection: AppDestination = .visualizer

    var body: some View {
        #if os(iOS)
        TabView(selection: $selection) {
            ForEach(AppDestination.allCases) { destination in
                destination.destinationView
                    .tabItem {
                        Label(destination.title, systemImage: destination.iconName)
                    }
                    .tag(destination)
            }
        }
        #else
        NavigationSplitView {
            SidebarView(selection: $selection)
        } detail: {
            destinationContent
        }
        #endif
    }

    @ViewBuilder
    private var destinationContent: some View {
        switch selection {
        case .visualizer:
            QelthrixView()
        case .projects:
            ProjectsView()
        case .activity:
            ActivityView()
        case .settings:
            SettingsView()
        }
    }
}

enum AppDestination: String, CaseIterable, Identifiable {
    case visualizer
    case projects
    case activity
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .visualizer: return "Visualizer"
        case .projects: return "Projects"
        case .activity: return "Activity"
        case .settings: return "Settings"
        }
    }

    var iconName: String {
        switch self {
        case .visualizer: return "point.3.connected.trianglepath.dotted"
        case .projects: return "folder.fill"
        case .activity: return "clock.arrow.circlepath"
        case .settings: return "gearshape.fill"
        }
    }

    @ViewBuilder
    var destinationView: some View {
        switch self {
        case .visualizer:
            QelthrixView()
        case .projects:
            ProjectsView()
        case .activity:
            ActivityView()
        case .settings:
            SettingsView()
        }
    }
}

struct SidebarView: View {
    @Binding var selection: AppDestination

    var body: some View {
        List(selection: $selection) {
            Section("Workspace") {
                ForEach(AppDestination.allCases) { destination in
                    Label(destination.title, systemImage: destination.iconName)
                        .tag(destination)
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Qelthrix")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Project", systemImage: "plus") {}
            }
        }
    }
}

@Observable
final class AppAppearance {
    var isDarkMode = true

    var colorScheme: ColorScheme? {
        isDarkMode ? .dark : nil
    }
}

struct ProjectsView: View {
    @State private var searchText = ""

    private let projects = [
        ProjectItem(name: "Qelthrix", subtitle: "Repository visualization", iconName: "arrow.triangle.branch"),
        ProjectItem(name: "Swift Collections", subtitle: "apple/swift-collections", iconName: "shippingbox.fill"),
        ProjectItem(name: "Local Workspace", subtitle: "No remote connected", iconName: "folder.fill")
    ]

    var filteredProjects: [ProjectItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return projects }
        return projects.filter {
            $0.name.localizedStandardContains(query) || $0.subtitle.localizedStandardContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List(filteredProjects) { project in
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(project.name)
                            .font(.headline)
                        Text(project.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                } icon: {
                    Image(systemName: project.iconName)
                        .foregroundStyle(.tint)
                }
            }
            .navigationTitle("Projects")
            .searchable(text: $searchText, prompt: "Search projects")
            .toolbar {
                Button("Add Project", systemImage: "plus") {}
            }
        }
    }
}

struct ProjectItem: Identifiable {
    let id = UUID()
    let name: String
    let subtitle: String
    let iconName: String
}

struct ActivityView: View {
    private let activities = [
        ActivityItem(title: "Visualization opened", detail: "Qelthrix canvas is ready", time: "Just now", iconName: "eye.fill"),
        ActivityItem(title: "Project synchronized", detail: "Repository metadata refreshed", time: "12 minutes ago", iconName: "arrow.triangle.2.circlepath"),
        ActivityItem(title: "View reset", detail: "Pan and zoom restored", time: "Yesterday", iconName: "arrow.counterclockwise")
    ]

    var body: some View {
        NavigationStack {
            List(activities) { item in
                HStack(spacing: 14) {
                    Image(systemName: item.iconName)
                        .font(.title3)
                        .foregroundStyle(.tint)
                        .frame(width: 36, height: 36)
                        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title)
                            .font(.headline)
                        Text(item.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Text(item.time)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 4)
            }
            .navigationTitle("Activity")
        }
    }
}

struct ActivityItem: Identifiable {
    let id = UUID()
    let title: String
    let detail: String
    let time: String
    let iconName: String
}

struct SettingsView: View {
    @Environment(AppAppearance.self) private var appearance

    var body: some View {
        @Bindable var appearance = appearance

        Form {
            Section("Appearance") {
                Toggle("Dark Mode", isOn: $appearance.isDarkMode)
            }

            Section("About") {
                LabeledContent("Application", value: "Qelthrix")
                LabeledContent("View", value: "Repository History")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
    }
}

#Preview("Qelthrix App") {
    AppShellView()
        .environment(AppAppearance())
}
