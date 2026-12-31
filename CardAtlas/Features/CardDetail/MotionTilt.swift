import CoreMotion
import Foundation
import Observation
import UIKit
import simd

/// Screen orientation used to project device-frame gyroscope rotation onto screen X/Y axes.
enum TiltInterfaceOrientation: Equatable, Sendable {
    case portrait
    case portraitUpsideDown
    /// Device rotated clockwise 90° (Dynamic Island / top edge on the right).
    case landscapeLeft
    /// Device rotated counter-clockwise 90° (Dynamic Island / top edge on the left).
    case landscapeRight

    init(_ orientation: UIInterfaceOrientation) {
        switch orientation {
        case .portraitUpsideDown: self = .portraitUpsideDown
        case .landscapeLeft: self = .landscapeLeft
        case .landscapeRight: self = .landscapeRight
        default: self = .portrait
        }
    }

    /// Maps device-frame rotation vector `(rotX, rotY)` into screen-aligned `(pitchAroundRight, yawAroundUp)`.
    func deviceToScreen(rx: Double, ry: Double) -> (screenX: Double, screenY: Double) {
        switch self {
        case .portrait: (rx, ry)
        case .portraitUpsideDown: (-rx, -ry)
        case .landscapeLeft: (ry, -rx)
        case .landscapeRight: (-ry, rx)
        }
    }

    /// Inverse mapping from screen-aligned excess angles back into device-frame `(rotX, rotY)`.
    func screenToDevice(screenX: Double, screenY: Double) -> (rx: Double, ry: Double) {
        switch self {
        case .portrait: (screenX, screenY)
        case .portraitUpsideDown: (-screenX, -screenY)
        case .landscapeLeft: (-screenY, screenX)
        case .landscapeRight: (screenY, -screenX)
        }
    }
}

/// User-tunable gyroscope sensitivity, damping, and 3D card swing parameters.
struct MotionTiltConfig: Equatable, Sendable {
    enum Keys {
        static let horizontalAngle = "tiltHorizontalAngle"
        static let verticalAngle = "tiltVerticalAngle"
        static let timeConstantMs = "tiltTimeConstantMs"
        static let maxTiltY = "tiltMaxAngleY"
        static let maxTiltX = "tiltMaxAngleX"
    }

    static let horizontalAngleRange: ClosedRange<Double> = 8...45
    static let verticalAngleRange: ClosedRange<Double> = 8...45
    static let timeConstantMsRange: ClosedRange<Double> = 20...180
    static let maxTiltRange: ClosedRange<Double> = 3...20

    static let `default` = MotionTiltConfig(
        horizontalAngle: 22,
        verticalAngle: 18,
        timeConstantMs: 65,
        maxTiltY: 11,
        maxTiltX: 9
    )

    var horizontalAngle: Double
    var verticalAngle: Double
    var timeConstantMs: Double
    var maxTiltY: Double
    var maxTiltX: Double

    var horizontalAngleRadians: Double { clamped.horizontalAngle * .pi / 180.0 }
    var verticalAngleRadians: Double { clamped.verticalAngle * .pi / 180.0 }
    var timeConstantSeconds: Double { clamped.timeConstantMs / 1000.0 }

    var clamped: MotionTiltConfig {
        MotionTiltConfig(
            horizontalAngle: Self.clamp(horizontalAngle, to: Self.horizontalAngleRange, fallback: Self.default.horizontalAngle),
            verticalAngle: Self.clamp(verticalAngle, to: Self.verticalAngleRange, fallback: Self.default.verticalAngle),
            timeConstantMs: Self.clamp(timeConstantMs, to: Self.timeConstantMsRange, fallback: Self.default.timeConstantMs),
            maxTiltY: Self.clamp(maxTiltY, to: Self.maxTiltRange, fallback: Self.default.maxTiltY),
            maxTiltX: Self.clamp(maxTiltX, to: Self.maxTiltRange, fallback: Self.default.maxTiltX)
        )
    }

    var isDefault: Bool {
        let c = clamped
        let d = Self.default
        return abs(c.horizontalAngle - d.horizontalAngle) < 0.01
            && abs(c.verticalAngle - d.verticalAngle) < 0.01
            && abs(c.timeConstantMs - d.timeConstantMs) < 0.01
            && abs(c.maxTiltY - d.maxTiltY) < 0.01
            && abs(c.maxTiltX - d.maxTiltX) < 0.01
    }

    static func current(from defaults: UserDefaults = .standard) -> MotionTiltConfig {
        func read(_ key: String, fallback: Double) -> Double {
            defaults.object(forKey: key) as? Double ?? fallback
        }
        return MotionTiltConfig(
            horizontalAngle: read(Keys.horizontalAngle, fallback: Self.default.horizontalAngle),
            verticalAngle: read(Keys.verticalAngle, fallback: Self.default.verticalAngle),
            timeConstantMs: read(Keys.timeConstantMs, fallback: Self.default.timeConstantMs),
            maxTiltY: read(Keys.maxTiltY, fallback: Self.default.maxTiltY),
            maxTiltX: read(Keys.maxTiltX, fallback: Self.default.maxTiltX)
        ).clamped
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>, fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

/// Pure quaternion-based gyroscope tilt processor:
/// - Tracks relative 3D rotation (`q_ref^-1 * q_curr`) in the device's own screen frame so both
///   yaw/roll left-right and pitch up-down work identically at any holding posture (upright, tilted, or flat).
/// - Slides the reference attitude when rotating past the max tilt window so changing posture never pins the card.
/// - Applies a C0 dead-zone and frame-rate-independent exponential smoothing.
struct MotionTiltProcessor: Sendable {
    /// Normalized dead-zone (~0.6°) that suppresses idle hand tremor without a jump on exit.
    static let deadZone: Double = 0.03

    var config: MotionTiltConfig = .default {
        didSet { config = config.clamped }
    }
    private(set) var orientation: TiltInterfaceOrientation = .portrait
    private(set) var filtered: CGSize = .zero
    private var reference: simd_quatd?
    private var lastTimestamp: TimeInterval?

    init(config: MotionTiltConfig = .default) {
        self.config = config.clamped
    }

    mutating func reset(orientation: TiltInterfaceOrientation = .portrait) {
        self.orientation = orientation
        reference = nil
        lastTimestamp = nil
        filtered = .zero
    }

    mutating func process(
        attitude: CMQuaternion,
        timestamp: TimeInterval,
        orientation: TiltInterfaceOrientation
    ) -> CGSize {
        guard let current = Self.normalizedQuaternion(attitude) else {
            return filtered
        }
        return process(attitude: current, timestamp: timestamp, orientation: orientation)
    }

    mutating func process(
        attitude currentInput: simd_quatd,
        timestamp: TimeInterval,
        orientation newOrientation: TiltInterfaceOrientation
    ) -> CGSize {
        guard let current = Self.normalizedQuaternion(currentInput) else {
            return filtered
        }

        if newOrientation != orientation {
            reset(orientation: newOrientation)
        }

        guard let ref = reference else {
            reference = current
            lastTimestamp = timestamp
            filtered = .zero
            return .zero
        }

        let maxH = config.horizontalAngleRadians
        let maxV = config.verticalAngleRadians
        let tau = config.timeConstantSeconds

        // Core Motion's attitude maps device -> reference; q_ref^-1 * q_curr gives the delta in the reference device frame.
        var delta = simd_normalize(ref.inverse * current)
        if delta.real < 0 {
            delta = simd_quatd(vector: -delta.vector)
        }

        let imag = delta.imag
        let sinHalf = simd_length(imag)
        let angle = 2.0 * atan2(sinHalf, delta.real)
        let rotVec = sinHalf > 1e-8 ? (imag / sinHalf) * angle : SIMD3<Double>.zero

        var (screenRotX, screenRotY) = orientation.deviceToScreen(rx: rotVec.x, ry: rotVec.y)

        // Slide reference attitude when turning beyond the comfort window so the card never gets stuck at ±1.
        let excessScreenX = Self.excess(of: screenRotX, limit: maxV)
        let excessScreenY = Self.excess(of: screenRotY, limit: maxH)
        if excessScreenX != 0 || excessScreenY != 0 {
            let (exDevX, exDevY) = orientation.screenToDevice(screenX: excessScreenX, screenY: excessScreenY)
            let exVec = SIMD3<Double>(exDevX, exDevY, 0)
            let exAngle = simd_length(exVec)
            if exAngle > 1e-8 {
                let shift = simd_quatd(angle: exAngle, axis: exVec / exAngle)
                reference = simd_normalize(ref * shift)
            }
            screenRotX -= excessScreenX
            screenRotY -= excessScreenY
        }

        let rawX = Self.applyDeadZone(clampTilt(CGFloat(screenRotY / maxH)))
        let rawY = Self.applyDeadZone(clampTilt(CGFloat(screenRotX / maxV)))

        let dt: TimeInterval
        if let lastTimestamp {
            let rawDT = timestamp - lastTimestamp
            dt = rawDT.isFinite ? min(max(rawDT, 1.0 / 120.0), 0.1) : 1.0 / 60.0
        } else {
            dt = 1.0 / 60.0
        }
        lastTimestamp = timestamp

        let alpha = CGFloat(1.0 - exp(-dt / tau))
        filtered = CGSize(
            width: filtered.width + (rawX - filtered.width) * alpha,
            height: filtered.height + (rawY - filtered.height) * alpha
        )
        return filtered
    }

    private static func normalizedQuaternion(_ q: CMQuaternion) -> simd_quatd? {
        normalizedQuaternion(simd_quatd(ix: q.x, iy: q.y, iz: q.z, r: q.w))
    }

    private static func normalizedQuaternion(_ q: simd_quatd) -> simd_quatd? {
        let len = simd_length(q.vector)
        guard len.isFinite, len > 1e-6 else { return nil }
        let normalized = simd_quatd(vector: q.vector / len)
        guard normalized.vector.x.isFinite,
              normalized.vector.y.isFinite,
              normalized.vector.z.isFinite,
              normalized.vector.w.isFinite
        else { return nil }
        return normalized
    }

    private static func excess(of value: Double, limit: Double) -> Double {
        if value > limit { return value - limit }
        if value < -limit { return value + limit }
        return 0
    }

    private static func applyDeadZone(_ value: CGFloat) -> CGFloat {
        let d = CGFloat(deadZone)
        let mag = abs(value)
        guard mag > d else { return 0 }
        let scaled = (mag - d) / (1.0 - d)
        return value >= 0 ? scaled : -scaled
    }
}

/// Device gyroscope/attitude provider for card 3D swing and optical light effects (60 Hz).
/// Uses Core Motion's fused `.xArbitraryZVertical` attitude relative to the posture captured on start.
@MainActor
@Observable
final class MotionTilt {
    var tilt: CGSize = .zero
    var config: MotionTiltConfig = .current() {
        didSet { processor.config = config }
    }

    private let manager = CMMotionManager()
    private var processor = MotionTiltProcessor(config: .current())
    private var running = false

    func start() {
        guard !running, manager.isDeviceMotionAvailable else { return }
        running = true
        processor.config = config
        processor.reset(orientation: Self.currentInterfaceOrientation())
        tilt = .zero
        manager.deviceMotionUpdateInterval = 1.0 / 60.0
        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            MainActor.assumeIsolated {
                self?.handle(motion)
            }
        }
    }

    func stop() {
        guard running else { return }
        manager.stopDeviceMotionUpdates()
        running = false
        processor.reset(orientation: Self.currentInterfaceOrientation())
        tilt = .zero
    }

    private func handle(_ motion: CMDeviceMotion) {
        let orientation = Self.currentInterfaceOrientation()
        tilt = processor.process(
            attitude: motion.attitude.quaternion,
            timestamp: motion.timestamp,
            orientation: orientation
        )
    }

    private static func currentInterfaceOrientation() -> TiltInterfaceOrientation {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first
        guard let scene else { return .portrait }
        if #available(iOS 26.0, *) {
            return TiltInterfaceOrientation(scene.effectiveGeometry.interfaceOrientation)
        } else {
            return TiltInterfaceOrientation(scene.interfaceOrientation)
        }
    }
}
