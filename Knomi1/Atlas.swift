import SceneKit
import SwiftUI

// HuBMAP HRA Skin Female v1.5. CC BY 4.0. See in-app attribution in Twin.
struct Atlas: UIViewRepresentable {
  let angle: Double
  func makeUIView(context: Context) -> SCNView {
    let view = SCNView(frame: .zero, options: nil)
    view.backgroundColor = .clear
    view.isOpaque = false
    view.antialiasingMode = .multisampling4X
    let scene = SCNScene()
    view.scene = scene
    let root = scene.rootNode
    let camera = SCNNode()
    camera.camera = SCNCamera()
    camera.camera?.projectionDirection = .vertical
    camera.camera?.fieldOfView = 25
    camera.position = SCNVector3(0, 0, 4.15)
    root.addChildNode(camera)
    view.pointOfView = camera
    func light(
      _ kind: SCNLight.LightType, _ intensity: CGFloat, _ color: UIColor, _ x: Float, _ y: Float
    ) {
      let n = SCNNode()
      n.light = SCNLight()
      n.light?.type = kind
      n.light?.intensity = intensity
      n.light?.color = color
      n.eulerAngles = SCNVector3(x, y, 0)
      root.addChildNode(n)
    }
    light(.ambient, 340, UIColor(red: 0.75, green: 0.88, blue: 0.88, alpha: 1), 0, 0)
    light(.directional, 920, .white, -0.50, -0.68)
    light(.directional, 720, UIColor(red: 0.69, green: 1, blue: 0.95, alpha: 1), 0.2, 2.1)
    guard let url = Bundle.main.url(forResource: "Atlas", withExtension: "meshbin"),
      let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count >= 8
    else { return view }
    let count = data.withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self)) }
    let size = data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: 4, as: UInt32.self)) }
    guard 8 + 24 * count + 4 * size == data.count else { return view }
    func source(_ type: SCNGeometrySource.Semantic, _ offset: Int) -> SCNGeometrySource {
      SCNGeometrySource(
        data: data, semantic: type, vectorCount: count, usesFloatComponents: true,
        componentsPerVector: 3, bytesPerComponent: 4, dataOffset: offset, dataStride: 24)
    }
    let element = SCNGeometryElement(
      data: data.suffix(size * 4), primitiveType: .triangles, primitiveCount: size / 3,
      bytesPerIndex: 4)
    let mesh = SCNGeometry(sources: [source(.vertex, 8), source(.normal, 20)], elements: [element])
    let finish = SCNMaterial()
    finish.lightingModel = .blinn
    finish.diffuse.contents = UIColor(white: 0.94, alpha: 1)
    finish.specular.contents = UIColor(white: 0.19, alpha: 1)
    finish.shininess = 0.28
    finish.isDoubleSided = true
    mesh.materials = [finish]
    let node = SCNNode(geometry: mesh)
    node.name = "body"
    root.addChildNode(node)
    return view
  }
  func updateUIView(_ view: SCNView, context: Context) {
    view.scene?.rootNode.childNode(withName: "body", recursively: false)?.eulerAngles.y = Float(
      angle)
  }
}
