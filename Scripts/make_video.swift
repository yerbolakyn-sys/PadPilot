// Монтаж демо-ролика из записи экрана: заставка, нарезка, ускорение, подписи, концовка, GIF.
//
//   swift Scripts/make_video.swift Demo/edit.json
//   swift Scripts/make_video.swift --test /tmp/dir      — проверка на синтетическом видео
//
// Формат edit.json — см. Demo/edit.example.json.

import AppKit
import AVFoundation
import ImageIO
import QuartzCore
import UniformTypeIdentifiers

struct Edit: Codable {
    struct Card: Codable { var title: String; var subtitle: String?; var duration: Double? }
    struct Clip: Codable {
        var start: Double
        var end: Double
        var speed: Double?
        var caption: String?
        /// Другой файл записи для этого куска (по умолчанию — общий source).
        var source: String?
        /// Кадрирование [x, y, ширина] в долях кадра (от левого верхнего угла), пропорции сохраняются.
        var crop: [Double]?
        /// Центр подписи [x, y] в долях кадра (y от верха). По умолчанию — внизу по центру.
        var captionAt: [Double]?
    }
    struct GIF: Codable { var path: String; var width: Int?; var fps: Double?; var from: Double?; var to: Double? }
    var source: String
    var output: String
    var width: Int?
    var intro: Card?
    var outro: Card?
    var clips: [Clip]
    var gif: GIF?
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(("✗ " + message + "\n").data(using: .utf8)!)
    exit(1)
}

// MARK: - Сборка

struct Source {
    let asset: AVURLAsset // дорожка не удерживает свой файл — держим его сами
    let track: AVAssetTrack
    let size: CGSize
    let transform: CGAffineTransform
    let duration: Double
}

func render(_ edit: Edit, base: URL) async throws {
    func path(_ p: String) -> URL { p.hasPrefix("/") ? URL(fileURLWithPath: p) : base.appendingPathComponent(p) }
    var sources: [String: Source] = [:]
    func source(_ name: String) async throws -> Source {
        if let s = sources[name] { return s }
        let asset = AVURLAsset(url: path(name))
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { fail("В \(name) нет видео") }
        let natural = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let s = Source(asset: asset, track: track, size: natural.applying(transform).abs, transform: transform,
                       duration: try await asset.load(.duration).seconds)
        sources[name] = s
        return s
    }
    let main = try await source(edit.source)

    let outW = Double(edit.width ?? 1920)
    var outH = (outW * main.size.height / main.size.width).rounded()
    if Int(outH) % 2 == 1 { outH += 1 }
    let renderSize = CGSize(width: outW, height: outH)

    let comp = AVMutableComposition()
    guard let track = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
        fail("Не удалось создать дорожку")
    }
    let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: track)

    func t(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 600) }
    /// Положение кадра: вписать запись в ролик и (если задано) приблизить к участку crop.
    func placement(_ src: Source, crop: [Double]?) -> CGAffineTransform {
        let c = crop ?? [0, 0, 1]
        let scale = renderSize.width / (src.size.width * c[2])
        return src.transform
            .concatenating(CGAffineTransform(translationX: -c[0] * src.size.width, y: -c[1] * src.size.height))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
    }

    var cursor = 0.0
    // Под заставку и концовку кладём «стоп-кадр» (короткий кусок записи, растянутый по времени):
    // пустой участок в конце дорожки экспорт просто отрезает.
    func still(_ src: Source, at sourceTime: Double, length: Double, crop: [Double]? = nil) throws {
        let s = min(max(0, sourceTime), src.duration - 0.1)
        try track.insertTimeRange(CMTimeRange(start: t(s), duration: t(0.1)), of: src.track, at: t(cursor))
        track.scaleTimeRange(CMTimeRange(start: t(cursor), duration: t(0.1)), toDuration: t(length))
        layerInstruction.setTransform(placement(src, crop: crop), at: t(cursor))
        cursor += length
    }
    let introLen = edit.intro.map { $0.duration ?? 2.6 } ?? 0
    if introLen > 0, let first = edit.clips.first {
        try still(try await source(first.source ?? edit.source), at: first.start, length: introLen, crop: first.crop)
    }

    var captions: [(text: String, start: Double, end: Double, at: [Double]?)] = []
    var lastCrop: [Double]?
    for clip in edit.clips {
        let src = try await source(clip.source ?? edit.source)
        let start = max(0, clip.start), end = min(src.duration, clip.end)
        guard end > start else { continue }
        let speed = clip.speed ?? 1
        try track.insertTimeRange(CMTimeRange(start: t(start), duration: t(end - start)), of: src.track, at: t(cursor))
        let outLen = (end - start) / speed
        if speed != 1 {
            track.scaleTimeRange(CMTimeRange(start: t(cursor), duration: t(end - start)), toDuration: t(outLen))
        }
        // Плавное приближение, если кадрирование включается впервые.
        if let crop = clip.crop, lastCrop != crop, cursor > introLen + 0.01 {
            let ramp = min(0.7, outLen / 2)
            layerInstruction.setTransformRamp(fromStart: placement(src, crop: lastCrop), toEnd: placement(src, crop: crop),
                                              timeRange: CMTimeRange(start: t(cursor), duration: t(ramp)))
            layerInstruction.setTransform(placement(src, crop: crop), at: t(cursor + ramp))
        } else {
            layerInstruction.setTransform(placement(src, crop: clip.crop), at: t(cursor))
        }
        lastCrop = clip.crop
        if let c = clip.caption, !c.isEmpty {
            // Та же подпись у соседнего куска — продлеваем, а не мигаем.
            if let last = captions.last, last.text == c, abs(last.end - cursor) < 0.01 {
                captions[captions.count - 1].end = cursor + outLen
            } else {
                captions.append((c, cursor, cursor + outLen, clip.captionAt))
            }
        }
        print(String(format: "  %5.1f–%5.1f  %@ %.1f–%.1f ×%.2g  %@", cursor, cursor + outLen,
                     clip.source ?? edit.source, start, end, speed, clip.caption ?? ""))
        cursor += outLen
    }
    let outroLen = edit.outro.map { $0.duration ?? 3 } ?? 0
    let outroStart = cursor
    if outroLen > 0, let last = edit.clips.last {
        try still(try await source(last.source ?? edit.source), at: last.end - 0.1, length: outroLen, crop: last.crop)
    }
    let total = cursor

    let instruction = AVMutableVideoCompositionInstruction()
    instruction.timeRange = CMTimeRange(start: .zero, duration: t(total))
    instruction.layerInstructions = [layerInstruction]
    instruction.backgroundColor = CGColor(red: 0.07, green: 0.07, blue: 0.08, alpha: 1)

    // Слои: видео + заставки + подписи.
    let parent = CALayer()
    parent.frame = CGRect(origin: .zero, size: renderSize)
    let videoLayer = CALayer()
    videoLayer.frame = parent.frame
    parent.addSublayer(videoLayer)
    let u = renderSize.width / 1920 // единица масштаба

    if let intro = edit.intro { parent.addSublayer(card(intro, size: renderSize, u: u, start: 0, end: introLen, fadeOutOnly: true)) }
    if let outro = edit.outro { parent.addSublayer(card(outro, size: renderSize, u: u, start: outroStart, end: total, fadeOutOnly: false)) }
    for c in captions { parent.addSublayer(caption(c.text, size: renderSize, u: u, start: c.start, end: c.end, at: c.at)) }

    let videoComposition = AVMutableVideoComposition()
    videoComposition.renderSize = renderSize
    videoComposition.frameDuration = CMTime(value: 1, timescale: 60)
    videoComposition.instructions = [instruction]
    videoComposition.animationTool = AVVideoCompositionCoreAnimationTool(postProcessingAsVideoLayer: videoLayer, in: parent)

    let out = path(edit.output)
    try? FileManager.default.removeItem(at: out)
    try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let export = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality) else {
        fail("Не удалось начать экспорт")
    }
    export.videoComposition = videoComposition
    try await export.export(to: out, as: .mp4)
    print(String(format: "✓ %@ · %.1f с · %dx%d", out.path, total, Int(outW), Int(outH)))

    if let gif = edit.gif { try await makeGIF(from: out, gif, to: path(gif.path)) }
}

extension CGSize { var abs: CGSize { CGSize(width: Swift.abs(width), height: Swift.abs(height)) } }

func fade(_ layer: CALayer, start: Double, end: Double, fadeIn: Bool = true, fadeOut: Bool = true, d: Double = 0.35) {
    layer.opacity = 0
    let a = CAKeyframeAnimation(keyPath: "opacity")
    let len = max(end - start, 0.01)
    let fi = fadeIn ? min(d / len, 0.5) : 0
    let fo = min(d / len, 0.5)
    a.values = [fadeIn ? 0 : 1, 1, 1, fadeOut ? 0 : 1]
    a.keyTimes = [0, NSNumber(value: fi), NSNumber(value: 1 - fo), 1]
    a.beginTime = start == 0 ? AVCoreAnimationBeginTimeAtZero : start
    a.duration = len
    a.isRemovedOnCompletion = false
    a.fillMode = .both
    layer.add(a, forKey: "fade")
}

func text(_ s: String, size: CGFloat, weight: NSFont.Weight, color: NSColor) -> NSAttributedString {
    let p = NSMutableParagraphStyle()
    p.alignment = .center
    return NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight),
                                                      .foregroundColor: color, .paragraphStyle: p])
}

/// Текст как готовая картинка: CATextLayer при экспорте видео на macOS часто не рисуется.
func textLayer(_ attr: NSAttributedString, frame: CGRect) -> CALayer {
    let layer = CALayer()
    layer.frame = frame
    let scale: CGFloat = 2
    let w = Int(frame.width * scale), h = Int(frame.height * scale)
    guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                            space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return layer }
    ctx.scaleBy(x: scale, y: scale)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    let bounds = attr.boundingRect(with: CGSize(width: frame.width, height: frame.height), options: [.usesLineFragmentOrigin])
    attr.draw(with: CGRect(x: 0, y: (frame.height - bounds.height) / 2, width: frame.width, height: bounds.height),
              options: [.usesLineFragmentOrigin])
    NSGraphicsContext.restoreGraphicsState()
    layer.contents = ctx.makeImage()
    return layer
}

func card(_ c: Edit.Card, size: CGSize, u: CGFloat, start: Double, end: Double, fadeOutOnly: Bool) -> CALayer {
    let layer = CALayer()
    layer.frame = CGRect(origin: .zero, size: size)
    let bg = CAGradientLayer()
    bg.frame = layer.bounds
    bg.colors = [CGColor(red: 0.10, green: 0.10, blue: 0.13, alpha: 1), CGColor(red: 0.03, green: 0.03, blue: 0.04, alpha: 1)]
    layer.addSublayer(bg)

    layer.addSublayer(textLayer(text(c.title, size: 112 * u, weight: .bold, color: .white),
                                frame: CGRect(x: 0, y: size.height / 2 - 10 * u, width: size.width, height: 150 * u)))
    if let sub = c.subtitle {
        layer.addSublayer(textLayer(text(sub, size: 44 * u, weight: .medium, color: NSColor(white: 1, alpha: 0.72)),
                                    frame: CGRect(x: 0, y: size.height / 2 - 100 * u, width: size.width, height: 80 * u)))
    }
    // Заставка только гаснет, концовка только появляется и остаётся до конца.
    fade(layer, start: start, end: end + (fadeOutOnly ? 0 : 1), fadeIn: !fadeOutOnly, fadeOut: fadeOutOnly, d: 0.5)
    return layer
}

func caption(_ s: String, size: CGSize, u: CGFloat, start: Double, end: Double, at: [Double]? = nil) -> CALayer {
    let attr = text(s, size: 46 * u, weight: .semibold, color: .white)
    let textSize = attr.boundingRect(with: CGSize(width: size.width * 0.8, height: 400),
                                     options: [.usesLineFragmentOrigin]).size
    let padH = 34 * u, padV = 18 * u
    let w = ceil(textSize.width) + padH * 2, h = ceil(textSize.height) + padV * 2
    let box = CALayer()
    if let at, at.count == 2 {
        let cx = min(max(at[0] * size.width, w / 2 + 20 * u), size.width - w / 2 - 20 * u)
        box.frame = CGRect(x: cx - w / 2, y: size.height * (1 - at[1]) - h / 2, width: w, height: h)
    } else {
        box.frame = CGRect(x: (size.width - w) / 2, y: 70 * u, width: w, height: h)
    }
    box.backgroundColor = CGColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 0.82)
    box.cornerRadius = h / 2
    box.borderColor = CGColor(gray: 1, alpha: 0.15)
    box.borderWidth = 1.5 * u
    box.addSublayer(textLayer(attr, frame: CGRect(x: padH, y: padV - 2 * u, width: w - padH * 2 + 2,
                                                  height: ceil(textSize.height) + 4 * u)))
    fade(box, start: start, end: end, d: 0.3)
    return box
}

// MARK: - GIF

func makeGIF(from video: URL, _ g: Edit.GIF, to out: URL) async throws {
    let asset = AVURLAsset(url: video)
    let duration = try await asset.load(.duration).seconds
    let fps = g.fps ?? 12
    let from = g.from ?? 0, to = min(g.to ?? duration, duration)
    let gen = AVAssetImageGenerator(asset: asset)
    gen.appliesPreferredTrackTransform = true
    gen.maximumSize = CGSize(width: g.width ?? 720, height: 2000)
    gen.requestedTimeToleranceBefore = .zero
    gen.requestedTimeToleranceAfter = .zero

    let count = Int((to - from) * fps)
    guard let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.gif.identifier as CFString, count, nil) else {
        fail("Не удалось создать GIF")
    }
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    let frameProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / fps]] as CFDictionary
    for i in 0..<count {
        let time = CMTime(seconds: from + Double(i) / fps, preferredTimescale: 600)
        let image = try await gen.image(at: time).image
        CGImageDestinationAddImage(dest, image, frameProps)
    }
    guard CGImageDestinationFinalize(dest) else { fail("GIF не записан") }
    let bytes = (try? FileManager.default.attributesOfItem(atPath: out.path)[.size] as? Int) ?? 0
    print(String(format: "✓ %@ · %d кадров · %.1f МБ", out.path, count, Double(bytes) / 1_048_576))
}

// MARK: - Синтетическое видео для проверки

func makeTestMovie(_ url: URL) async throws {
    try? FileManager.default.removeItem(at: url)
    let size = CGSize(width: 1440, height: 900)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
        kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height,
    ])
    writer.add(input)
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)
    for i in 0..<300 { // 10 с при 30 к/с
        while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
        var pb: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pb)
        guard let pb else { continue }
        CVPixelBufferLockBaseAddress(pb, [])
        let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: Int(size.width), height: Int(size.height),
                            bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
        ctx.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.7, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        ctx.setFillColor(.white)
        let x = CGFloat(i) / 300 * (size.width - 200) + 100
        ctx.fillEllipse(in: CGRect(x: x - 60, y: size.height / 2 - 60, width: 120, height: 120))
        CVPixelBufferUnlockBaseAddress(pb, [])
        adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30))
    }
    input.markAsFinished()
    await writer.finishWriting()
}

// MARK: - Запуск

let args = CommandLine.arguments
do {
    if args.count >= 3, args[1] == "--test" {
        let dir = URL(fileURLWithPath: args[2], isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try await makeTestMovie(dir.appendingPathComponent("raw.mov"))
        let edit = Edit(source: "raw.mov", output: "out.mp4", width: 1280,
                        intro: .init(title: "PadPilot", subtitle: "Тачпад MacBook + Grok", duration: 2),
                        outro: .init(title: "PadPilot", subtitle: "github.com/…", duration: 2),
                        clips: [.init(start: 0, end: 3, speed: 1, caption: "Угол — закрыть окно"),
                                .init(start: 3, end: 9, speed: 3, caption: "Рисунок «?» — Grok объясняет")],
                        gif: .init(path: "out.gif", width: 480, fps: 10, from: nil, to: nil))
        try await render(edit, base: dir)
    } else if args.count >= 4, args[1] == "--gif" {
        // --gif <видео> <gif> [с] [по] [ширина] [к/с]
        func num(_ i: Int) -> Double? { args.count > i ? Double(args[i]) : nil }
        try await makeGIF(from: URL(fileURLWithPath: args[2]),
                          .init(path: args[3], width: num(6).map(Int.init), fps: num(7), from: num(4), to: num(5)),
                          to: URL(fileURLWithPath: args[3]))
    } else if args.count >= 2 {
        let url = URL(fileURLWithPath: args[1])
        let edit = try JSONDecoder().decode(Edit.self, from: Data(contentsOf: url))
        try await render(edit, base: url.deletingLastPathComponent())
    } else {
        print("Использование: swift Scripts/make_video.swift Demo/edit.json")
    }
} catch {
    fail("\(error)")
}
