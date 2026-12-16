import SwiftUI

struct QelthrixView: View {
    @StateObject private var service = RepoHistoryService()
    @StateObject private var engine = PrismGraphEngine()

    @State private var selectedSource: ForgeSource = .github
    @State private var identifierInput = "apple/swift-collections"
    @State private var apiToken = ""
    @State private var panOffset: CGSize = .zero
    @State private var panStartOffset: CGSize = .zero
    @State private var zoomScale: CGFloat = 1
    @State private var zoomStartScale: CGFloat = 1

    private var trimmedIdentifier: String {
        identifierInput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.06, blue: 0.09)
                .ignoresSafeArea()

            TimelineView(.animation) { timeline in
                Canvas { context, size in
                    engine.update(at: timeline.date)

                    let center = CGPoint(
                        x: size.width / 2 + panOffset.width,
                        y: size.height / 2 + panOffset.height
                    )

                    context.translateBy(x: center.x, y: center.y)
                    context.scaleBy(x: zoomScale, y: zoomScale)

                    for node in engine.nodes.values {
                        guard let parentID = node.parentID,
                              let parent = engine.nodes[parentID] else { continue }

                        var branch = Path()
                        branch.move(to: parent.position)
                        branch.addLine(to: node.position)

                        context.stroke(
                            branch,
                            with: .color(.white.opacity(0.16)),
                            lineWidth: node.isDirectory ? 1.5 : 0.8
                        )
                    }

                    for node in engine.nodes.values {
                        if node.pulseRadius > 0 {
                            let pulseRect = CGRect(
                                x: node.position.x - node.pulseRadius,
                                y: node.position.y - node.pulseRadius,
                                width: node.pulseRadius * 2,
                                height: node.pulseRadius * 2
                            )
                            context.fill(
                                Path(ellipseIn: pulseRect),
                                with: .color(node.color.opacity(0.28))
                            )
                        }

                        let radius: CGFloat = node.id == "root" ? 7 : (node.isDirectory ? 4.5 : 3.2)
                        let rect = CGRect(
                            x: node.position.x - radius,
                            y: node.position.y - radius,
                            width: radius * 2,
                            height: radius * 2
                        )
                        context.fill(Path(ellipseIn: rect), with: .color(node.color))
                    }
                }
            }
            .simultaneousGesture(
                DragGesture()
                    .onChanged { value in
                        panOffset = CGSize(
                            width: panStartOffset.width + value.translation.width,
                            height: panStartOffset.height + value.translation.height
                        )
                    }
                    .onEnded { _ in
                        panStartOffset = panOffset
                    }
            )
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { scale in
                        zoomScale = min(4, max(0.3, zoomStartScale * scale))
                    }
                    .onEnded { _ in
                        zoomStartScale = zoomScale
                    }
            )

            VStack {
                topControlBar

                if !service.actions.isEmpty {
                    actionStrip
                }

                Spacer()

                if !service.events.isEmpty {
                    bottomTimelineHUD
                } else if !service.isLoading, service.errorMessage == nil {
                    emptyState
                }
            }
            .padding()
        }
    }

    private var topControlBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Picker("Platform", selection: $selectedSource) {
                    ForEach(ForgeSource.allCases, id: \.self) { source in
                        Text(source.rawValue).tag(source)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 240)

                TextField(
                    selectedSource == .github ? "owner/repo" : "GitLab group slug",
                    text: $identifierInput
                )
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif

                SecureField("Token (Optional)", text: $apiToken)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 160)

                Button(action: visualize) {
                    if service.isLoading {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Visualize", systemImage: "sparkles")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(trimmedIdentifier.isEmpty || service.isLoading)

                if panOffset != .zero || zoomScale != 1 {
                    Button("Reset View", systemImage: "arrow.counterclockwise") {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            panOffset = .zero
                            panStartOffset = .zero
                            zoomScale = 1
                            zoomStartScale = 1
                        }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                }
            }

            if let errorMessage = service.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var actionStrip: some View {
        HStack(spacing: 10) {
            ForEach(service.actions) { action in
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(action.title)
                            .font(.caption.bold())
                        Text(action.detail)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: action.iconName)
                        .foregroundStyle(.tint)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
            }

            if service.exactCommitCount > 0 {
                Text("Commits: \(service.exactCommitCount)")
                    .font(.caption.monospacedDigit())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
            }
        }
    }

    private var bottomTimelineHUD: some View {
        HStack(spacing: 16) {
            Button {
                if engine.currentEventIndex >= service.events.count {
                    engine.load(events: service.events)
                }
                engine.isPlaying.toggle()
            } label: {
                Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(engine.isPlaying ? "Pause visualization" : "Play visualization")

            VStack(alignment: .leading, spacing: 2) {
                Text(engine.activeAuthor.isEmpty ? "Ready" : "Contributor: \(engine.activeAuthor)")
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                Text(engine.activeDate.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text("Commit \(min(engine.currentEventIndex, service.events.count)) / \(service.events.count)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white.opacity(0.8))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var emptyState: some View {
        Text("Enter a repository to visualize its history")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: Capsule())
    }

    private func visualize() {
        Task {
            await service.loadVisualization(
                source: selectedSource,
                identifier: trimmedIdentifier,
                token: apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
            )

            if !service.events.isEmpty {
                engine.load(events: service.events)
                engine.isPlaying = true
            }
        }
    }
}
