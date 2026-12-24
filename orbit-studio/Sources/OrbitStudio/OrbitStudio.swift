import Nucleus

@main
struct OrbitStudioApp: App {
    var body: some Scene {
        WindowGroup(OrbitStudio.windowTitle) { OrbitStudio() }
    }
}

// Retained application views. All geometry, control actions and drawing live here.
@MainActor
final class OrbitStudio: View {
    static let windowTitle = "Orbit studio"
    private let art = OrbitPrint()
    private let title = Label("Orbit studio")
    private let eyebrow = Label("NUCLEUS    /    PRINT LAB")
    private let density = Label()
    private let rings = Label("Guide rings")
    private let status = Label()
    private let slider = Slider()
    private let guides = Toggle(isOn: true)
    private let colors = Button(title: " Next palette")
    private let reset = Button(title: " Reset")

    override init() {
        super.init()
        title.fontSize = 34
        eyebrow.fontSize = 12
        eyebrow.textColor = Color(0.70, 0.65, 1, 1)
        status.textColor = Color(0.68, 0.70, 0.78, 1)
        slider.minimumValue = 6
        slider.maximumValue = 36
        slider.step = 1
        slider.value = 18
        slider.accessibilityLabel = "Petals"
        guides.accessibilityLabel = "Guide rings"
        for view: View in [art, title, eyebrow, density, rings, slider, guides, colors, reset, status] {
            addSubview(view)
        }
        slider.onChange { [weak self] _ in self?.refresh() }
        guides.onChange { [weak self] _ in self?.refresh() }
        colors.onPress { [weak self] _ in
            guard let self else { return }
            art.inkIndex = (art.inkIndex + 1) % 3
            refresh()
        }
        reset.onPress { [weak self] _ in
            guard let self else { return }
            art.inkIndex = 0
            slider.value = 18
            guides.isOn = true
            refresh()
        }
        refresh()
    }

    isolated deinit {}

    // The probe observes all three controls in a single scalar after frame submission.
    private func refresh() {
        art.count = Int(slider.value)
        art.guides = guides.isOn
        density.text = "Petals     /     \(art.count)"
        status.text = ["01    ·    Apricot", "02    ·    Lagoon", "03    ·    Iris"][art.inkIndex]
        art.setNeedsDisplay()
    }

    override func layout() {
        let safe = window?.windowScene?.insets.safeArea ?? .zero
        let w = bounds.size.width - safe.left - safe.right
        let h = bounds.size.height - safe.top - safe.bottom
        let stacked = w < 750 && (h >= 540 || w < 480)
        let compact = h < (stacked ? 540 : 356)
        let panel = stacked ? max(48, min(w - 48, 410)) : min(290, w * 0.48)
        let gap = compact ? 16.0 : 56.0
        let controls = compact ? 214.0 : 324.0
        let side = max(0, min(
            stacked ? w - 48 : w - panel - gap - 48,
            stacked ? h - controls - 62 : h - 48, 620))
        let left = safe.left + (w - side - (stacked ? 0 : panel + gap)) / 2
        let x = stacked ? safe.left + (w - panel) / 2 : left + side + gap
        let y = safe.top + (stacked ? 44 + side : max(0, (h - controls) / 2))
        art.frame = Rect(x: left, y: safe.top + (stacked ? 22 : (h - side) / 2), width: side, height: side)
        eyebrow.isHidden = compact
        title.isHidden = compact
        eyebrow.frame = Rect(x: x, y: y, width: panel, height: 20)
        title.frame = Rect(x: x, y: y + 25, width: panel, height: 48)
        status.frame = Rect(x: x, y: compact ? y : y + 78, width: panel, height: 24)
        let row = y + controls - 188
        density.frame = Rect(x: x, y: row, width: panel, height: 22)
        slider.frame = Rect(x: x, y: row + 32, width: panel, height: 26)
        rings.frame = Rect(x: x, y: row + 80, width: panel - 46, height: 24)
        guides.frame = Rect(x: x + panel - 38, y: row + 80, width: 38, height: 22)
        let button = (panel - 10) / 2
        colors.frame = Rect(x: x, y: row + 142, width: button, height: 46)
        reset.frame = Rect(x: x + button + 10, y: row + 142, width: button, height: 46)
    }
}

@MainActor
private final class OrbitPrint: View {
    var count = 18
    var guides = true
    var inkIndex = 0
    isolated deinit {}

    override func draw(in context: GraphicsContext) {
        let inks: [(Color, Color)] = [
            (Color(1, 0.39, 0.24, 1), Color(1, 0.85, 0.53, 1)),
            (Color(0.1, 0.57, 0.85, 1), Color(0.52, 1, 0.8, 1)),
            (Color(0.52, 0.32, 1, 1), Color(1, 0.70, 0.93, 1)),
        ]
        let (first, second) = inks[inkIndex]
        let r = bounds.size.width / 2
        var paper = Path()
        paper.addRoundedRect(bounds, radius: 24)
        context.fillColor = Color(0.12, 0.12, 0.17, 1)
        context.fill(paper)
        context.translateBy(x: r, y: r)
        context.concatenate(.scale(x: r / 300, y: r / 300))
        if guides {
            context.strokeColor = Color(0.66, 0.64, 0.85, 0.34)
            context.lineWidth = 1
            for radius in stride(from: 40.0, through: 280, by: 40) {
                var circle = Path()
                circle.addEllipse(
                    in: Rect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius))
                context.stroke(circle)
            }
        }
        for i in 0..<count {
            context.withGraphicsState {
                context.concatenate(.rotation(degrees: Double(i) * 360 / Double(count)))
                context.concatenate(.translation(x: 0, y: -132))
                context.concatenate(.rotation(degrees: 29))
                var petal = Path()
                petal.addEllipse(in: Rect(x: -48, y: -132, width: 96, height: 264))
                context.fillColor = first
                context.alpha = 0.18
                context.fill(petal)
                context.alpha = 1
                context.lineWidth = 2
                context.strokeColor = second
                context.stroke(petal)
                var dot = Path()
                dot.addEllipse(in: Rect(x: -5, y: -121, width: 10, height: 10))
                context.fillColor = second
                context.fill(dot)
            }
        }
    }
}
