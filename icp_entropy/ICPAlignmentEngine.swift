
import Foundation
import simd
import Accelerate

// MARK: - Public API

struct ICPResult {
    /// The 4×4 rigid transform (rotation + translation) that maps source → target.
    let transform: float4x4
    /// Mean point-to-point distance after alignment (metres).
    let finalError: Float
    /// Number of ICP iterations executed.
    let iterations: Int
    /// Whether convergence was reached before the iteration limit.
    let converged: Bool
}

final class ICPAlignmentEngine {

    // MARK: - Configuration

    var maxIterations: Int      = 50
    var convergenceEpsilon: Float = 0.0005   // 0.5 mm
    var outlierThreshold: Float   = 0.4      // reject pairs > 40 cm apart
    var voxelSize: Float          = 0.05     // 5 cm voxel grid for downsampling

    // MARK: - Entry point

    /// Align `sourceVertices` onto `targetVertices`.
    /// This is CPU-heavy; always call from a background Task.
    func align(source: [SIMD3<Float>],
               target: [SIMD3<Float>]) -> ICPResult {

        guard !source.isEmpty, !target.isEmpty else {
            return ICPResult(transform: matrix_identity_float4x4,
                             finalError: 0, iterations: 0, converged: true)
        }

        // 1. Downsample
        var srcPts = voxelDownsample(source, voxelSize: voxelSize)
        let tgtPts = voxelDownsample(target, voxelSize: voxelSize)

        // Build spatial hash once for the (static) target cloud.
        let targetHash = buildSpatialHash(tgtPts, cellSize: outlierThreshold / 2)

        var accumulatedTransform = matrix_identity_float4x4
        var prevError: Float = .infinity
        var finalIter = 0
        var converged = false

        // 2. ICP iterations
        for iter in 0..<maxIterations {
            finalIter = iter

            // a+b. Find inlier correspondences
            var srcInliers: [SIMD3<Float>] = []
            var tgtInliers: [SIMD3<Float>] = []

            for sp in srcPts {
                guard let nearest = nearestNeighbour(to: sp, in: targetHash) else { continue }
                let dist = simd_distance(sp, nearest)
                if dist < outlierThreshold {
                    srcInliers.append(sp)
                    tgtInliers.append(nearest)
                }
            }

            guard srcInliers.count >= 4 else { break }

            // c. Kabsch optimal rigid transform
            let (R, t) = kabsch(source: srcInliers, target: tgtInliers)
            let stepTransform = makeTransform(R: R, t: t)

            // d. Apply to working source cloud
            srcPts = srcPts.map { apply(stepTransform, to: $0) }
            accumulatedTransform = stepTransform * accumulatedTransform

            // Compute mean inlier error
            let error = srcInliers.indices.reduce(0 as Float) { acc, i in
                acc + simd_distance(apply(stepTransform, to: srcInliers[i]), tgtInliers[i])
            } / Float(srcInliers.count)

            // e. Convergence check
            if abs(prevError - error) < convergenceEpsilon {
                converged = true
                prevError = error
                break
            }
            prevError = error
        }

        return ICPResult(transform: accumulatedTransform,
                         finalError: prevError,
                         iterations: finalIter + 1,
                         converged: converged)
    }

    // MARK: - Voxel grid downsampling

    private func voxelDownsample(_ pts: [SIMD3<Float>],
                                 voxelSize: Float) -> [SIMD3<Float>] {
        var voxels: [SIMD3<Int32>: (sum: SIMD3<Float>, count: Int)] = [:]
        for p in pts {
            let key = SIMD3<Int32>(Int32(floor(p.x / voxelSize)),
                                   Int32(floor(p.y / voxelSize)),
                                   Int32(floor(p.z / voxelSize)))
            if var entry = voxels[key] {
                entry.sum  += p
                entry.count += 1
                voxels[key]  = entry
            } else {
                voxels[key] = (p, 1)
            }
        }
        return voxels.values.map { $0.sum / Float($0.count) }
    }

    // MARK: - Spatial hash (target cloud only)

    private typealias SpatialCell = SIMD3<Int32>

    private func buildSpatialHash(_ pts: [SIMD3<Float>],
                                  cellSize: Float) -> [SpatialCell: [SIMD3<Float>]] {
        var hash: [SpatialCell: [SIMD3<Float>]] = [:]
        for p in pts {
            let key = cell(for: p, size: cellSize)
            hash[key, default: []].append(p)
        }
        return hash
    }

    private func nearestNeighbour(to query: SIMD3<Float>,
                                  in hash: [SpatialCell: [SIMD3<Float>]]) -> SIMD3<Float>? {
        // Search the cell the query falls in plus all 26 neighbours.
        let cellSize = outlierThreshold / 2
        let c = cell(for: query, size: cellSize)
        var best: SIMD3<Float>? = nil
        var bestDist: Float = .infinity

        for dx in Int32(-1)...1 {
            for dy in Int32(-1)...1 {
                for dz in Int32(-1)...1 {
                    let neighbour = SpatialCell(c.x + dx, c.y + dy, c.z + dz)
                    guard let pts = hash[neighbour] else { continue }
                    for p in pts {
                        let d = simd_distance(query, p)
                        if d < bestDist { bestDist = d; best = p }
                    }
                }
            }
        }
        return best
    }

    private func cell(for p: SIMD3<Float>, size: Float) -> SpatialCell {
        SpatialCell(Int32(floor(p.x / size)),
                    Int32(floor(p.y / size)),
                    Int32(floor(p.z / size)))
    }

    // MARK: - Kabsch algorithm (3×3 SVD via Jacobi iterations)
    // Returns optimal rotation matrix R and translation t such that
    // t + R·src[i] ≈ tgt[i].

    private func kabsch(source: [SIMD3<Float>],
                        target: [SIMD3<Float>]) -> (simd_float3x3, SIMD3<Float>) {
        let n = Float(source.count)
        let srcCentroid = source.reduce(.zero, +) / n
        let tgtCentroid = target.reduce(.zero, +) / n

        // Centred point sets
        let srcC = source.map { $0 - srcCentroid }
        let tgtC = target.map { $0 - tgtCentroid }

        // Cross-covariance matrix H (3×3)
        var H = simd_float3x3(0)
        for i in source.indices {
            // outer product srcC[i] ⊗ tgtC[i]  → 3×3
            H += outerProduct(srcC[i], tgtC[i])
        }

        // SVD of H via Jacobi (sufficient for 3×3)
        let (U, _, Vt) = svd3x3(H)

        // Ensure proper rotation (det = +1, not -1)
        var R = Vt.transpose * U.transpose
        if simd_determinant(R) < 0 {
            // Flip the last column of V
            var Vfix = Vt.transpose
            Vfix.columns.2 = -Vfix.columns.2
            R = Vfix * U.transpose
        }

        let t = tgtCentroid - R * srcCentroid
        return (R, t)
    }

    // MARK: - Math helpers

    private func outerProduct(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> simd_float3x3 {
        // Column-major: column j = a * b[j]
        simd_float3x3(columns: (a * b.x, a * b.y, a * b.z))
    }

    private func makeTransform(R: simd_float3x3, t: SIMD3<Float>) -> float4x4 {
        float4x4(columns: (
            SIMD4(R.columns.0, 0),
            SIMD4(R.columns.1, 0),
            SIMD4(R.columns.2, 0),
            SIMD4(t.x, t.y, t.z, 1)
        ))
    }

    private func apply(_ m: float4x4, to v: SIMD3<Float>) -> SIMD3<Float> {
        let r = m * SIMD4<Float>(v.x, v.y, v.z, 1)
        return SIMD3<Float>(r.x, r.y, r.z)
    }

    // MARK: - 3×3 Jacobi SVD
    // Decomposes M into U·S·Vᵀ.  For a 3×3 matrix, 20 Jacobi sweeps are
    // more than enough for Float precision.

    private func svd3x3(_ M: simd_float3x3) -> (U: simd_float3x3,
                                                  S: SIMD3<Float>,
                                                  Vt: simd_float3x3) {
        // Work on AᵀA for the right singular vectors (V), then derive U.
        var AtA = M.transpose * M
        var V   = simd_float3x3(1)    // starts as identity

        // Jacobi sweeps on the symmetric matrix AtA
        for _ in 0..<20 {
            for p in 0..<2 {
                for q in (p+1)..<3 {
                    let app = AtA[p][p]
                    let aqq = AtA[q][q]
                    let apq = AtA[p][q]
                    guard abs(apq) > 1e-9 else { continue }

                    let theta = 0.5 * (aqq - app) / apq
                    let t: Float = (theta >= 0)
                        ? 1.0 / (theta + sqrt(1 + theta * theta))
                        : 1.0 / (theta - sqrt(1 + theta * theta))
                    let c = 1.0 / sqrt(1 + t * t)
                    let s = t * c

                    // Apply Jacobi rotation to AtA (in-place, symmetric update)
                    AtA = jacobiRotate(AtA, p: p, q: q, c: c, s: s)

                    // Accumulate into V
                    V = jacobiRotateRight(V, p: p, q: q, c: c, s: s)
                }
            }
        }

        // Singular values = sqrt of eigenvalues of AᵀA
        let S = SIMD3<Float>(sqrt(max(0, AtA[0][0])),
                              sqrt(max(0, AtA[1][1])),
                              sqrt(max(0, AtA[2][2])))

        // U = M·V·S⁻¹  (only for non-zero singular values)
        var U = simd_float3x3(1)
        for i in 0..<3 where S[i] > 1e-9 {
            U[i] = M * V[i] / S[i]
        }

        return (U, S, V.transpose)
    }

    // Apply a Jacobi rotation to a symmetric 3×3 matrix.
    private func jacobiRotate(_ A: simd_float3x3, p: Int, q: Int,
                               c: Float, s: Float) -> simd_float3x3 {
        var B = A
        // Update the p and q rows/columns
        for r in 0..<3 {
            let bp = c * A[p][r] - s * A[q][r]
            let bq = s * A[p][r] + c * A[q][r]
            B[p][r] = bp; B[r][p] = bp
            B[q][r] = bq; B[r][q] = bq
        }
        B[p][p] = c*c*A[p][p] - 2*c*s*A[p][q] + s*s*A[q][q]
        B[q][q] = s*s*A[p][p] + 2*c*s*A[p][q] + c*c*A[q][q]
        B[p][q] = 0; B[q][p] = 0
        return B
    }

    // Accumulate a Jacobi rotation into the right-singular-vector matrix.
    private func jacobiRotateRight(_ V: simd_float3x3, p: Int, q: Int,
                                   c: Float, s: Float) -> simd_float3x3 {
        var B = V
        for r in 0..<3 {
            B[r][p] =  c * V[r][p] + s * V[r][q]
            B[r][q] = -s * V[r][p] + c * V[r][q]
        }
        return B
    }
}

// simd_float3x3 subscript [column][row] helper
private extension simd_float3x3 {
    subscript(col: Int) -> SIMD3<Float> {
        get {
            switch col {
            case 0: return columns.0
            case 1: return columns.1
            default: return columns.2
            }
        }
        set {
            switch col {
            case 0: columns.0 = newValue
            case 1: columns.1 = newValue
            default: columns.2 = newValue
            }
        }
    }
}
