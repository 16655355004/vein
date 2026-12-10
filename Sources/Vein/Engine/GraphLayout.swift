import Foundation

/// O(N * L) topological commit graph swimlane assigner.
/// Produces clean, minimal-crossing Bezier rails ready for GPU/CoreGraphics rendering.
enum GraphLayoutEngine {
    static let paletteCount = 6

    private struct Lane {
        var expectedHash: String
        var colorIndex: Int
    }

    static func computeLayout(for commits: [CommitSummary]) -> [GraphRowLayout] {
        var lanes: [Lane?] = []
        var nextColor = 0
        var rows: [GraphRowLayout] = []
        rows.reserveCapacity(commits.count)

        func allocateColor() -> Int {
            let c = nextColor % paletteCount
            nextColor += 1
            return c
        }

        func firstEmptyLane() -> Int {
            if let idx = lanes.firstIndex(where: { $0 == nil }) {
                return idx
            }
            lanes.append(nil)
            return lanes.count - 1
        }

        for commit in commits {
            let activeBefore: [(column: Int, colorIndex: Int)] = lanes.enumerated().compactMap { idx, lane in
                guard let lane else { return nil }
                return (idx, lane.colorIndex)
            }

            // Find all lanes currently expecting this commit
            var matchingCols: [Int] = []
            for (idx, lane) in lanes.enumerated() where lane?.expectedHash == commit.hash {
                matchingCols.append(idx)
            }

            let commitCol: Int
            let commitColor: Int
            var incomingEdges: [GraphEdge] = []

            if let primary = matchingCols.first {
                commitCol = primary
                commitColor = lanes[primary]?.colorIndex ?? allocateColor()

                // Secondary lanes pointing to the same commit merge into commitCol from above
                for col in matchingCols {
                    if let lane = lanes[col] {
                        incomingEdges.append(GraphEdge(fromColumn: col, toColumn: commitCol, colorIndex: lane.colorIndex))
                    }
                    lanes[col] = nil
                }
            } else {
                // Brand new branch tip / head
                commitCol = firstEmptyLane()
                commitColor = allocateColor()
            }

            // Assign outgoing edges for parents
            var outgoingEdges: [GraphEdge] = []
            let parents = commit.parents

            if let firstParent = parents.first {
                // Keep primary parent in the same column if possible, unless already tracked in an earlier lane
                if let existingCol = lanes.firstIndex(where: { $0?.expectedHash == firstParent }) {
                    let existingColor = lanes[existingCol]?.colorIndex ?? commitColor
                    outgoingEdges.append(GraphEdge(fromColumn: commitCol, toColumn: existingCol, colorIndex: commitColor))
                    // Keep existing lane intact
                    _ = existingColor
                } else {
                    lanes[commitCol] = Lane(expectedHash: firstParent, colorIndex: commitColor)
                    outgoingEdges.append(GraphEdge(fromColumn: commitCol, toColumn: commitCol, colorIndex: commitColor))
                }

                // Additional parents (merge commits)
                for extraParent in parents.dropFirst() {
                    if let existingCol = lanes.firstIndex(where: { $0?.expectedHash == extraParent }) {
                        let c = lanes[existingCol]?.colorIndex ?? allocateColor()
                        outgoingEdges.append(GraphEdge(fromColumn: commitCol, toColumn: existingCol, colorIndex: c))
                    } else {
                        let newCol = firstEmptyLane()
                        let c = allocateColor()
                        lanes[newCol] = Lane(expectedHash: extraParent, colorIndex: c)
                        outgoingEdges.append(GraphEdge(fromColumn: commitCol, toColumn: newCol, colorIndex: c))
                    }
                }
            }

            // Trim trailing empty lanes so graph width stays compact
            while lanes.last == nil && !lanes.isEmpty {
                lanes.removeLast()
            }

            let maxCol = max(
                commitCol + 1,
                activeBefore.map { $0.column + 1 }.max() ?? 1,
                lanes.count
            )

            rows.append(GraphRowLayout(
                commit: commit,
                column: commitCol,
                colorIndex: commitColor,
                maxColumns: max(1, min(maxCol, 10)),
                activeColumnsBefore: activeBefore,
                incomingEdges: incomingEdges,
                outgoingEdges: outgoingEdges,
                isMerge: parents.count > 1
            ))
        }

        return rows
    }
}
