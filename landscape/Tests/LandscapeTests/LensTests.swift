import Nucleus
import Testing

@testable import Landscape

@MainActor
@Test(arguments: [false, true])
func draggingTheGlassKeepsTheGrabPointInsideAScrollingDocument(touch: Bool) {
    let scene = WindowScene(inMemoryWindows: [])
    scene.uiContext.construct {
        let scroll = ScrollView()
        scroll.frame = Rect(x: 0, y: 0, width: 240, height: 200)
        let document = View()
        document.frame = Rect(x: 0, y: 0, width: 240, height: 600)
        let lens = Lens()
        lens.frame = Rect(x: 30, y: 90, width: 60, height: 60)
        lens.move = { [weak lens] center in
            lens?.frame.origin = Point(x: center.x - 30, y: center.y - 30)
        }
        document.addSubview(lens)
        scroll.documentView = document
        let window = Window(title: "Glass", frame: scroll.frame)
        window.setContentView(scroll)
        window.orderFront()
        scene.addWindow(window)
        scene.displayBounds = scroll.frame
        scroll.layoutIfNeeded()

        @MainActor func send(_ type: EventType, _ x: Double, _ y: Double) {
            _ = scene.dispatchEvent(
                Event(type: type, location: Point(x: x, y: y), button: .left))
        }
        let down: EventType = touch ? .touchDown : .pointerDown
        let drag: EventType = touch ? .touchMoved : .pointerDragged
        let up: EventType = touch ? .touchUp : .pointerUp
        send(down, 70, 125)
        send(drag, 110, 95)
        #expect(lens.frame.origin == Point(x: 70, y: 60))
        send(drag, 150, 65)
        send(up, 150, 65)
        #expect(lens.frame.origin == Point(x: 110, y: 30))
        #expect(scroll.contentOffset == .zero)

        // A wheel over the glass still belongs to the document.
        _ = scene.dispatchEvent(
            Event(
                type: .scrollWheel, location: Point(x: 150, y: 65),
                scrollDeltaY: 20, scrollSource: .continuous))
        #expect(scroll.contentOffset.y == 20)
        send(down, 130, 35)
        send(drag, 90, 85)
        send(touch ? .touchCancelled : .pointerCancelled, 90, 85)
        #expect(lens.frame.origin == Point(x: 70, y: 80))
        #expect(scroll.contentOffset.y == 20)

        send(down, 210, 160)
        send(drag, 210, 120)
        send(drag, 210, 80)
        send(up, 210, 80)
        #expect(scroll.contentOffset.y == (touch ? 60 : 20))
        #expect(lens.frame.origin == Point(x: 70, y: 80))
    }
}
