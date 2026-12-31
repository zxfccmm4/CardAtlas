import CoreMotion
import simd
import XCTest
@testable import CardAtlas

final class MotionTiltTests: XCTestCase {
    private func settle(
        _ processor: inout MotionTiltProcessor,
        attitude: simd_quatd,
        orientation: TiltInterfaceOrientation = .portrait,
        startTimestamp: TimeInterval = 1.0,
        steps: Int = 60,
        stepDT: TimeInterval = 1.0 / 60.0
    ) -> CGSize {
        var result: CGSize = .zero
        for i in 0..<steps {
            result = processor.process(
                attitude: attitude,
                timestamp: startTimestamp + Double(i) * stepDT,
                orientation: orientation
            )
        }
        return result
    }

    private func deg(_ degrees: Double) -> Double {
        degrees * .pi / 180.0
    }

    private func rotX(_ degrees: Double) -> simd_quatd {
        simd_quatd(angle: deg(degrees), axis: SIMD3<Double>(1, 0, 0))
    }

    private func rotY(_ degrees: Double) -> simd_quatd {
        simd_quatd(angle: deg(degrees), axis: SIMD3<Double>(0, 1, 0))
    }

    func testInitialSampleEstablishesZeroBaselineAtAnyPosture() {
        var processor = MotionTiltProcessor()
        // Phone held upright tilted back 75° from flat.
        let upright = rotX(75)
        let first = processor.process(attitude: upright, timestamp: 10.0, orientation: .portrait)
        XCTAssertEqual(first, .zero)
    }

    func testYawLeftAndRightWhenHeldUpright() {
        var processor = MotionTiltProcessor()
        let base = rotX(75)
        _ = processor.process(attitude: base, timestamp: 0.0, orientation: .portrait)

        // Turning phone right around vertical world axis is local +Y rotation.
        let right = settle(&processor, attitude: base * rotY(22), startTimestamp: 0.02)
        XCTAssertGreaterThan(right.width, 0.95)
        XCTAssertEqual(Double(right.height), 0.0, accuracy: 0.02)

        let left = settle(&processor, attitude: base * rotY(-22), startTimestamp: 2.0)
        XCTAssertLessThan(left.width, -0.95)
        XCTAssertEqual(Double(left.height), 0.0, accuracy: 0.02)
    }

    func testPitchUpAndDownWhenHeldVerticallyIsSymmetricAndOpposite() {
        var processor = MotionTiltProcessor()
        // Pure vertical (90°): old gravity.y math collapsed and moved the same direction both ways.
        let vertical = rotX(90)
        _ = processor.process(attitude: vertical, timestamp: 0.0, orientation: .portrait)

        let tiltForward = settle(&processor, attitude: vertical * rotX(18), startTimestamp: 0.02)
        XCTAssertGreaterThan(tiltForward.height, 0.95)
        XCTAssertEqual(Double(tiltForward.width), 0.0, accuracy: 0.02)

        let tiltBack = settle(&processor, attitude: vertical * rotX(-18), startTimestamp: 2.0)
        XCTAssertLessThan(tiltBack.height, -0.95)
        XCTAssertEqual(Double(tiltBack.width), 0.0, accuracy: 0.02)
    }

    func testInterfaceOrientationMappings() {
        let base = rotX(60)

        // Portrait upside down: signs invert.
        var upsideDown = MotionTiltProcessor()
        _ = upsideDown.process(attitude: base, timestamp: 0.0, orientation: .portraitUpsideDown)
        let udRight = settle(&upsideDown, attitude: base * rotY(-22), orientation: .portraitUpsideDown, startTimestamp: 0.02)
        XCTAssertGreaterThan(udRight.width, 0.95)

        // LandscapeLeft (top edge on the right): screen right is +Y_dev, screen up is -X_dev.
        var landLeft = MotionTiltProcessor()
        _ = landLeft.process(attitude: base, timestamp: 0.0, orientation: .landscapeLeft)
        let llRight = settle(&landLeft, attitude: base * rotX(-22), orientation: .landscapeLeft, startTimestamp: 0.02)
        XCTAssertGreaterThan(llRight.width, 0.95)
        XCTAssertEqual(Double(llRight.height), 0.0, accuracy: 0.02)
        let llDown = settle(&landLeft, attitude: base * rotY(18), orientation: .landscapeLeft, startTimestamp: 2.0)
        XCTAssertGreaterThan(llDown.height, 0.95)
        XCTAssertEqual(Double(llDown.width), 0.0, accuracy: 0.02)

        // LandscapeRight (top edge on the left): screen right is -Y_dev, screen up is +X_dev.
        var landRight = MotionTiltProcessor()
        _ = landRight.process(attitude: base, timestamp: 0.0, orientation: .landscapeRight)
        let lrRight = settle(&landRight, attitude: base * rotX(22), orientation: .landscapeRight, startTimestamp: 0.02)
        XCTAssertGreaterThan(lrRight.width, 0.95)
        XCTAssertEqual(Double(lrRight.height), 0.0, accuracy: 0.02)
        let lrDown = settle(&landRight, attitude: base * rotY(-18), orientation: .landscapeRight, startTimestamp: 2.0)
        XCTAssertGreaterThan(lrDown.height, 0.95)
        XCTAssertEqual(Double(lrDown.width), 0.0, accuracy: 0.02)
    }

    func testFollowPastMaxSlidesReferenceSoCardNeverGetsStuck() {
        var processor = MotionTiltProcessor()
        let base = rotX(70)
        _ = processor.process(attitude: base, timestamp: 0.0, orientation: .portrait)

        // Turn way past the 22° comfort window (e.g., sitting up / turning 45° right).
        let clamped = settle(&processor, attitude: base * rotY(45), startTimestamp: 0.02)
        XCTAssertEqual(Double(clamped.width), 1.0, accuracy: 0.02)

        // Turning back just 11° (still 34° from original posture) immediately swings halfway back.
        let recovered = settle(&processor, attitude: base * rotY(34), startTimestamp: 2.0)
        XCTAssertEqual(Double(recovered.width), 0.5, accuracy: 0.06)
    }

    func testDeadZoneSuppressesMicroTremor() {
        var processor = MotionTiltProcessor()
        let base = rotX(65)
        _ = processor.process(attitude: base, timestamp: 0.0, orientation: .portrait)

        // 0.4° tremor is below 0.03 * 22° ≈ 0.66° dead-zone.
        let jitter = settle(&processor, attitude: base * rotY(0.4), startTimestamp: 0.02, steps: 20)
        XCTAssertEqual(jitter, .zero)
    }

    func testOrientationChangeResetsBaseline() {
        var processor = MotionTiltProcessor()
        let base = rotX(65)
        _ = processor.process(attitude: base, timestamp: 0.0, orientation: .portrait)
        let tilted = settle(&processor, attitude: base * rotY(22), startTimestamp: 0.02)
        XCTAssertGreaterThan(tilted.width, 0.9)

        let afterRotate = processor.process(attitude: base * rotY(22), timestamp: 2.0, orientation: .landscapeLeft)
        XCTAssertEqual(afterRotate, .zero)
    }

    func testInvalidQuaternionIsIgnoredSafely() {
        var processor = MotionTiltProcessor()
        let base = rotX(65)
        _ = processor.process(attitude: base, timestamp: 0.0, orientation: .portrait)
        let valid = settle(&processor, attitude: base * rotY(15), startTimestamp: 0.02, steps: 20)

        let bad = CMQuaternion(x: .nan, y: 0, z: 0, w: 0)
        let afterBad = processor.process(attitude: bad, timestamp: 1.0, orientation: .portrait)
        XCTAssertEqual(afterBad, valid)
        let zero = CMQuaternion(x: 0, y: 0, z: 0, w: 0)
        let afterZero = processor.process(attitude: zero, timestamp: 1.02, orientation: .portrait)
        XCTAssertEqual(afterZero, valid)
    }

    func testCustomConfigAdjustsSensitivityAndDamping() {
        let base = rotX(70)

        var sensitive = MotionTiltProcessor(
            config: MotionTiltConfig(
                horizontalAngle: 12,
                verticalAngle: 10,
                timeConstantMs: 25,
                maxTiltY: 15,
                maxTiltX: 12
            )
        )
        _ = sensitive.process(attitude: base, timestamp: 0.0, orientation: .portrait)
        let fullAt12 = settle(&sensitive, attitude: base * rotY(12), startTimestamp: 0.02)
        XCTAssertGreaterThan(fullAt12.width, 0.95)

        var fast = MotionTiltProcessor(
            config: MotionTiltConfig(horizontalAngle: 22, verticalAngle: 18, timeConstantMs: 25, maxTiltY: 11, maxTiltX: 9)
        )
        var slow = MotionTiltProcessor(
            config: MotionTiltConfig(horizontalAngle: 22, verticalAngle: 18, timeConstantMs: 160, maxTiltY: 11, maxTiltX: 9)
        )
        _ = fast.process(attitude: base, timestamp: 0.0, orientation: .portrait)
        _ = slow.process(attitude: base, timestamp: 0.0, orientation: .portrait)
        let fastStep = fast.process(attitude: base * rotY(22), timestamp: 0.05, orientation: .portrait)
        let slowStep = slow.process(attitude: base * rotY(22), timestamp: 0.05, orientation: .portrait)
        XCTAssertGreaterThan(fastStep.width, slowStep.width)
    }

    func testConfigClampsOutOfRangeAndInvalidValues() {
        let clamped = MotionTiltConfig(
            horizontalAngle: 999,
            verticalAngle: 1,
            timeConstantMs: .nan,
            maxTiltY: 50,
            maxTiltX: -5
        ).clamped
        XCTAssertEqual(clamped.horizontalAngle, MotionTiltConfig.horizontalAngleRange.upperBound)
        XCTAssertEqual(clamped.verticalAngle, MotionTiltConfig.verticalAngleRange.lowerBound)
        XCTAssertEqual(clamped.timeConstantMs, MotionTiltConfig.default.timeConstantMs)
        XCTAssertEqual(clamped.maxTiltY, MotionTiltConfig.maxTiltRange.upperBound)
        XCTAssertEqual(clamped.maxTiltX, MotionTiltConfig.maxTiltRange.lowerBound)
        XCTAssertFalse(clamped.isDefault)
        XCTAssertTrue(MotionTiltConfig.default.isDefault)
    }
}
