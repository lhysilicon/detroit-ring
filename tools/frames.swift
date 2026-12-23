// tools/frames.swift — single pictures out of a recording, for tools/film.py:
//   swift tools/frames.swift <film.mov> <folder> <pictures a second> <from s> <to s> <x> <y> <width> <height>
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
let a = CommandLine.arguments, n = a.dropFirst(3).compactMap(Double.init)
guard n.count == 7 else { print("frames <film.mov> <folder> <pictures a second> <from s> <to s> <x> <y> <width> <height>"); exit(2) }
let film = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: a[1]))), part = CGRect(x: n[3], y: n[4], width: n[5], height: n[6])
film.requestedTimeToleranceBefore = .zero; film.requestedTimeToleranceAfter = .zero
try FileManager.default.createDirectory(atPath: a[2], withIntermediateDirectories: true)
var i = 0
while n[1] + Double(i) / n[0] < n[2] {
    let picture = try await film.image(at: CMTime(seconds: n[1] + Double(i) / n[0], preferredTimescale: 6000)).image.cropping(to: part)!
    let file = URL(fileURLWithPath: a[2]).appendingPathComponent(String(format: "f%04d.png", i))
    let out = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(out, picture, nil); CGImageDestinationFinalize(out)
    i += 1
}
print(i, "pictures")
