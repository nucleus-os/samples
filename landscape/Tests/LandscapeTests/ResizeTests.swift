import Nucleus
import Testing

@testable import Landscape

@MainActor
@Test func resizingReflowsTheArtworkAndControlsTogether() throws {
    let scene = WindowScene(inMemoryWindows: [])
    try scene.uiContext.construct {
        let root = Landscape(effect: terrainShader)
        let scroll = try #require(root.subviews.first as? ScrollView)
        let studio = try #require(scroll.documentView)
        let terrain = try #require(studio.subviews.first { $0 is Terrain })
        let reset = try #require(studio.subviews.first { $0.accessibilityLabel == "Reset" })
        let lens = try #require(studio.subviews.first { $0 is Lens })
        let wave = try #require(
            studio.subviews.first { $0.accessibilityLabel == "Wave height" && $0 is Track })
        let glass = try #require(studio.subviews.first { $0 is GlassSwitch })
        let blur = try #require(
            studio.subviews.first { $0.accessibilityLabel == "Blur radius" && $0 is Track })
        let sizes: [(Double, Double, Bool)] = [
            (780, 720, true), (320, 675, true), (768, 1024, true), (900, 450, true),
            (900, 720, false), (1440, 990, false), (390, 844, true), (844, 390, true),
            (780, 549, true), (780, 550, true),
        ]
        for (width, height, stacked) in sizes {
            root.frame = Rect(x: 0, y: 0, width: width, height: height)
            root.layoutIfNeeded()
            #expect(!studio.needsLayout)
            #expect(studio.frame.size.width == width)
            #expect(wave.frame.origin.y + wave.frame.size.height <= glass.frame.origin.y)
            #expect(glass.frame.origin.y + glass.frame.size.height <= blur.frame.origin.y)
            #expect(reset.frame.origin.x + reset.frame.size.width <= width)
            let right = terrain.frame.origin.x + terrain.frame.size.width
            let bottom = terrain.frame.origin.y + terrain.frame.size.height
            #expect(right <= width)
            #expect(lens.frame.origin.x >= terrain.frame.origin.x)
            #expect(lens.frame.origin.x + lens.frame.size.width <= right)
            #expect(lens.frame.origin.y + lens.frame.size.height <= bottom)
            if stacked {
                #expect(bottom <= height)
                #expect(reset.frame.origin.y >= bottom)
            } else {
                #expect(reset.frame.origin.x >= right)
                #expect(reset.frame.origin.y < bottom)
            }
        }
    }
}
