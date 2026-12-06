// The walk-in shower (rooms/bathroom/shower.c): the tiled tray, the steel frame with its glass
// clips and linear drain, the rain head and valve on the right wall, the hinged glass door, the
// round light over the enclosure and the figure under the rain. The glass is translucent and
// draws with the water (`drawGlass`).

extension Bathroom {
    enum Shower {
        static let placement = Placement(Layout.showerOrigin)
        static let floorTexture = TextureName("resources/textures/tiles-floor.bmp")
        static let figureFile = "resources/models/shower-figure.obj"

        /// The rain head: its origin is the nozzle face, and outward is the central jet's
        /// direction.
        static let headMount = MountFrame(parent: placement, origin: Vec3(-Layout.headInset, Layout.headHeight, Layout.headOffset),
                                          along: Vec3(1, 0, 0), outward: Vec3(0, -1, 0))

        static func rightWallMount(_ center: Vec3) -> MountFrame {
            MountFrame(parent: placement, origin: center, along: Vec3(0, 0, 1), outward: Vec3(-1, 0, 0))
        }

        /// The figure stands under the rain head, turned to face the door.
        static let figurePlacement = Placement(placement.point(Vec3(-2.35, Layout.trayRise, Layout.headOffset + 0.10)),
                                               yawDegrees: 73)

        // The front glass: a fixed panel on the left, and the door, which swings outward about
        // hinges on the right wall.
        static let doorLeft = -0.51 * Layout.showerWidth + 0.04
        static let doorRight = -0.03
        static let doorHingeInset = 0.057
        static let doorSwing = 68.0

        /// The middle of the doorway on the floor.
        static var doorThreshold: Placement {
            var threshold = placement
            let openingCenter = (doorLeft + doorRight) / 2
            threshold.position = placement.point(Vec3(openingCenter, 0, Layout.showerDepth))
            return threshold
        }

        /// The door's hinge line turned `open` of the way (`placeShowerDoor`).
        static func doorPlacement(open: Double) -> Placement {
            Placement(placement.point(Vec3(-doorHingeInset, 0, Layout.showerDepth)), yawDegrees: doorSwing * open)
        }

        /// The doorway's world x span, and how far the door is open.
        static func doorway(open: Double) -> Doorway {
            Doorway(left: Float(placement.point(Vec3(doorLeft, 0, 0)).x), right: Float(placement.point(Vec3(doorRight, 0, 0)).x),
                    open: Float(open))
        }

        // MARK: Opaque parts

        static func drawTray(into b: inout MeshBuilder) {
            func vertex(_ b: inout MeshBuilder, _ x: Double, _ z: Double, _ u: Double, _ v: Double) {
                b.texCoord(u, v)
                b.vertex(x, Layout.trayRise, z)
            }
            b.color(SIMD3<Float>(0.88, 0.88, 0.86))
            b.withSavedTransform { b in
                b.apply(placement)
                b.beginTile(floor: true, join: .zero, floorTilesPerSide: 15)
                b.bindTexture(floorTexture)
                b.primitive(.quads) { b in
                    b.normal(0, 1, 0)
                    vertex(&b, -Layout.showerWidth, Layout.showerDepth, 0, 1)
                    vertex(&b, 0, Layout.showerDepth, 0.8, 1)
                    vertex(&b, 0, 0, 0.8, 0)
                    vertex(&b, -Layout.showerWidth, 0, 0, 0)
                }
                b.endMaterial()
            }
        }

        /// A capped cylinder along +Z from the origin, 36 slices.
        private static func cylinder(_ b: inout MeshBuilder, radius: Double, height: Double) {
            b.disk(inner: 0, outer: radius, slices: 36, loops: 1, inside: true)
            b.cylinder(base: radius, top: radius, height: height, slices: 36, stacks: 1)
            b.withSavedTransform { b in
                b.translate(0, 0, height)
                b.disk(inner: 0, outer: radius, slices: 36, loops: 1)
            }
        }

        /// Rails along the bottom of the glass, the glass clips (the two on the right wall are
        /// the door hinges), the linear drain, and the rain head on its arm.
        static func drawFrame(into b: inout MeshBuilder) {
            let width = Layout.showerWidth, depth = Layout.showerDepth
            let center = -width / 2
            b.color(metalColor)
            b.beginSurfaceMaterial(.steel)
            b.withSavedTransform { b in
                b.apply(placement)
                b.roundedBox(center, 0.060, depth, width: width, height: 0.12, depth: 0.13, cornerRadius: 0.04,
                             edgeRadius: 0.025, taper: 0)
                b.roundedBox(-width, 0.060, depth / 2, width: 0.13, height: 0.12, depth: depth, cornerRadius: 0.04,
                             edgeRadius: 0.025, taper: 0)
                for side in 0..<2 {
                    let y = 1.14 + (Layout.glassHeight - 2.14) * Double(side)
                    b.roundedBox(-width, y, 0.057, width: 0.18, height: 0.24, depth: 0.18, cornerRadius: 0.05,
                                 edgeRadius: 0.032, taper: 0)
                    b.roundedBox(-doorHingeInset, y, depth, width: 0.18, height: 0.24, depth: 0.18, cornerRadius: 0.05,
                                 edgeRadius: 0.032, taper: 0)
                }

                let drainZ = Layout.drainOffset
                b.roundedBox(center, 0.04, drainZ, width: 2 * Layout.drainHalfLength, height: 0.018, depth: 0.23,
                             cornerRadius: 0.037, edgeRadius: 0.006, taper: 0)
                for i in 0..<17 {
                    b.color(SIMD3<Float>(0.16, 0.18, 0.19))
                    b.box(center + Double(i - 8) * 0.185, 0.050, drainZ, width: 0.06, height: 0.011, depth: 0.125)
                }
            }
            b.color(metalColor)

            // The rain head and its supply arm on the right wall.
            b.withSavedTransform { b in
                b.apply(rightWallMount(Vec3(-0.02, Layout.headHeight + 0.10, Layout.headOffset)))
                cylinder(&b, radius: 0.066, height: 2.27)
            }
            b.withSavedTransform { b in
                b.apply(headMount)
                b.translate(0, 0, -0.16)
                cylinder(&b, radius: Layout.headRadius, height: 0.16)
            }
            b.endMaterial()
        }

        /// The mixing valve on the right wall.
        static func drawValve(into b: inout MeshBuilder) {
            b.color(metalColor)
            b.beginSurfaceMaterial(.steel)
            b.withSavedTransform { b in
                b.apply(rightWallMount(Vec3(0, 3.01, Layout.showerDepth - 1.22)))
                cylinder(&b, radius: 0.23, height: 0.085)
                cylinder(&b, radius: 0.091, height: 0.19)
            }
            b.endMaterial()
        }

        /// The door's pull and its two standoffs, closed, around the door's hinge.
        static func drawDoorHandle(into b: inout MeshBuilder) {
            let doorPull = -0.51 * Layout.showerWidth + 0.20 + doorHingeInset
            b.color(metalColor)
            b.beginSurfaceMaterial(.steel)
            b.roundedBox(doorPull, 2.97, 0.155, width: 0.10, height: 0.84, depth: 0.11, cornerRadius: 0.045,
                         edgeRadius: 0.032, taper: 0)
            for side in [-1.0, 1.0] {
                b.roundedBox(doorPull, 2.97 + side * 0.29, 0.08, width: 0.10, height: 0.10, depth: 0.19,
                             cornerRadius: 0.04, edgeRadius: 0.023, taper: 0)
            }
            b.endMaterial()
        }

        /// A domed acrylic lens under a smaller steel cap: from above the lens shows as a lit
        /// ring.
        static func drawLight(into b: inout MeshBuilder, lit: Bool) {
            let lensEmission = SIMD4<Float>(10.2, 10.8, 11.7, 1)
            let lens = 2 * Layout.showerLightRadius, cap = 0.72 * lens
            let lensBottom = Layout.showerLightY + 0.05, lensHeight = 0.13
            b.beginSurfaceMaterial(.emissive)
            b.material(.emission(lit ? lensEmission : lampAmbient))
            b.color(SIMD3<Float>(0.90, 0.92, 0.95))
            b.roundedBox(Layout.showerLightX, lensBottom + lensHeight / 2, Layout.showerLightZ, width: lens,
                         height: lensHeight, depth: lens, cornerRadius: lens / 2, edgeRadius: 0.06, taper: 0)
            b.material(.emission(lampAmbient))
            b.beginSurfaceMaterial(.steel)
            b.color(metalColor)
            b.roundedBox(Layout.showerLightX, lensBottom + lensHeight + 0.015, Layout.showerLightZ, width: cap,
                         height: 0.03, depth: cap, cornerRadius: cap / 2, edgeRadius: 0.012, taper: 0)
            b.endMaterial()
        }

        static func drawFigure(_ figure: FigureModel, into b: inout MeshBuilder) {
            b.beginSurfaceMaterial(.matte)
            b.color(SIMD3<Float>(0.63, 0.45, 0.36))
            b.withSavedTransform { b in
                b.apply(figurePlacement)
                b.figure(figure)
            }
            b.endMaterial()
        }

        // MARK: Glass

        private static func glassVertex(_ b: inout MeshBuilder, _ x: Double, _ y: Double, _ z: Double, u: Double) {
            b.texCoord(u, Layout.showerOrigin.y + y)
            b.vertex(x, y, z)
        }

        private static func frontGlass(_ b: inout MeshBuilder, left: Double, right: Double, z: Double) {
            b.normal(0, 0, 1)
            glassVertex(&b, left, Layout.glassBase, z, u: 0)
            glassVertex(&b, right, Layout.glassBase, z, u: 1)
            glassVertex(&b, right, Layout.glassHeight, z, u: 1)
            glassVertex(&b, left, Layout.glassHeight, z, u: 0)
        }

        /// The door's glass, closed, around its hinge: drawn by `drawGlass`, and alone as the
        /// door's click target.
        static func drawDoorGlass(into b: inout MeshBuilder) {
            b.primitive(.quads) { b in
                frontGlass(&b, left: doorLeft + doorHingeInset, right: doorRight + doorHingeInset, z: 0)
            }
        }

        /// The panes of the enclosure.
        enum Pane {
            case door, side, fixedFront
        }

        private static func draw(_ pane: Pane, doorOpen: Double, into b: inout MeshBuilder) {
            b.withSavedTransform { b in
                switch pane {
                case .door:
                    b.apply(doorPlacement(open: doorOpen))
                    drawDoorGlass(into: &b)
                case .side:
                    b.apply(placement)
                    b.primitive(.quads) { b in
                        b.normal(-1, 0, 0)
                        glassVertex(&b, -Layout.showerWidth, Layout.glassBase, 0.03, u: 0)
                        glassVertex(&b, -Layout.showerWidth, Layout.glassBase, Layout.showerDepth, u: 1)
                        glassVertex(&b, -Layout.showerWidth, Layout.glassHeight, Layout.showerDepth, u: 1)
                        glassVertex(&b, -Layout.showerWidth, Layout.glassHeight, 0.03, u: 0)
                    }
                case .fixedFront:
                    b.apply(placement)
                    // Carries the frosted seal to the closed door's edge.
                    b.primitive(.quads) { b in frontGlass(&b, left: -Layout.showerWidth, right: doorLeft, z: Layout.showerDepth) }
                }
            }
        }

        /// The panes in the order they draw, grouped into glass layers, for a view looking along
        /// `-viewDirection` (x, z): the front plane separates the outward-swinging door from the
        /// side panel, so the far surfaces draw first, and a new layer (which captures the scene
        /// again) starts only between overlapping panes.
        static func glassLayers(viewDirection: SIMD2<Double>, doorOpen: Double) -> [[Pane]] {
            let fromFront = viewDirection.y >= 0
            let fixedPanesOverlap = fromFront != (viewDirection.x <= 0)
            let firstFixed: Pane = fromFront ? .side : .fixedFront
            let lastFixed: Pane = fromFront ? .fixedFront : .side
            var layers: [[Pane]] = [[]]
            if !fromFront {
                layers[layers.count - 1].append(.door)
                if doorOpen > 0 { layers.append([]) }
            }
            layers[layers.count - 1].append(firstFixed)
            if fixedPanesOverlap { layers.append([]) }
            layers[layers.count - 1].append(lastFixed)
            if fromFront {
                if doorOpen > 0 { layers.append([]) }
                layers[layers.count - 1].append(.door)
            }
            return layers
        }

        /// The glass panes (`showerDrawGlass`). Each layer saves and restores the current
        /// attributes, as renderBeginShowerGlass's glPushAttrib and renderEndLayer's glPopAttrib
        /// do.
        static func drawGlass(into b: inout MeshBuilder, viewDirection: SIMD2<Double>, doorOpen: Double, time: Double,
                              flow: Double) {
            let nozzle = headMount.origin
            let spray = SIMD4<Float>(Float(nozzle.x), Float(nozzle.z), 1.55, Float(flow))
            for layer in glassLayers(viewDirection: viewDirection, doorOpen: doorOpen) {
                b.withSavedAttributes { b in
                    b.beginShowerGlass(bottom: Layout.glassBottom, top: Layout.glassTop, time: time, spray: spray)
                    for pane in layer { draw(pane, doorOpen: doorOpen, into: &b) }
                    b.endLayer()
                }
            }
        }
    }
}
