import Nucleus

@MainActor
final class Landscape: View {
    private let viewport = ScrollView()
    private let studio: Studio

    init(effect: String) {
        studio = Studio(effect: effect)
        super.init()
        viewport.documentView = studio
        addSubview(viewport)
    }
    isolated deinit {}

    override func layout() {
        let safe = window?.windowScene?.insets.safeArea ?? .zero
        viewport.frame = Rect(
            x: safe.left, y: safe.top,
            width: max(0, bounds.size.width - safe.left - safe.right),
            height: max(0, bounds.size.height - safe.top - safe.bottom))
        studio.fit(to: viewport.frame.size)
        viewport.clampScrollPosition()
    }
}

@MainActor
private final class Studio: View {
    let terrain: Terrain
    private let mark = Glyph(.mark, "Nucleus")
    private let brand = caption("Nucleus", 24, bold: true)
    private let lab = caption("Rendering lab", 17, muted)
    private let badge: Label
    private let expand = Glyph(.expand, "Fullscreen")
    private let reset = Glyph(.reset, "Reset")
    private let pause = Glyph(.pause, "Pause")
    private let previous = Glyph(.previous, "Previous scene")
    private let next = Glyph(.next, "Next scene")
    private let chapter = caption("", 13, ink(0xffe2dced), bold: true)
    private let title = caption("", 52, bold: true)
    private let heading = caption("Scene controls", 20, bold: true)
    private let environment = caption("Environment", 14, muted)
    private let swatches: [Swatch]
    private let sliders = [Track(), Track(), Track()]
    private let names = ["Motion speed", "Wave height", "Blur radius"].map { caption($0, 15) }
    private let values = (0..<3).map { _ in caption("", 14, lilac, bold: true) }
    private let glass = GlassSwitch()
    private let lens = Lens()
    private let metrics: [Label]
    private let readings = (0..<4).map { _ in caption("", 22, bold: true) }
    private var u = 0.29, v = 0.49
    private var last: UInt64?
    private(set) var playing = true
    var sigma: Float { Float(sliders[2].value * 22) }
    private var sampleStart: UInt64?
    private var frames = 0

    init(effect: String) {
        terrain = Terrain(effect)
        badge = caption("SkSL", 14, ink(0xff8ceabe), bold: true)
        metrics = ["Frame rate", "Palette", "Wave height", "Lens blur"].map { caption($0, 14, muted) }
        swatches = ["Dusk", "Tide", "Ember"].enumerated().map {
            Swatch(effect, index: $0.offset, name: $0.element)
        }
        super.init()
        for child: View in [
            mark, brand, lab, badge, expand, terrain, lens, pause, chapter, title, previous, next,
            heading, reset, environment, glass,
        ] {
            addSubview(child)
        }
        for i in 0..<3 {
            addSubview(swatches[i])
            swatches[i].activate = { [weak self] in self?.select(i) }
            addSubview(names[i])
            addSubview(values[i])
            values[i].alignment = .trailing
            let slider = sliders[i]
            slider.accessibilityLabel = names[i].text
            slider.onChange { [weak self] _ in self?.refresh() }
            addSubview(slider)
        }
        for label in metrics + readings { addSubview(label) }
        expand.activate = { [weak self] in self?.window?.toggleFullScreen() }
        reset.activate = { [weak self] in self?.restore() }
        pause.activate = { [weak self] in self?.toggleMotion() }
        previous.activate = { [weak self] in self?.cycle(-1) }
        next.activate = { [weak self] in self?.cycle(1) }
        glass.onChange { [weak self] _ in self?.refresh() }
        lens.move = { [weak self] point in
            guard let self else { return }
            let rect = terrain.frame
            u = min(0.83, max(0.17, (point.x - rect.origin.x) / rect.size.width))
            v = min(0.68, max(0.25, (point.y - rect.origin.y) / rect.size.height))
            placeLens()
        }
        restore()
        requestFrames { [weak self] frame in self?.tick(frame.targetPresentationNanoseconds) }
    }
    isolated deinit {}

    private func tick(_ time: UInt64) {
        defer { last = time }
        if playing {
            let start = sampleStart ?? time
            sampleStart = start
            if time > start, time - start >= 500_000_000 {
                readings[0].text = "\(Int((Double(frames) * 1e9 / Double(time - start)).rounded())) fps"
                sampleStart = time
                frames = 0
            }
            frames += 1
        }
        guard playing, let last, time > last else { return }
        terrain.phase += Float(min(0.08, Double(time - last) / 1e9) * sliders[0].value * 2)
    }

    override func handleEvent(_ event: Event) -> EventHandling {
        guard event.type == .keyDown else { return super.handleEvent(event) }
        switch event.keyCode {
        case .leftArrow: cycle(-1)
        case .rightArrow: cycle(1)
        case .space: toggleMotion()
        case .letterG: glass.isOn.toggle()
        case .letterR: restore()
        case .letterF: window?.toggleFullScreen()
        default: return super.handleEvent(event)
        }
        return .handled
    }

    private func restore() {
        u = 0.29
        v = 0.49
        playing = true
        last = nil
        terrain.phase = 0
        glass.isOn = true
        sliders[0].value = 0.5
        sliders[1].value = 0.6
        sliders[2].value = 0.35
        select(0)
        refresh()
        placeLens()
    }

    // Moving the glass only changes its frame. Keep the center normalized
    // so a window resize or rotation preserves the chosen point.
    private func placeLens() {
        let rect = terrain.frame
        let r = min(rect.size.width, rect.size.height) * 0.145
        lens.frame = Rect(
            x: rect.origin.x + rect.size.width * u - r,
            y: rect.origin.y + rect.size.height * v - r, width: r * 2, height: r * 2)
    }

    private func cycle(_ offset: Int) { select((terrain.sceneIndex + offset + 3) % 3) }
    private func select(_ index: Int) {
        terrain.sceneIndex = index
        readings[1].text = ["Dusk", "Tide", "Ember"][index]
        chapter.text = "0\(index+1)   /   03"
        title.text = ["Afterglow", "Blue hour", "Solstice"][index]
        for i in 0..<3 { swatches[i].isSelected = i == index }
    }
    private func toggleMotion() {
        playing.toggle()
        last = nil
        refresh()
    }
    private func refresh() {
        if last == nil {
            frames = 0
            sampleStart = nil
            readings[0].text = playing ? "Measuring" : "Paused"
        }
        readings[2].text = "\(Int(sliders[1].value * 100))%"
        readings[3].text = glass.isOn ? "\(Int(sigma)) pt" : "Off"
        pause.symbol = playing ? .pause : .play
        pause.accessibilityLabel = playing ? "Pause" : "Play"
        lens.isHidden = !glass.isOn
        lens.backdrop.effect = .gaussianBlur(sigma: Double(sigma))
        sliders[2].isEnabled = glass.isOn
        sliders[2].isHitTestingEnabled = glass.isOn
        terrain.relief = Float(sliders[1].value)
        for i in 0..<3 {
            let slider = sliders[i]
            var colors = effectivePalette
            colors.primary = slider.isEnabled ? lilac : ink(0xff39383f)
            colors.surfaceVariant = ink(0xff39383f)
            colors.onSurface = slider.isEnabled ? paper : Color(0, 0, 0, 0)
            slider.palette = colors
            names[i].textColor = slider.isEnabled ? paper : muted
            values[i].textColor = slider.isEnabled ? lilac : muted
            values[i].text =
                i == 2 ? "\(Int(sigma)) pt" : "\(Int(slider.value*(i == 0 ? 200 : 100)))%"
        }
    }

    private struct Grid: Equatable {
        let w: Double, pad: Double, top: Double, panel: Double, side: Double, artW: Double,
            artH: Double, panelY: Double, panelH: Double
        let narrow: Bool
        var showsBadge: Bool { w >= 350 }
        var titleSize: Float { narrow ? (artW < 320 ? 26 : 32) : 52 }
        init(_ size: Size) {
            w = size.width
            let short = size.height < 550
            narrow = w < 860 || short
            pad = narrow ? min(16, w / 20) : 34
            top = short ? 58 : narrow ? 74 : 94
            panel = narrow ? w - 2 * pad : 310
            side = narrow ? pad : w - pad - panel
            artW = narrow ? panel : side - pad - 22
            if narrow {
                artH = min(490, artW * 1.05, max(230, size.height - top - pad))
            } else {
                artH = max(470, size.height - top - 130)
            }
            panelY = narrow ? top + artH + 16 : top
            panelH = narrow ? 470 : artH
        }
        var columns: Int { w < 640 ? 2 : 4 }
        var column: Double { (w - 2 * pad) / Double(columns) }
        var footer: Double { panelY + panelH + 28 }
    }

    private var grid = Grid(.zero)

    func fit(to viewport: Size) {
        let next = Grid(viewport)
        if title.font.pointSize != next.titleSize {
            title.font = .systemFont(ofSize: next.titleSize, weight: .bold)
        }
        if grid != next {
            grid = next
            setNeedsLayout()
            setNeedsDisplay()
        }
        let height = max(viewport.height, grid.footer + (grid.columns == 2 ? 132 : 80))
        frame = Rect(x: 0, y: 0, width: viewport.width, height: height)
    }

    override func layout() {
        let g = grid
        let pad = g.pad, top = g.top, center = top / 2, edge = g.w - pad
        mark.frame = Rect(x: pad, y: center - 16, width: 32, height: 32)
        brand.placeBaseline(at: center + 8, x: pad + 42, width: 111)
        lab.isHidden = g.narrow
        lab.placeBaseline(at: center + 6, x: pad + 173, width: 180)
        badge.isHidden = !g.showsBadge
        if g.showsBadge { badge.placeBaseline(at: center + 5, x: edge - 125, width: 76) }
        expand.frame = Rect(x: edge - 37, y: center - 20, width: 40, height: 40)
        terrain.frame = Rect(x: pad, y: top, width: g.artW, height: g.artH)
        placeLens()
        pause.frame = Rect(x: pad + 16, y: top + 16, width: 44, height: 44)
        let cy = top + g.artH - (g.narrow ? 36 : 52), end = pad + g.artW - (g.narrow ? 32 : 48)
        let tx = pad + (g.narrow ? 20 : 34)
        chapter.placeBaseline(at: cy - (g.narrow ? 28 : 42), x: tx, width: 145)
        // Center the capitals on the scene buttons.
        title.placeBaseline(at: cy + (g.narrow ? 9 : 18), x: tx, width: end - tx - 72)
        previous.frame = Rect(x: end - 70, y: cy - 21, width: 42, height: 42)
        next.frame = Rect(x: end - 21, y: cy - 21, width: 42, height: 42)

        let left = g.side + 24, span = g.panel - 48, py = g.panelY
        let thumb = (span - 16) / 3
        let extra = g.panelH - 470
        let previewGrowth = min(56, extra / 3)
        let gap = (extra - previewGrowth) / 4
        let motionY = py + 246 + previewGrowth + gap
        let waveY = motionY + 66 + gap
        let glassY = waveY + 57 + gap
        let blurY = glassY + 63 + gap
        let trackCenters = [motionY, waveY, blurY]
        heading.placeBaseline(at: py + 42, x: left, width: span - 35)
        reset.frame = Rect(x: left + span - 24, y: py + 17, width: 36, height: 36)
        environment.placeBaseline(at: py + 94, x: left, width: span)
        glass.frame = Rect(x: left, y: glassY - 21, width: span, height: 42)
        for i in 0..<3 {
            swatches[i].frame = Rect(
                x: left + Double(i) * (thumb + 8) - 3, y: py + 107,
                width: thumb + 6, height: 87 + previewGrowth)
            let y = trackCenters[i]
            names[i].placeBaseline(at: y - 17, x: left, width: span - 84)
            values[i].placeBaseline(at: y - 17, x: left + span - 84, width: 84)
            sliders[i].frame = Rect(x: left, y: y - 16, width: span, height: 32)
        }
        for i in 0..<4 {
            let x = pad + Double(i % g.columns) * g.column,
                y = g.footer + Double(i / g.columns) * 66
            metrics[i].placeBaseline(at: y + 13, x: x, width: g.column - 16)
            readings[i].placeBaseline(at: y + 42, x: x, width: g.column - 16)
        }
    }

    override func draw(in context: GraphicsContext) {
        let g = grid
        let end = g.w - g.pad
        if !g.narrow { context.box(g.pad + 153, g.top / 2 - 10, 1, 20, 0, lineColor) }
        if g.showsBadge {
            context.box(end - 156, g.top / 2 - 15, 108, 30, 15, ink(0xff192621))
            context.box(end - 141, g.top / 2 - 3, 6, 6, 3, ink(0xff70e7aa))
        }
        context.box(g.side, g.panelY, g.panel, g.panelH, 22, lineColor)
        context.box(g.side + 1, g.panelY + 1, g.panel - 2, g.panelH - 2, 21, panelColor)
        context.box(g.side + 24, g.panelY + 68, g.panel - 48, 1, 0, lineColor)
        for i in 0..<4 where i % g.columns != 0 {
            context.box(
                g.pad + Double(i % g.columns) * g.column - 15,
                g.footer + Double(i / g.columns) * 66 + 4, 1, 40, 0, lineColor)
        }
    }
}
