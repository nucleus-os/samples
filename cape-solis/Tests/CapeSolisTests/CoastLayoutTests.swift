import Testing

@testable import CapeSolis

@Test func stackedCoastReservesTheRouteAndRespectsTheDrawingSpace() {
    #expect(stackedCoastHeight(width: 360, height: 640) == 320)
    #expect(stackedCoastHeight(width: 720, height: 1200) == 640)
    #expect(stackedCoastHeight(width: 1884, height: 1949) == 1559)
}
