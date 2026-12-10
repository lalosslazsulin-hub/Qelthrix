struct RepoPrismView: View {
    @StateObject private var service = RepoHistoryService()
    @StateObject private var engine = PrismGraphEngine()

    @State private var selectedSource: ForgeSource = .github
    @State private var identifierInput: String = "apple/swift-collections"
    @State private var apiToken: String = ""
    @State private var panOffset: CGSize = .zero
    @State private var zoomScale: CGFloat = 1.0

    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.06, blue: 0.09)
                .ignoresSafeArea()

            // 60/120fps Interactive Graph Canvas
            TimelineView(.animation) { timeline in
                Canvas { context, size in
                    engine.update(at: timeline.date)

                    let center = CGPoint(
                        x: size.width / 2 + panOffset.width,
                        y: size.height / 2 + panOffset.height
                    )

                    context.translateBy(x: center.x, y: center.y)
                    context.scaleBy(x: zoomScale, y: zoomScale)

                    // 1. Draw Branches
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

                    // 2. Draw Nodes & Commit Pulses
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
            .gesture(
                DragGesture()
                    .onChanged { value in
                        panOffset = value.translation
                    }
            )
            .gesture(
                MagnificationGesture()
                    .onChanged { scale in
                        zoomScale = max(0.3, min(scale, 4.0))
                    }
            )

            // Top & Bottom HUD Controls
            VStack {
                topControlBar
                Spacer()
                if !service.events.isEmpty {
                    bottomTimelineHUD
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
                    selectedSource == .github ? "owner/repo" : "gitlab-group-slug",
                    text: $identifierInput
                )
                .textFieldStyle(.roundedBorder)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif

                SecureField("Token (Optional)", text: $apiToken)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 160)

                Button {
                    Task {
                        await service.loadVisualization(
                            source: selectedSource,
                            identifier: identifierInput,
                            token: apiToken
                        )
                        engine.load(events: service.events)
                        engine.isPlaying = true
                    }
                } label: {
                    if service.isLoading {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Visualize", systemImage: "sparkles")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(identifierInput.isEmpty || service.isLoading)
            }

            if let errorMessage = service.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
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
}
