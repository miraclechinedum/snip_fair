import Foundation
import Vision
import AppKit
// Same request as Veris iOS 1.3.0 (VNDetectFaceLandmarksRequest), run on an UPRIGHT image with the
// orientation the SDK passes (.leftMirrored) and with the correct one for an upright buffer (.up).
func run(_ cg: CGImage, _ o: CGImagePropertyOrientation) -> String {
    let req = VNDetectFaceLandmarksRequest()
    try? VNImageRequestHandler(cgImage: cg, orientation: o, options: [:]).perform([req])
    let faces = req.results ?? []
    guard let f = faces.max(by: { $0.boundingBox.width < $1.boundingBox.width }) else { return "faces=0" }
    let deg = { (n: NSNumber?) in n.map { String(format: "%.0f", $0.doubleValue * 180 / .pi) } ?? "nil" }
    return "faces=\(faces.count) roll=\(deg(f.roll))° yaw=\(deg(f.yaw))° box=\(String(format: "%.2fx%.2f", f.boundingBox.width, f.boundingBox.height))"
}
for path in CommandLine.arguments.dropFirst() {
    guard let img = NSImage(contentsOfFile: path), let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
    let up = run(cg, .up)
    if up == "faces=0" { continue }
    print("\((path as NSString).lastPathComponent):\n  .up           \(up)\n  .leftMirrored \(run(cg, .leftMirrored))")
}
