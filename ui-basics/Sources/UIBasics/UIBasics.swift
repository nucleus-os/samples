// The column arranges ordinary controls. Only the moving ball uses custom geometry.

import Foundation
import Nucleus

@main
struct UIBasics: App {
    var body: some Scene {
        WindowGroup("Nucleus UI basics") {
            SampleRootView()
        }
    }
}

@MainActor
final class SampleRootView: View {
    private let title = Label("Nucleus UI basics")
    private let detail = Label(
        "Resize the window, scroll the list, and pinch or rotate anywhere.")
    private let gestureLabel = Label("No gesture yet")
    private let button = Button(title: "Press me")
    private let slider = Slider()
    private let sliderLabel = Label("Speed 1.0×")
    private let list = ListView()
    private let track = MotionTrack()
    private var presses = 0
    private var speed = 1.0
    private var frames: FrameRequest?
    private var lastFrameNanoseconds: UInt64?
    private var magnification = 1.0
    private var rotation = 0.0

    override init() {
        super.init()
        title.font = .systemFont(ofSize: 24, weight: .bold)
        detail.numberOfLines = 0
        detail.lineBreakMode = .byWordWrapping
        gestureLabel.numberOfLines = 0
        slider.accessibilityLabel = "Speed"

        button.onPress { [weak self] _ in
            guard let self else { return }
            presses += 1
            button.title = "Pressed \(presses)×"
        }
        slider.minimumValue = 0.25
        slider.maximumValue = 4
        slider.value = 1
        slider.onChange { [weak self] value in
            self?.speed = value
            self?.sliderLabel.text = "Speed \(fixed(value, 2))×"
        }

        list.cornerRadius = 8
        list.accessibilityLabel = "Sample rows"
        list.makeRow = { [context = uiContext] in
            let label = context.construct { Label() }
            label.isAccessibilityElement = false
            return label
        }
        list.configureRow = { row, _, index in
            guard let label = row as? Label else { return }
            label.text = "Row \(index + 1)"
            label.textColor = label.effectivePalette.onSurfaceVariant
            label.alignment = .center
        }
        list.accessibilityItemProperties = { _, index in
            AccessibilityProperties(isElement: true, label: "Row \(index + 1)", role: .listItem)
        }
        // The range gives every row a distinct, stable identifier.
        list.applySnapshot(try! CollectionSnapshot(ids: Array(1...60)))

        layoutStyle.flow = .column
        layoutStyle.alignItems = .stretch
        layoutStyle.gap = 12
        padding(24)
        setArrangedBody {
            title
            detail
            gestureLabel
            button.layoutStyle { $0.maxWidth = .points(160) }
            slider.layoutStyle { $0.maxWidth = .points(320) }
            sliderLabel
            track
            list.grow(1)
        }
        updateAppearance()
        updateMotion()
    }

    override var environmentDependencies: UIEnvironmentChanges {
        super.environmentDependencies.union([.textScale, .reducedMotion])
    }

    override func environmentDidChange(_ changes: UIEnvironmentChanges) {
        super.environmentDidChange(changes)
        updateAppearance()
        if changes.contains(.reducedMotion) { updateMotion() }
    }

    private func updateAppearance() {
        let palette = effectivePalette
        backgroundColor = palette.surface
        button.foregroundColor = palette.onSurfaceVariant
        list.backgroundColor = palette.surfaceVariant
        list.rowHeight = 32 * max(1, uiContext.environment.textScale)
        list.reloadVisibleRows()
        for label in [title, detail, gestureLabel, sliderLabel] {
            label.textColor = palette.onSurface
        }
    }

    private func updateMotion() {
        frames?.cancel()
        frames = nil
        lastFrameNanoseconds = nil
        guard !uiContext.environment.reducesMotion else { return }
        frames = requestFrames { [weak self] time in self?.advance(to: time) }
    }

    // Drive only the track from predicted presentation times. The column
    // has no changing clock label to remeasure on every frame.
    private func advance(to time: FrameTime) {
        let now = time.targetPresentationNanoseconds
        if let last = lastFrameNanoseconds, now > last {
            track.phase += Double(now - last) / 1_000_000_000 * speed
        }
        lastFrameNanoseconds = now
    }

    override func handleEvent(_ event: Event) -> EventHandling {
        switch event.type {
        case .magnify:
            magnification *= 1 + event.magnification
            gestureLabel.text =
                "Magnify \(event.scrollPhase) ×\(fixed(magnification, 3))"
                + " (delta \(fixed(event.magnification, 3)))"
            print("magnify phase=\(event.scrollPhase) delta=\(event.magnification)")
            return .handled
        case .rotate:
            rotation += event.rotation
            gestureLabel.text =
                "Rotate \(event.scrollPhase) \(fixed(rotation, 1))°"
                + " (delta \(fixed(event.rotation, 2))°)"
            print("rotate phase=\(event.scrollPhase) delta=\(event.rotation)")
            return .handled
        default:
            return super.handleEvent(event)
        }
    }
}

private final class MotionTrack: View {
    private let ball = View()
    var phase = 0.0 { didSet { setNeedsLayout() } }

    override init() {
        super.init()
        cornerRadius = 12
        ball.cornerRadius = 12
        addSubview(ball)
        viewDidChangeEffectiveAppearance()
    }

    override var intrinsicContentSize: Size { Size(width: 24, height: 24) }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        backgroundColor = effectivePalette.surfaceVariant
        ball.backgroundColor = effectivePalette.primary
    }

    override func layout() {
        let diameter = min(24, bounds.size.width, bounds.size.height)
        let travel = bounds.size.width - diameter
        let position = (sin(phase * .pi) + 1) / 2 * travel
        ball.frame = Rect(x: position, y: 0, width: diameter, height: diameter)
    }
}

/// `value` with `digits` fraction digits.
private func fixed(_ value: Double, _ digits: Int) -> String {
    value.formatted(.number.precision(.fractionLength(digits)).grouping(.never))
}
