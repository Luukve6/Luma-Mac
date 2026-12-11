//
//  AirPods3D.swift
//  Luma
//
//  A real 3D model of a pair of AirPods, built from SceneKit primitives
//  (Luma's own geometry, no Apple assets): glossy white head and stem,
//  silicone ear tip (Pro), chrome stem end and the dark sensor. The pair
//  turns slowly around its vertical axis, as the iPhone shows AirPods when
//  they connect.
//

import AppKit
import SceneKit
import SwiftUI

enum AirPods3D {
    /// The scene with the pair; `spinning` adds the endless turn.
    static func makeScene(pro: Bool, spinning: Bool = true) -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = NSColor.clear
        scene.lightingEnvironment.contents = environment
        scene.lightingEnvironment.intensity = 1.1

        let pair = SCNNode()
        pair.name = "pair"
        let left = bud(pro: pro)
        left.position = SCNVector3(-0.6, 0, 0)
        left.eulerAngles.y = -0.55
        let right = bud(pro: pro)
        right.scale = SCNVector3(-1, 1, 1)          // mirror image
        right.position = SCNVector3(0.6, 0, 0)
        right.eulerAngles.y = 0.55
        pair.addChildNode(left)
        pair.addChildNode(right)
        pair.eulerAngles.x = 0.12                   // seen slightly from above
        scene.rootNode.addChildNode(pair)
        if spinning {
            pair.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 3.2)))
        }

        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.intensity = 750
        key.eulerAngles = SCNVector3(-0.7, 0.5, 0)
        scene.rootNode.addChildNode(key)
        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .ambient
        fill.light?.intensity = 250
        scene.rootNode.addChildNode(fill)

        let camera = SCNNode()
        camera.name = "camera"
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 18
        camera.position = SCNVector3(0, -0.02, 7.6)
        scene.rootNode.addChildNode(camera)
        return scene
    }

    /// One left bud: head at the top, ear tip pointing forward, stem down
    /// to the chrome end.
    private static func bud(pro: Bool) -> SCNNode {
        let node = SCNNode()

        let head = SCNNode(geometry: SCNSphere(radius: 0.4))
        head.geometry?.firstMaterial = gloss
        head.scale = SCNVector3(0.95, 0.88, 1.08)
        head.position = SCNVector3(0, 0.56, 0)
        node.addChildNode(head)

        if pro {
            let tip = SCNNode(geometry: SCNCapsule(capRadius: 0.23, height: 0.5))
            tip.geometry?.firstMaterial = silicone
            tip.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)
            let holder = SCNNode()
            holder.eulerAngles.y = 0.2
            holder.position = SCNVector3(0.06, 0.5, 0.2)
            tip.position = SCNVector3(0, 0, 0.2)
            holder.addChildNode(tip)
            let mesh = SCNNode(geometry: SCNCylinder(radius: 0.085, height: 0.02))
            mesh.geometry?.firstMaterial = dark
            mesh.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)
            mesh.position = SCNVector3(0, 0, 0.455)
            holder.addChildNode(mesh)
            node.addChildNode(holder)
        } else {
            let speaker = SCNNode(geometry: SCNSphere(radius: 0.22))
            speaker.geometry?.firstMaterial = gloss
            speaker.position = SCNVector3(0.1, 0.52, 0.3)
            node.addChildNode(speaker)
        }

        // Sensor on the outer side of the head.
        let sensor = SCNNode(geometry: SCNCapsule(capRadius: 0.05, height: 0.2))
        sensor.geometry?.firstMaterial = dark
        sensor.eulerAngles = SCNVector3(0, 0.6, CGFloat.pi / 2)
        sensor.position = SCNVector3(-0.2, 0.74, -0.26)
        node.addChildNode(sensor)

        let stemLength: CGFloat = pro ? 1.08 : 1.35
        let stem = SCNNode(geometry: SCNCapsule(capRadius: 0.14, height: stemLength))
        stem.geometry?.firstMaterial = gloss
        stem.scale = SCNVector3(1, 1, 0.85)
        stem.eulerAngles = SCNVector3(0.1, 0, -0.06)
        stem.position = SCNVector3(-0.1, 0.42 - stemLength / 2, -0.08)
        node.addChildNode(stem)

        let end = SCNNode(geometry: SCNCylinder(radius: 0.132, height: 0.08))
        end.geometry?.firstMaterial = chrome
        end.position = SCNVector3(0, -stemLength / 2 + 0.07, 0)
        stem.addChildNode(end)
        return node
    }

    private static func material(white: CGFloat, roughness: CGFloat, metalness: CGFloat = 0) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = NSColor(white: white, alpha: 1)
        m.roughness.contents = roughness
        m.metalness.contents = metalness
        return m
    }
    private static let gloss = material(white: 0.92, roughness: 0.3)
    private static let silicone = material(white: 0.86, roughness: 0.65)
    private static let chrome = material(white: 0.75, roughness: 0.15, metalness: 1)
    private static let dark = material(white: 0.18, roughness: 0.6)

    /// A soft studio: bright top, darker floor, for the reflections.
    private static let environment: NSImage = {
        let size = NSSize(width: 256, height: 128)
        let image = NSImage(size: size)
        image.lockFocus()
        NSGradient(colors: [NSColor(white: 0.15, alpha: 1), NSColor(white: 0.55, alpha: 1), NSColor(white: 1, alpha: 1)],
                   atLocations: [0, 0.55, 1], colorSpace: .deviceRGB)?
            .draw(in: NSRect(origin: .zero, size: size), angle: 90)
        image.unlockFocus()
        return image
    }()

    /// A still frame (snapshots and checks).
    static func render(pro: Bool, angle: Float, size: CGSize) -> NSImage {
        let scene = makeScene(pro: pro, spinning: false)
        scene.rootNode.childNode(withName: "pair", recursively: false)?.eulerAngles.y = CGFloat(angle)
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = scene
        renderer.pointOfView = scene.rootNode.childNode(withName: "camera", recursively: false)
        return renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X)
    }
}

/// The turning pair in the notch: a transparent SceneKit view that renders
/// only while the AirPods activity is on screen.
struct AirPodsModelView: NSViewRepresentable {
    let pro: Bool

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero, options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
        view.scene = AirPods3D.makeScene(pro: pro, spinning: !NotchAnimation.reduceMotion)
        view.pointOfView = view.scene?.rootNode.childNode(withName: "camera", recursively: false)
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 60
        view.rendersContinuously = true
        view.isPlaying = true
        view.allowsCameraControl = false
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {}

    static func dismantleNSView(_ view: SCNView, coordinator: ()) {
        view.isPlaying = false
        view.scene = nil
    }
}
