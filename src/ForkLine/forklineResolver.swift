import Foundation

public enum ForgeHost: String, Codable, Sendable {
    case github
    case gitlab
}

public struct ForkNode: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let host: ForgeHost
    public let namespace: String
    public let project: String
    public let canonicalUrl: String
    public let defaultBranch: String
    public let isFork: Bool
    public let aheadBy: Int
    public let behindBy: Int
    public let lastActivityAt: String

    public var displayPath: String {
        namespace.isEmpty ? project : "\(namespace)/\(project)"
    }
}

public struct ForkLineage: Codable, Sendable {
    public let target: ForkNode
    public let parent: ForkNode?
    public let root: ForkNode?
    public let activeSiblings: [ForkNode]
    public let lineageDepth: Int
}

public struct ForkGraphEdge: Identifiable, Sendable {
    public let id: String
    public let sourceId: String
    public let targetId: String
    public let divergenceScore: Double
    public let isPrimaryPath: Bool
}

public final class ForklineBridge {
    private let decoder: JSONDecoder

    public init() {
        self.decoder = JSONDecoder()
    }

    public func decodeLineage(from jsonData: Data) throws -> ForkLineage {
        try decoder.decode(ForkLineage.self, from: jsonData)
    }

    /// Converts a resolved ForkLineage into directed graph edges with normalized divergence weights.
    public func buildTopologyEdges(from lineage: ForkLineage) -> [ForkGraphEdge] {
        var edges: [ForkGraphEdge] = []
        let rootNode = lineage.root ?? lineage.target

        if let parent = lineage.parent, parent.id != rootNode.id {
            edges.append(ForkGraphEdge(
                id: "\(rootNode.id)->\(parent.id)",
                sourceId: rootNode.id,
                targetId: parent.id,
                divergenceScore: 0.25,
                isPrimaryPath: true
            ))
        }

        if let parent = lineage.parent {
            let totalDelta = Double(max(1, lineage.target.aheadBy + lineage.target.behindBy))
            let weight = min(1.0, log10(totalDelta + 1.0) / 3.0)
            edges.append(ForkGraphEdge(
                id: "\(parent.id)->\(lineage.target.id)",
                sourceId: parent.id,
                targetId: lineage.target.id,
                divergenceScore: weight,
                isPrimaryPath: true
            ))
        }

        for sibling in lineage.activeSiblings {
            edges.append(ForkGraphEdge(
                id: "\(rootNode.id)->\(sibling.id)",
                sourceId: rootNode.id,
                targetId: sibling.id,
                divergenceScore: 0.15,
                isPrimaryPath: false
            ))
        }

        return edges
    }
}
