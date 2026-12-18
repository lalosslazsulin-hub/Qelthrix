// qelthrix_tree.swift
// Idiomatic Swift replacement for qelthrix_tree.c
// Provides a generic, value-semantic arena-backed tree with traversal,
// search, structural mutation, diagnostics, and JSON-friendly export.

import Foundation

public enum QelthrixTreeError: Error, Equatable, CustomStringConvertible {
    case invalidNodeID(Int)
    case cycleDetected(Int)
    case duplicateRoot
    case missingRoot
    case invalidPayload(String)

    public var description: String {
        switch self {
        case .invalidNodeID(let id):
            return "Invalid node ID: \(id)"
        case .cycleDetected(let id):
            return "Cycle detected involving node ID: \(id)"
        case .duplicateRoot:
            return "Tree already has a root node"
        case .missingRoot:
            return "Tree does not have a root node"
        case .invalidPayload(let reason):
            return "Invalid payload: \(reason)"
        }
    }
}

public enum QelthrixTraversalOrder: String, CaseIterable, Sendable {
    case preOrder
    case postOrder
    case levelOrder
}

public struct QelthrixNode<Payload: Sendable>: Identifiable, Sendable {
    public let id: Int
    public var payload: Payload
    public var parentID: Int?
    public var childrenIDs: [Int]
    public var metadata: [String: String]

    public init(
        id: Int,
        payload: Payload,
        parentID: Int? = nil,
        childrenIDs: [Int] = [],
        metadata: [String: String] = [:]
    ) {
        self.id = id
        self.payload = payload
        self.parentID = parentID
        self.childrenIDs = childrenIDs
        self.metadata = metadata
    }
}

public struct QelthrixTreeStats: Equatable, Sendable {
    public let nodeCount: Int
    public let liveCount: Int
    public let tombstoneCount: Int
    public let leafCount: Int
    public let maxDepth: Int
    public let branchingFactor: Double
}

public struct QelthrixTree<Payload: Sendable>: Sendable {
    private var nodes: [QelthrixNode<Payload>?] = []
    private var freeIDs: [Int] = []
    private var rootID: Int?
    private var generation: UInt64 = 0

    public init() {}

    public var root: Int? { rootID }
    public var revision: UInt64 { generation }
    public var isEmpty: Bool { liveCount == 0 }

    public var liveCount: Int {
        nodes.reduce(0) { $0 + ($1 == nil ? 0 : 1) }
    }

    public var capacity: Int { nodes.count }

    // MARK: - Allocation & Lookup

    public func contains(id: Int) -> Bool {
        guard nodes.indices.contains(id) else { return false }
        return nodes[id] != nil
    }

    public func node(id: Int) throws -> QelthrixNode<Payload> {
        guard nodes.indices.contains(id), let node = nodes[id] else {
            throw QelthrixTreeError.invalidNodeID(id)
        }
        return node
    }

    @discardableResult
    public mutating func setRoot(
        payload: Payload,
        metadata: [String: String] = [:]
    ) throws -> Int {
        if rootID != nil {
            throw QelthrixTreeError.duplicateRoot
        }
        let id = allocateSlot()
        nodes[id] = QelthrixNode(
            id: id,
            payload: payload,
            parentID: nil,
            childrenIDs: [],
            metadata: metadata
        )
        rootID = id
        bumpRevision()
        return id
    }

    @discardableResult
    public mutating func insertChild(
        parentID: Int,
        payload: Payload,
        at index: Int? = nil,
        metadata: [String: String] = [:]
    ) throws -> Int {
        guard nodes.indices.contains(parentID), nodes[parentID] != nil else {
            throw QelthrixTreeError.invalidNodeID(parentID)
        }
        let childID = allocateSlot()
        nodes[childID] = QelthrixNode(
            id: childID,
            payload: payload,
            parentID: parentID,
            childrenIDs: [],
            metadata: metadata
        )
        var parent = nodes[parentID]!
        if let index {
            let clamped = max(0, min(index, parent.childrenIDs.count))
            parent.childrenIDs.insert(childID, at: clamped)
        } else {
            parent.childrenIDs.append(childID)
        }
        nodes[parentID] = parent
        bumpRevision()
        return childID
    }

    public mutating func updatePayload(id: Int, payload: Payload) throws {
        guard nodes.indices.contains(id), var node = nodes[id] else {
            throw QelthrixTreeError.invalidNodeID(id)
        }
        node.payload = payload
        nodes[id] = node
        bumpRevision()
    }

    public mutating func setMetadata(
        id: Int,
        key: String,
        value: String?
    ) throws {
        guard nodes.indices.contains(id), var node = nodes[id] else {
            throw QelthrixTreeError.invalidNodeID(id)
        }
        if let value {
            node.metadata[key] = value
        } else {
            node.metadata.removeValue(forKey: key)
        }
        nodes[id] = node
        bumpRevision()
    }

    // MARK: - Structural Mutations

    public mutating func moveSubtree(
        nodeID: Int,
        newParentID: Int,
        at index: Int? = nil
    ) throws {
        guard nodeID != rootID else {
            throw QelthrixTreeError.invalidNodeID(nodeID)
        }
        guard nodes.indices.contains(nodeID), var moving = nodes[nodeID] else {
            throw QelthrixTreeError.invalidNodeID(nodeID)
        }
        guard nodes.indices.contains(newParentID), nodes[newParentID] != nil else {
            throw QelthrixTreeError.invalidNodeID(newParentID)
        }
        if isAncestor(candidateAncestor: nodeID, of: newParentID) || nodeID == newParentID {
            throw QelthrixTreeError.cycleDetected(nodeID)
        }

        if let oldParentID = moving.parentID,
           nodes.indices.contains(oldParentID),
           var oldParent = nodes[oldParentID] {
            oldParent.childrenIDs.removeAll { $0 == nodeID }
            nodes[oldParentID] = oldParent
        }

        moving.parentID = newParentID
        nodes[nodeID] = moving

        var newParent = nodes[newParentID]!
        if let index {
            let clamped = max(0, min(index, newParent.childrenIDs.count))
            newParent.childrenIDs.insert(nodeID, at: clamped)
        } else {
            newParent.childrenIDs.append(nodeID)
        }
        nodes[newParentID] = newParent
        bumpRevision()
    }

    @discardableResult
    public mutating func removeSubtree(id: Int) throws -> [Int] {
        guard nodes.indices.contains(id), nodes[id] != nil else {
            throw QelthrixTreeError.invalidNodeID(id)
        }
        let idsToRemove = try collectSubtreeIDs(root: id)

        if let parentID = nodes[id]?.parentID,
           nodes.indices.contains(parentID),
           var parent = nodes[parentID] {
            parent.childrenIDs.removeAll { $0 == id }
            nodes[parentID] = parent
        }

        for targetID in idsToRemove {
            nodes[targetID] = nil
            freeIDs.append(targetID)
        }

        if id == rootID {
            rootID = nil
        }
        bumpRevision()
        return idsToRemove
    }

    public mutating func compact() {
        var remapped: [Int: Int] = [:]
        var nextNodes: [QelthrixNode<Payload>?] = []

        for slot in nodes where slot != nil {
            let oldID = slot!.id
            let newID = nextNodes.count
            remapped[oldID] = newID
            nextNodes.append(slot)
        }

        for i in nextNodes.indices {
            guard var current = nextNodes[i] else { continue }
            let mappedID = remapped[current.id]!
            let mappedParent = current.parentID.flatMap { remapped[$0] }
            let mappedChildren = current.childrenIDs.compactMap { remapped[$0] }
            current = QelthrixNode(
                id: mappedID,
                payload: current.payload,
                parentID: mappedParent,
                childrenIDs: mappedChildren,
                metadata: current.metadata
            )
            nextNodes[i] = current
        }

        nodes = nextNodes
        freeIDs.removeAll(keepingCapacity: true)
        rootID = rootID.flatMap { remapped[$0] }
        bumpRevision()
    }

    // MARK: - Queries & Traversals

    public func depth(of id: Int) throws -> Int {
        var currentID = id
        var steps = 0
        var seen = Set<Int>()

        while let current = nodes[safe: currentID], let node = current {
            if !seen.insert(node.id).inserted {
                throw QelthrixTreeError.cycleDetected(node.id)
            }
            guard let parentID = node.parentID else {
                return steps
            }
            steps += 1
            currentID = parentID
        }
        throw QelthrixTreeError.invalidNodeID(id)
    }

    public func ancestors(of id: Int) throws -> [Int] {
        guard nodes.indices.contains(id), nodes[id] != nil else {
            throw QelthrixTreeError.invalidNodeID(id)
        }
        var result: [Int] = []
        var cursor = nodes[id]?.parentID
        var seen = Set<Int>([id])

        while let currentID = cursor {
            if !seen.insert(currentID).inserted {
                throw QelthrixTreeError.cycleDetected(currentID)
            }
            result.append(currentID)
            cursor = nodes[safe: currentID]?.flatMap { $0.parentID }
        }
        return result
    }

    public func lowestCommonAncestor(_ a: Int, _ b: Int) throws -> Int? {
        let pathA = Set([a] + (try ancestors(of: a)))
        if pathA.contains(b) { return b }
        for ancestor in try ancestors(of: b) {
            if pathA.contains(ancestor) { return ancestor }
        }
        return nil
    }

    public func findFirst(where predicate: (QelthrixNode<Payload>) -> Bool) -> Int? {
        for id in traverse(order: .preOrder) {
            if let node = nodes[safe: id] ?? nil, predicate(node) {
                return id
            }
        }
        return nil
    }

    public func traverse(order: QelthrixTraversalOrder) -> [Int] {
        guard let rootID, nodes[safe: rootID] != nil else { return [] }
        switch order {
        case .preOrder:
            var out: [Int] = []
            dfsPre(id: rootID, out: &out)
            return out
        case .postOrder:
            var out: [Int] = []
            dfsPost(id: rootID, out: &out)
            return out
        case .levelOrder:
            var out: [Int] = []
            var queue: [Int] = [rootID]
            var head = 0
            while head < queue.count {
                let current = queue[head]
                head += 1
                out.append(current)
                if let children = nodes[safe: current]?.flatMap({ $0.childrenIDs }) {
                    queue.append(contentsOf: children)
                }
            }
            return out
        }
    }

    public func statistics() -> QelthrixTreeStats {
        let liveIDs = traverse(order: .preOrder)
        let tombstones = nodes.count - liveCount
        var leaves = 0
        var maxDepth = 0
        var totalChildren = 0

        for id in liveIDs {
            guard let node = nodes[safe: id] ?? nil else { continue }
            if node.childrenIDs.isEmpty {
                leaves += 1
            } else {
                totalChildren += node.childrenIDs.count
            }
            if let d = try? depth(of: id), d > maxDepth {
                maxDepth = d
            }
        }

        let branching = liveIDs.isEmpty ? 0.0 : Double(totalChildren) / Double(liveIDs.count)
        return QelthrixTreeStats(
            nodeCount: nodes.count,
            liveCount: liveCount,
            tombstoneCount: tombstones,
            leafCount: leaves,
            maxDepth: maxDepth,
            branchingFactor: branching
        )
    }

    // MARK: - Validation & Formatting

    public func validateAcyclic() throws {
        guard let rootID else { return }
        var visiting = Set<Int>()
        var visited = Set<Int>()

        func visit(_ id: Int) throws {
            if visiting.contains(id) {
                throw QelthrixTreeError.cycleDetected(id)
            }
            if visited.contains(id) { return }
            guard let node = nodes[safe: id] ?? nil else {
                throw QelthrixTreeError.invalidNodeID(id)
            }
            visiting.insert(id)
            for childID in node.childrenIDs {
                try visit(childID)
            }
            visiting.remove(id)
            visited.insert(id)
        }

        try visit(rootID)
    }

    public func dumpASCII(label: (QelthrixNode<Payload>) -> String) -> String {
        guard let rootID, let rootNode = nodes[safe: rootID] ?? nil else {
            return "<empty qelthrix tree>"
        }
        var lines: [String] = [label(rootNode)]
        appendASCII(id: rootID, prefix: "", lines: &lines, label: label)
        return lines.joined(separator: "\n")
    }

    // MARK: - Private Helpers

    private mutating func allocateSlot() -> Int {
        if let recycled = freeIDs.popLast() {
            return recycled
        }
        let id = nodes.count
        nodes.append(nil)
        return id
    }

    private mutating func bumpRevision() {
        generation &+= 1
    }

    private func isAncestor(candidateAncestor: Int, of descendant: Int) -> Bool {
        var cursor = nodes[safe: descendant]?.flatMap { $0.parentID }
        var hops = 0
        let limit = nodes.count + 1
        while let id = cursor, hops < limit {
            if id == candidateAncestor { return true }
            cursor = nodes[safe: id]?.flatMap { $0.parentID }
            hops += 1
        }
        return false
    }

    private func collectSubtreeIDs(root: Int) throws -> [Int] {
        var result: [Int] = []
        var stack: [Int] = [root]
        var seen = Set<Int>()

        while let current = stack.popLast() {
            if !seen.insert(current).inserted {
                throw QelthrixTreeError.cycleDetected(current)
            }
            guard let node = nodes[safe: current] ?? nil else {
                throw QelthrixTreeError.invalidNodeID(current)
            }
            result.append(current)
            stack.append(contentsOf: node.childrenIDs.reversed())
        }
        return result
    }

    private func dfsPre(id: Int, out: inout [Int]) {
        guard let node = nodes[safe: id] ?? nil else { return }
        out.append(id)
        for childID in node.childrenIDs {
            dfsPre(id: childID, out: &out)
        }
    }

    private func dfsPost(id: Int, out: inout [Int]) {
        guard let node = nodes[safe: id] ?? nil else { return }
        for childID in node.childrenIDs {
            dfsPost(id: childID, out: &out)
        }
        out.append(id)
    }

    private func appendASCII(
        id: Int,
        prefix: String,
        lines: inout [String],
        label: (QelthrixNode<Payload>) -> String
    ) {
        guard let node = nodes[safe: id] ?? nil else { return }
        let children = node.childrenIDs
        for (idx, childID) in children.enumerated() {
            let isLast = idx == children.count - 1
            let connector = isLast ? "`-- " : "|-- "
            if let child = nodes[safe: childID] ?? nil {
                lines.append(prefix + connector + label(child))
            }
            let nextPrefix = prefix + (isLast ? "    " : "|   ")
            appendASCII(id: childID, prefix: nextPrefix, lines: &lines, label: label)
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - Codable Export Helper

public struct QelthrixSnapshot<Payload: Codable & Sendable>: Codable, Sendable {
    public let rootID: Int?
    public let nodes: [QelthrixNodeSnapshot<Payload>]

    public struct QelthrixNodeSnapshot<P: Codable & Sendable>: Codable, Sendable {
        public let id: Int
        public let payload: P
        public let parentID: Int?
        public let childrenIDs: [Int]
        public let metadata: [String: String]
    }
}

public extension QelthrixTree where Payload: Codable {
    func makeSnapshot() -> QelthrixSnapshot<Payload> {
        let exported: [QelthrixSnapshot<Payload>.QelthrixNodeSnapshot<Payload>] = nodes
            .compactMap { $0 }
            .map { node in
                .init(
                    id: node.id,
                    payload: node.payload,
                    parentID: node.parentID,
                    childrenIDs: node.childrenIDs,
                    metadata: node.metadata
                )
            }
        return QelthrixSnapshot(rootID: rootID, nodes: exported)
    }

    static func fromSnapshot(_ snapshot: QelthrixSnapshot<Payload>) throws -> QelthrixTree<Payload> {
        var tree = QelthrixTree<Payload>()
        let maxID = snapshot.nodes.map(\.id).max() ?? -1
        tree.nodes = Array(repeating: nil, count: max(0, maxID + 1))

        for entry in snapshot.nodes {
            guard entry.id >= 0 else {
                throw QelthrixTreeError.invalidNodeID(entry.id)
            }
            tree.nodes[entry.id] = QelthrixNode(
                id: entry.id,
                payload: entry.payload,
                parentID: entry.parentID,
                childrenIDs: entry.childrenIDs,
                metadata: entry.metadata
            )
        }

        let presentIDs = Set(snapshot.nodes.map(\.id))
        var occupied = Set<Int>()
        for entry in snapshot.nodes {
            if let parentID = entry.parentID, !presentIDs.contains(parentID) {
                throw QelthrixTreeError.invalidNodeID(parentID)
            }
            for childID in entry.childrenIDs {
                if !presentIDs.contains(childID) {
                    throw QelthrixTreeError.invalidNodeID(childID)
                }
                occupied.insert(childID)
            }
        }

        if let root = snapshot.rootID {
            guard presentIDs.contains(root) else {
                throw QelthrixTreeError.invalidNodeID(root)
            }
            tree.rootID = root
        } else {
            tree.rootID = snapshot.nodes.first { !occupied.contains($0.id) }?.id
        }

        try tree.validateAcyclic()
        return tree
    }
}
