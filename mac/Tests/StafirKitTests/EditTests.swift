import XCTest
@testable import StafirKit

final class EditTests: XCTestCase {
    func testAdjustmentsAndFilters() {
        let a = Adjustments(contrast: 0.8, mono: 0.7) + Adjustments(contrast: 0.5, mono: 0.6)
        XCTAssertEqual(a.contrast, 1); XCTAssertEqual(a.mono, 1)
        XCTAssertEqual(PhotoFilter.vivid.adjustments.scaled(0.5).saturation, 0.15, accuracy: 1e-9)
        var e = PhotoEdit()
        XCTAssertFalse(e.isEdited)
        e.filter = .drama; e.filterStrength = 0.5; e.adjust.contrast = 0.1
        XCTAssertEqual(e.total.contrast, 0.3, accuracy: 1e-9)
        XCTAssertTrue(e.isEdited)
        XCTAssertEqual(Adjustments.Slider.allCases.count, 12)
        var adj = Adjustments(); adj[keyPath: Adjustments.Slider.warmth.keyPath] = 0.4
        XCTAssertEqual(adj.warmth, 0.4)
    }

    func testGeometry() {
        var e = PhotoEdit()
        e.crop = NRect(0.1, 0.1, 0.6, 0.9)
        XCTAssertTrue(e.outputSize(width: 4000, height: 3000) == (2000, 2400))
        e.rotateRight()
        XCTAssertEqual(e.rotation, 90); XCTAssertTrue(e.crop.isFull)
        XCTAssertTrue(e.outputSize(width: 4000, height: 3000) == (3000, 4000))
        e.rotateLeft(); e.rotateLeft()
        XCTAssertEqual(e.rotation, 270)
        let sq = CropMath.centered(aspect: 1, imageWidth: 4000, imageHeight: 3000)
        XCTAssertEqual(sq.width * 4000, 3000, accuracy: 0.5); XCTAssertEqual(sq.height, 1)
        let r = CropMath.resize(NRect(), corner: 2, -0.5, -0.2)
        XCTAssertEqual(r, NRect(0, 0, 0.5, 0.8))
        let locked = CropMath.resize(NRect(0, 0, 0.5, 0.5), corner: 2, 0.4, 0.1, aspect: 1)
        XCTAssertEqual(locked.width, locked.height, accuracy: 1e-9)
        XCTAssertEqual(CropMath.move(NRect(0, 0, 0.5, 0.5), 0.8, -0.3), NRect(0.5, 0, 1, 0.5))
    }

    func testVideoEdit() {
        var v = VideoEdit(duration: 60)
        XCTAssertFalse(v.isEdited)
        v.start = 5; v.end = 55
        v.cut(10, 20); v.cut(18, 25); v.cut(40, 41)
        XCTAssertEqual(v.cuts, [VideoCut(10, 25), VideoCut(40, 41)])
        XCTAssertEqual(v.segments.map { [$0.0, $0.1] }, [[5, 10], [25, 40], [41, 55]])
        XCTAssertEqual(v.finalDuration, 34, accuracy: 1e-9)
        v.speed = 2; v.appended = [10]
        XCTAssertEqual(v.finalDuration, 22, accuracy: 1e-9)
        v.rotateRight(); v.rotateRight(); v.rotateRight(); v.rotateRight()
        XCTAssertEqual(v.rotation, 0)
        XCTAssertEqual(formatDuration(75), "1:15"); XCTAssertEqual(formatDuration(3725), "1:02:05")
    }

    func testCopyNames() {
        let saved = Lang.current; defer { Lang.current = saved }
        Lang.current = .it
        var existing: Set<String> = ["IMG_1.jpg"]
        let n1 = EditNaming.copyName(for: "IMG_1.HEIC", ext: "jpg") { existing.contains($0) }
        XCTAssertEqual(n1, "IMG_1 modificata.jpg")
        existing.insert(n1)
        XCTAssertEqual(EditNaming.copyName(for: "IMG_1 modificata.jpg", ext: "jpg") { existing.contains($0) }, "IMG_1 modificata 2.jpg")
        Lang.current = .en
        XCTAssertEqual(EditNaming.copyName(for: "IMG_1.HEIC", ext: "heic") { _ in false }, "IMG_1 edited.heic")
    }
}
