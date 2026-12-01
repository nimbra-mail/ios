import Foundation
import Testing
@testable import Nimbra

/// Inbox zero's night (`Sky`), as the Mac's (`sky.rs`).
struct SkyTests {
    private let sky = Sky()

    /// When each star starts to fall in the first `seconds`.
    private func starts(within seconds: Double) -> [Double] {
        var starts: [Double] = []
        var time = 0.0
        while time < seconds {
            if let fall = sky.fall(at: time), starts.last != fall.start { starts.append(fall.start) }
            time += 0.05
        }
        return starts
    }

    @Test func starsFallNowAndThenNeverTwoAtOnce() {
        let starts = starts(within: 120)
        #expect(starts.first.map { $0 < 4 } == true)
        #expect((5...15).contains(starts.count))
        for (earlier, later) in zip(starts, starts.dropFirst()) {
            #expect((8 - 0.1...22 + 0.1).contains(later - earlier))
        }
    }

    @Test func aFallGoesDownFadesInAndOutAndEnds() throws {
        let start = try #require(starts(within: 10).first)
        var heads: [(y: Double, opacity: Double)] = []
        var time = start
        while time < start + Sky.fall {
            let (fall, streak) = try #require(sky.streak(at: time))
            #expect((0.15...0.85).contains(fall.x) && (0.03...0.23).contains(fall.y))
            #expect(fall.dy > 0)
            heads.append((streak.head.y, streak.opacity))
            time += 1.0 / 120
        }
        #expect(sky.streak(at: start + Sky.fall + 0.01) == nil)
        #expect(zip(heads, heads.dropFirst()).allSatisfy { $1.y >= $0.y })
        #expect(heads.first!.opacity < 0.2 && heads.last!.opacity < 0.2)
        #expect(heads.contains { $0.opacity > 0.9 })
    }

    @Test func nothingFallsBeforeTheFirstOrBetweenFalls() {
        #expect(sky.fall(at: 0) == nil)
        #expect(sky.fall(at: Sky.first - 0.01) == nil)
        #expect(sky.fall(at: Sky.first + Sky.fall + 1) == nil)
    }

    @Test func starsGlintOneAtATimeOnTheArtworksStars() {
        var glinted = Set<Int>()
        var time = 0.0
        while time < 60 {
            let glints = sky.glints(at: time)
            #expect(glints.count <= 2)
            #expect(Set(glints.map(\.star)).count == glints.count)
            for glint in glints {
                #expect(Sky.stars.indices.contains(glint.star))
                #expect((0...1).contains(glint.strength))
                glinted.insert(glint.star)
            }
            time += 0.1
        }
        #expect(glinted.count > 10)
        #expect(Sky.stars.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) })
    }

    @Test func everyNightIsTheSame() {
        #expect(Sky().fall(at: 30) == Sky().fall(at: 30))
        #expect(Sky().glints(at: 30) == Sky().glints(at: 30))
    }
}
