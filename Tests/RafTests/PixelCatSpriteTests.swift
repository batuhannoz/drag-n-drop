import CoreGraphics
import Testing

@testable import Raf

@Suite("Pixel cat sprite")
struct PixelCatSpriteTests {
    @Test("Eating pose keeps the food inside the fixed artwork bounds")
    func eatingFoodFitsArtwork() {
        #expect(
            abs(
                CGFloat(PixelCatSpriteLayout.eatingColumns) * PixelCatSpriteLayout.eatingPixelSize
                    - PixelCatSpriteLayout.artworkWidth
            ) < 0.001)
        #expect(
            PixelCatSpriteLayout.foodPixels.allSatisfy { pixel in
                pixel.x >= 0 && pixel.x < PixelCatSpriteLayout.eatingColumns
                    && pixel.y >= 0
                    && CGFloat(pixel.y + 1) * PixelCatSpriteLayout.eatingPixelSize <= PixelCatSpriteLayout.artworkHeight
            })
    }

    @Test("Food stays beside the eating pose muzzle in either direction")
    func eatingFoodTracksFacingDirection() {
        let leftFacingNose = PixelCatSpriteLayout.catColumn(1, facingRight: false)
        let leftFacingFood = PixelCatSpriteLayout.foodColumn(2, facingRight: false)
        let rightFacingNose = PixelCatSpriteLayout.catColumn(1, facingRight: true)
        let rightFacingFood = PixelCatSpriteLayout.foodColumn(2, facingRight: true)

        #expect(abs(leftFacingNose - leftFacingFood) == 1)
        #expect(abs(rightFacingNose - rightFacingFood) == 1)
    }
}
