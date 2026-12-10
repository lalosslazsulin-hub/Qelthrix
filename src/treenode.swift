struct TreeNode: Identifiable {
    let id: String // Full directory or file path
    let name: String
    let parentID: String?
    let isDirectory: Bool
    var position: CGPoint
    var targetPosition: CGPoint
    var color: Color
    var pulseRadius: CGFloat = 0
}

class PrismGraphEngine: ObservableObject {
    @Published var nodes: [String: TreeNode] = [:]
    @Published var currentEventIndex: Int = 0
    @Published var activeAuthor: String = ""
    @Published var activeDate: Date = Date()
    @Published var isPlaying: Bool = true

    private var events: [RepoCommitEvent] = []
    private var lastStepTime: Date = .distantPast

    func load(events: [RepoCommitEvent]) {
        self.events = events
        self.nodes.removeAll()
        self.currentEventIndex = 0
        
        // Create root node
        nodes["root"] = TreeNode(
            id: "root",
            name: "root",
            parentID: nil,
            isDirectory: true,
            position: .zero,
            targetPosition: .zero,
            color: .white
        )
    }

    func update(at date: Date) {
        // Animate spring interpolation and decay pulse rings every frame
        for key in nodes.keys {
            guard var node = nodes[key] else { continue }
            node.position.x += (node.targetPosition.x - node.position.x) * 0.12
            node.position.y += (node.targetPosition.y - node.position.y) * 0.12
            if node.pulseRadius > 0 {
                node.pulseRadius = max(0, node.pulseRadius - 0.6)
            }
            nodes[key] = node
        }

        // Advance commit timeline every 0.45 seconds when playing
        guard isPlaying, !events.isEmpty, currentEventIndex < events.count else { return }
        if date.timeIntervalSince(lastStepTime) >= 0.45 {
            applyEvent(events[currentEventIndex])
            currentEventIndex += 1
            lastStepTime = date
        }
    }

    private func applyEvent(_ event: RepoCommitEvent) {
        activeAuthor = event.author
        activeDate = event.timestamp

        for change in event.changes {
            if change.action == .deleted {
                nodes.removeValue(forKey: change.path)
                continue
            }

            let components = change.path.split(separator: "/").map(String.init)
            var currentPath = ""
            var parentID = "root"

            for (index, part) in components.enumerated() {
                let isDir = index < components.count - 1
                currentPath = currentPath.isEmpty ? part : "\(currentPath)/\(part)"

                if var existing = nodes[currentPath] {
                    existing.pulseRadius = isDir ? 8 : 16
                    existing.color = colorForExtension(part, isDir: isDir)
                    nodes[currentPath] = existing
                } else {
                    let parentPos = nodes[parentID]?.targetPosition ?? .zero
                    let angle = deterministicAngle(for: currentPath)
                    let distance: CGFloat = isDir ? CGFloat(55 + index * 22) : 38
                    let target = CGPoint(
                        x: parentPos.x + cos(angle) * distance,
                        y: parentPos.y + sin(angle) * distance
                    )

                    nodes[currentPath] = TreeNode(
                        id: currentPath,
                        name: part,
                        parentID: parentID,
                        isDirectory: isDir,
                        position: parentPos, // Spawns from parent and springs outward
                        targetPosition: target,
                        color: colorForExtension(part, isDir: isDir),
                        pulseRadius: 18
                    )
                }
                parentID = currentPath
            }
        }
    }

    private func deterministicAngle(for path: String) -> CGFloat {
        let hash = abs(path.hashValue)
        return CGFloat(hash % 360) * (.pi / 180.0)
    }

    private func colorForExtension(_ name: String, isDir: Bool) -> Color {
        if isDir { return .cyan.opacity(0.75) }
        if name.hasSuffix(".swift") { return .orange }
        if name.hasSuffix(".ts") || name.hasSuffix(".js") { return .yellow }
        if name.hasSuffix(".py") || name.hasSuffix(".go") { return .mint }
        if name.hasSuffix(".md") || name.hasSuffix(".json") { return .purple }
        return .green
    }
}
