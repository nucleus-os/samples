// The bathroom's size and where its fixtures stand (rooms/bathroom/bathroom_layout.h), shared by
// its modules. Each value is the reference's expression, grouped as its macros expand, so every
// derived constant rounds the same way.

extension Bathroom {
    /// The room, in world units. Its back (z = `backZ`) and right (x = `rightX`) walls stand; the
    /// left and front sides are open to the camera. The vanity and toilet are placed from the
    /// left side, the shower from the right and back walls.
    enum Layout {
        static let width = 4 * floorTileSize
        static let depth = 3 * floorTileSize
        static let height = 8.6
        static let leftX = -width / 2
        static let rightX = width / 2
        static let backZ = -5.125
        static let frontZ = backZ + depth
        static let floorY = -2.4
        /// One copy of the floor image covers this many marble tiles on a side.
        static let floorTilesPerImage = 4
        /// Glazed wall tiles, one per copy of the wall image.
        static let wallTileWidth = 1.75
        static let wallTileHeight = 4.3

        /// The middle of the vanity, and of the mirror above it.
        static let vanityX = leftX + 2.65
        static let toiletX = leftX + 6.80
        /// Where the rim's wash inlet is, around the bowl and down from the rim.
        static let rimInletAngle = 216.0
        static let rimInletDepth = 0.14

        /// The shower fills the back-right 1.2 by 1.5 floor tiles. Its local coordinates start
        /// at the back-right floor corner (`showerOrigin`).
        static let showerWidth = 1.2 * floorTileSize
        static let showerDepth = 1.5 * floorTileSize
        static let showerOrigin = Vec3(rightX, floorY, backZ)
        static let showerLeft = rightX - showerWidth
        static let showerFront = backZ + showerDepth
        static let glassHeight = 8.38
        static let glassTop = floorY + glassHeight
        static let glassBase = 0.12
        static let glassBottom = floorY + glassBase
        /// The glass is frosted between these heights.
        static let frostBottom = glassBottom + 0.825
        static let frostTop = glassTop - 0.315
        /// With no ceiling, the round shower light floats at ceiling height over the enclosure.
        static let showerLightX = rightX - showerWidth / 2
        static let showerLightY = floorY + 8.44
        static let showerLightZ = backZ + showerDepth / 2
        static let showerLightRadius = 0.62
        /// The rain head (center of its lower face), from the shower's origin.
        static let headInset = 2.28
        static let headHeight = 6.62
        static let headOffset = 4.02
        static let headRadius = 0.55
        /// The tray surface, and the linear drain near the back wall.
        static let trayRise = 0.035
        static let trayY = floorY + trayRise
        static let drainOffset = 0.55
        static let drainZ = backZ + drainOffset
        static let drainHalfLength = 1.69

        /// How high the middle of the mirror hangs on the back wall.
        static let mirrorCenterY = 2.04
    }
}
