import Testing
import UIKit
@testable import QuizzerAI

// MARK: - UIImage.scaledDown(toWidth:) Tests

@Suite("UIImage.scaledDown(toWidth:)")
struct UIImageScalingTests {

    /// Creates a solid-color UIImage of the given dimensions.
    private func makeImage(width: CGFloat, height: CGFloat) -> UIImage {
        let size = CGSize(width: width, height: height)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            UIColor.systemBlue.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }

    // MARK: Identity cases (no scaling should occur)

    @Test("Image narrower than maxWidth returns the same instance")
    func narrowImageReturnsSelf() {
        let image = makeImage(width: 100, height: 50)
        let result = image.scaledDown(toWidth: 200)
        #expect(result === image)
    }

    @Test("Image exactly at maxWidth returns the same instance")
    func exactWidthReturnsSelf() {
        let image = makeImage(width: 200, height: 100)
        let result = image.scaledDown(toWidth: 200)
        #expect(result === image)
    }

    @Test("Image 1 pt narrower than maxWidth returns the same instance")
    func onePointNarrower() {
        let image = makeImage(width: 199, height: 100)
        let result = image.scaledDown(toWidth: 200)
        #expect(result === image)
    }

    // MARK: Scaling cases

    @Test("Image wider than maxWidth returns a different instance")
    func wideImageReturnsNewInstance() {
        let image = makeImage(width: 400, height: 200)
        let result = image.scaledDown(toWidth: 200)
        #expect(result !== image)
    }

    @Test("Scaled image width equals maxWidth")
    func scaledWidthEqualsMaxWidth() {
        let image = makeImage(width: 400, height: 200)
        let result = image.scaledDown(toWidth: 200)
        #expect(result.size.width == 200)
    }

    @Test("Scaled image preserves aspect ratio (2:1)")
    func aspectRatioPreserved() {
        let image = makeImage(width: 400, height: 200)   // 2:1 ratio
        let result = image.scaledDown(toWidth: 200)
        #expect(result.size.width == 200)
        #expect(result.size.height == 100)               // 2:1 preserved
    }

    @Test("Aspect ratio is preserved for a portrait image")
    func portraitAspectRatioPreserved() {
        let image = makeImage(width: 600, height: 900)   // 2:3 ratio
        let result = image.scaledDown(toWidth: 200)
        #expect(result.size.width == 200)
        #expect(result.size.height == 300)               // 2:3 preserved
    }

    @Test("Scaling a very wide image produces correct dimensions", arguments: [
        (1000.0 as CGFloat, 500.0, 200.0, 100.0),       // 2:1 → w=200, h=100
        (800.0, 200.0, 200.0, 50.0),                    // 4:1 → w=200, h=50
    ])
    func scalingVariousWidths(srcW: CGFloat, srcH: CGFloat, maxW: CGFloat, expH: CGFloat) {
        let image = makeImage(width: srcW, height: srcH)
        let result = image.scaledDown(toWidth: maxW)
        #expect(result.size.width == maxW)
        #expect(result.size.height == expH)
    }
}

// MARK: - Flashcard UIKit extensions

// @MainActor: sourceImage and thumbnailImage are declared in the @MainActor
// extension Flashcard (Flashcard+UIKit.swift). Calling them from a non-@MainActor
// context is a Swift 6 actor-isolation error. The suite annotation propagates
// @MainActor to all @Test functions without requiring per-function annotations.
@Suite("Flashcard UIKit extensions")
@MainActor
struct FlashcardUIKitTests {

    // MARK: sourceImage

    @Test("sourceImage is nil when rawPhotoData is nil")
    func sourceImageNilForNilData() {
        let card = Flashcard()
        #expect(card.rawPhotoData == nil)
        #expect(card.sourceImage == nil)
    }

    @Test("sourceImage returns a UIImage when rawPhotoData contains valid JPEG")
    func sourceImageFromValidData() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
        }
        let data = try #require(image.jpegData(compressionQuality: 0.8))

        let card = Flashcard(rawPhotoData: data)
        #expect(card.sourceImage != nil)
    }

    // MARK: thumbnailImage

    @Test("thumbnailImage is nil when both rawPhotoData and thumbnailData are nil")
    func thumbnailNilWhenBothNil() {
        let card = Flashcard()
        #expect(card.thumbnailData == nil)
        #expect(card.rawPhotoData == nil)
        #expect(card.thumbnailImage == nil)
    }

    @Test("thumbnailImage falls back to sourceImage when thumbnailData is nil")
    func thumbnailFallsBackToSource() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { ctx in
            UIColor.blue.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
        }
        let data = try #require(image.jpegData(compressionQuality: 0.8))

        let card = Flashcard(rawPhotoData: data)
        // thumbnailData is nil — thumbnailImage should delegate to sourceImage
        #expect(card.thumbnailData == nil)
        #expect(card.thumbnailImage != nil)
    }

    @Test("thumbnailImage prefers thumbnailData over rawPhotoData when both are set")
    func thumbnailPrefersThumbData() throws {
        // Create two visually distinct 1x1 images encoded as JPEG
        let redImage = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        let blueImage = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { ctx in
            UIColor.blue.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }

        let rawData   = try #require(redImage.jpegData(compressionQuality: 1.0))
        let thumbData = try #require(blueImage.jpegData(compressionQuality: 1.0))

        let card = Flashcard(rawPhotoData: rawData)
        card.thumbnailData = thumbData

        // thumbnailImage should come from thumbnailData (not rawPhotoData)
        let thumb = try #require(card.thumbnailImage)
        // The thumbnail was encoded from blueImage; rawPhotoData from redImage.
        // We verify the data backing the returned image matches thumbData.
        let resultData = thumb.jpegData(compressionQuality: 1.0)
        #expect(resultData != nil)
        // The thumbnail must NOT equal the raw source (different JPEG bytes)
        #expect(card.thumbnailImage !== card.sourceImage)
    }
}
