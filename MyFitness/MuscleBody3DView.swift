import SceneKit
import SwiftUI
import UIKit
import simd

/// The muscle map in 3D: drag sideways to turn, pinch to zoom, tap a muscle. SceneKit, because the
/// body is coloured per vertex (each vertex knows its muscle), which SceneKit takes as a plain
/// geometry source.
struct MuscleBody3DView: UIViewRepresentable {
    enum Side: String, CaseIterable, Identifiable {
        case front = "Front", side = "Side", back = "Back"
        var id: String { rawValue }
        var angle: Float {
            switch self {
            case .front: 0
            case .side: -.pi / 2
            case .back: .pi
            }
        }
    }

    let mesh: Body3DMesh
    var shape: BodyShape
    var levels: [MuscleID: Int]
    var helpers: Set<MuscleID> = []
    var selected: MuscleID?
    /// Set to turn the body to a side; the view clears nothing, so set it again to turn again.
    var side: Side?
    var sideRequest = 0
    var onPick: (MuscleID?) -> Void = { _ in }
    /// Called when a drag turns the body, so a chosen side no longer shows as chosen.
    var onDrag: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(mesh: mesh) }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 60
        view.rendersContinuously = false
        view.scene = context.coordinator.scene
        view.pointOfView = context.coordinator.cameraNode
        context.coordinator.view = view
        context.coordinator.onPick = onPick
        context.coordinator.onDrag = onDrag
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinch(_:))))
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:))))
        view.isAccessibilityElement = true
        view.accessibilityTraits = .image
        context.coordinator.update(shape: shape, levels: levels, helpers: helpers, selected: selected)
        context.coordinator.body.eulerAngles.y = Body3DMesh.opening(levels: levels) == .back ? .pi : -0.45
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        let c = context.coordinator
        c.onPick = onPick
        c.onDrag = onDrag
        c.update(shape: shape, levels: levels, helpers: helpers, selected: selected)
        if let side, sideRequest != c.sideRequest {
            c.sideRequest = sideRequest
            c.turn(to: side.angle)
        }
        view.accessibilityLabel = "3D " + BodyMapView.accessibilityText(facing: .front, levels: levels)
            .replacingOccurrences(of: "Body, front", with: "body")
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let mesh: Body3DMesh
        let scene = SCNScene()
        let body = SCNNode()
        let cameraNode = SCNNode()
        weak var view: SCNView?
        var onPick: (MuscleID?) -> Void = { _ in }
        var onDrag: () -> Void = {}
        var sideRequest = 0
        private let material = SCNMaterial()
        private var shape: BodyShape?
        private var vertexSource: SCNGeometrySource?
        private var normalSource: SCNGeometrySource?
        private var element: SCNGeometryElement?
        private var colourKey: String?
        private var startAngle: Float = 0
        private var startFov: CGFloat = 0

        init(mesh: Body3DMesh) {
            self.mesh = mesh
            super.init()
            material.lightingModel = .physicallyBased
            material.diffuse.contents = UIColor.white
            material.roughness.contents = 0.62
            material.metalness.contents = 0.0
            // A soft glow on the lime: emission follows how lime (green over blue) the colour is.
            material.shaderModifiers = [.surface: """
                float lime = clamp((_surface.diffuse.g - _surface.diffuse.b) * 1.6, 0.0, 1.0);
                _surface.emission = float4(_surface.diffuse.rgb * lime * 0.22, 1.0);
                """]
            let indexData = mesh.indices.withUnsafeBufferPointer { Data(buffer: $0) }
            element = SCNGeometryElement(data: indexData, primitiveType: .triangles,
                                         primitiveCount: mesh.triangleCount, bytesPerIndex: 2)
            scene.rootNode.addChildNode(body)
            let camera = SCNCamera()
            camera.fieldOfView = 24
            camera.zNear = 0.1
            camera.zFar = 20
            camera.wantsHDR = false
            cameraNode.camera = camera
            cameraNode.position = SCNVector3(0, 0.92, 4.3)
            cameraNode.look(at: SCNVector3(0, 0.86, 0))
            scene.rootNode.addChildNode(cameraNode)
            addLights()
        }

        private func addLights() {
            func light(_ type: SCNLight.LightType, _ intensity: CGFloat, _ colour: UIColor, at p: SCNVector3?) {
                let l = SCNLight()
                l.type = type
                l.intensity = intensity
                l.color = colour
                let n = SCNNode()
                n.light = l
                if let p {
                    n.position = p
                    n.look(at: SCNVector3(0, 1.0, 0))
                }
                // Lights turn with the camera, not the body, so whatever faces you is lit.
                scene.rootNode.addChildNode(n)
            }
            light(.ambient, 260, UIColor(white: 1, alpha: 1), at: nil)
            light(.directional, 900, UIColor(red: 1, green: 0.98, blue: 0.95, alpha: 1), at: SCNVector3(0.6, 3.2, 3.0))
            light(.directional, 520, UIColor(red: 0.73, green: 0.80, blue: 0.95, alpha: 1), at: SCNVector3(-2.5, 1.8, -2.0))
            light(.directional, 420, UIColor(red: 0.90, green: 0.91, blue: 0.93, alpha: 1), at: SCNVector3(2.5, 1.6, -2.0))
            light(.directional, 160, .white, at: SCNVector3(0.8, 1.2, 4.0))
        }

        func update(shape: BodyShape, levels: [MuscleID: Int], helpers: Set<MuscleID>, selected: MuscleID?) {
            if self.shape != shape || vertexSource == nil {
                self.shape = shape
                let positions = mesh.positions(for: shape)
                vertexSource = Self.source(positions, semantic: .vertex, components: 3)
                normalSource = Self.source(Body3DMesh.normals(positions: positions, indices: mesh.indices),
                                           semantic: .normal, components: 3)
                colourKey = nil
            }
            let key = "\(levels.sorted { $0.key.rawValue < $1.key.rawValue })|\(helpers.map(\.rawValue).sorted())|\(selected?.rawValue ?? "")|\(String(describing: self.shape))"
            guard key != colourKey, let vertexSource, let normalSource, let element else { return }
            colourKey = key
            let colours = mesh.colours(levels: levels, helpers: helpers, highlighted: selected).map(Self.linear)
            let geometry = SCNGeometry(sources: [vertexSource, normalSource, Self.source(colours, semantic: .color, components: 4)],
                                       elements: [element])
            geometry.materials = [material]
            body.geometry = geometry
        }

        /// SceneKit lights in linear space; the colours are written in sRGB.
        private static func linear(_ c: SIMD4<Float>) -> SIMD4<Float> {
            func l(_ x: Float) -> Float { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
            return SIMD4(l(c.x), l(c.y), l(c.z), c.w)
        }

        private static func source<T>(_ values: [T], semantic: SCNGeometrySource.Semantic, components: Int) -> SCNGeometrySource {
            let stride = MemoryLayout<T>.stride
            let data = values.withUnsafeBufferPointer { Data(buffer: $0) }
            return SCNGeometrySource(data: data, semantic: semantic, vectorCount: values.count, usesFloatComponents: true,
                                     componentsPerVector: components, bytesPerComponent: MemoryLayout<Float>.size,
                                     dataOffset: 0, dataStride: stride)
        }

        func turn(to angle: Float) {
            // The shortest way round.
            var target = angle
            let current = body.eulerAngles.y
            while target - current > .pi { target -= 2 * .pi }
            while target - current < -.pi { target += 2 * .pi }
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.45
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            body.eulerAngles.y = target
            SCNTransaction.commit()
        }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            guard let view = g.view else { return }
            if g.state == .began {
                startAngle = body.eulerAngles.y
                onDrag()
            }
            let dx = Float(g.translation(in: view).x / max(1, view.bounds.width))
            body.eulerAngles.y = startAngle + dx * 2 * .pi
        }

        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            guard let camera = cameraNode.camera else { return }
            if g.state == .began { startFov = camera.fieldOfView }
            camera.fieldOfView = min(30, max(10, startFov / max(0.2, g.scale)))
        }

        @objc func tap(_ g: UITapGestureRecognizer) {
            guard let view = view else { return }
            let hit = view.hitTest(g.location(in: view), options: [.searchMode: SCNHitTestSearchMode.closest.rawValue])
                .first { $0.node === body }
            onPick(hit.flatMap { mesh.muscle(atTriangle: $0.faceIndex) })
        }

        /// Sideways drags turn the body; up and down drags are left to the list to scroll.
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer, let v = pan.view else { return true }
            let velocity = pan.velocity(in: v)
            return abs(velocity.x) > abs(velocity.y)
        }
    }
}
