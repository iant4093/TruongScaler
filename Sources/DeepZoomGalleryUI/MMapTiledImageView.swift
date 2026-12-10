import Foundation
import CoreGraphics
import os
import TruongScalerCore
import MMapCanvas
import TiledInferenceEngine

#if canImport(UIKit)
import UIKit
import QuartzCore

public final class MMapTiledImageView: UIView, @unchecked Sendable {
    public enum RenderMode: Sendable {
        case originalNearestNeighbor
        case upscaledWithLiveGrain
    }

    private struct RenderConfiguration: @unchecked Sendable {
        var sourceBuffer: MMapBuffer
        var hatOutputBuffer: MMapBuffer
        var scaleFactor: Int
        var naturalGrainAmount: Float
        var renderMode: RenderMode
    }

    private let stateLock: OSAllocatedUnfairLock<RenderConfiguration>

    override public class var layerClass: AnyClass {
        CATiledLayer.self
    }

    public var tiledLayer: CATiledLayer {
        // swiftlint:disable:next force_cast -- layerClass guarantees this UIKit invariant.
        layer as! CATiledLayer
    }

    public init(
        sourceBuffer: MMapBuffer,
        hatOutputBuffer: MMapBuffer,
        scaleFactor: Int,
        naturalGrainAmount: Float,
        renderMode: RenderMode
    ) {
        let initial = RenderConfiguration(
            sourceBuffer: sourceBuffer,
            hatOutputBuffer: hatOutputBuffer,
            scaleFactor: max(1, scaleFactor),
            naturalGrainAmount: naturalGrainAmount,
            renderMode: renderMode
        )
        self.stateLock = OSAllocatedUnfairLock(initialState: initial)
        super.init(frame: CGRect(x: 0, y: 0, width: hatOutputBuffer.width, height: hatOutputBuffer.height))
        self.isOpaque = true
        self.backgroundColor = .black
        self.contentScaleFactor = 1.0
        self.tiledLayer.tileSize = CGSize(width: 512, height: 512)
        // 4 magnified levels (up to 16x) plus 1x and six reduced levels down to 1/64, so the
        // fit-to-screen view of a 48 MP result draws a handful of small tiles instead of every
        // full-resolution tile.
        self.tiledLayer.levelsOfDetail = 11
        self.tiledLayer.levelsOfDetailBias = 4
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func updateConfiguration(
        sourceBuffer: MMapBuffer,
        hatOutputBuffer: MMapBuffer,
        scaleFactor: Int,
        naturalGrainAmount: Float
    ) {
        let needsRedraw = stateLock.withLock { state -> Bool in
            let changed = state.sourceBuffer.fileURL != sourceBuffer.fileURL
                || state.hatOutputBuffer.fileURL != hatOutputBuffer.fileURL
                || state.scaleFactor != max(1, scaleFactor)
                || abs(state.naturalGrainAmount - naturalGrainAmount) > 0.001
            state.sourceBuffer = sourceBuffer
            state.hatOutputBuffer = hatOutputBuffer
            state.scaleFactor = max(1, scaleFactor)
            state.naturalGrainAmount = naturalGrainAmount
            return changed
        }
        if bounds.size != CGSize(width: hatOutputBuffer.width, height: hatOutputBuffer.height) {
            frame = CGRect(x: 0, y: 0, width: hatOutputBuffer.width, height: hatOutputBuffer.height)
        }
        if needsRedraw {
            tiledLayer.setNeedsDisplay()
        }
    }

    /// Core Animation calls this method through `drawLayer:inContext:` on one or more
    /// background image-provider threads (`CATiledLayer.h`). `UIView` is `@MainActor`, so an
    /// isolated override would put a MainActor executor assertion in the Objective-C entry
    /// thunk and trap on the live phone's `com.apple.coreanimation.imageprovider.concurrent`
    /// queue. This entry point is therefore deliberately `nonisolated`; it only touches the
    /// lock-copied render snapshot below, never UIKit or MainActor state. View/layer setup,
    /// configuration updates and invalidation stay isolated on the main actor.
    nonisolated override public func draw(_ layer: CALayer, in ctx: CGContext) {
        // Copying the snapshot under the lock retains both mmap buffers and every scalar for the
        // full callback, so a main-actor replacement can swap/deallocate old render resources
        // while this tile is in flight without affecting it.
        let config = stateLock.withLock { $0 }
        let canvasWidth = config.hatOutputBuffer.width
        let canvasHeight = config.hatOutputBuffer.height
        guard canvasWidth > 0, canvasHeight > 0,
              config.sourceBuffer.width > 0, config.sourceBuffer.height > 0 else { return }
        let fullBounds = CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight)

        // Reject null/non-finite/inverted clips before converting to Int, and intersect with the
        // canvas first so the checked integer conversion can never overflow or go negative.
        let rawClip = ctx.boundingBoxOfClipPath
        guard !rawClip.isNull, !rawClip.isInfinite,
              rawClip.origin.x.isFinite, rawClip.origin.y.isFinite,
              rawClip.width.isFinite, rawClip.height.isFinite,
              rawClip.width > 0, rawClip.height > 0 else { return }
        let clipRect = rawClip.integral.intersection(fullBounds)
        guard !clipRect.isNull, !clipRect.isEmpty else { return }

        let outX = Int(clipRect.origin.x)
        let outY = Int(clipRect.origin.y)
        let outW = Int(clipRect.width)
        let outH = Int(clipRect.height)
        guard outW > 0, outH > 0,
              outX >= 0, outY >= 0,
              outX <= canvasWidth - 1, outY <= canvasHeight - 1 else { return }

        guard let colorSpace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3) else { return }
        let bitmapInfo = CGBitmapInfo(
            rawValue: CGImageAlphaInfo.premultipliedLast.rawValue
                | CGBitmapInfo.byteOrder16Little.rawValue
                | CGBitmapInfo.floatComponents.rawValue
        )

        let deviceScale = min(abs(ctx.ctm.a), abs(ctx.ctm.d))
        if deviceScale.isFinite, deviceScale > 0, deviceScale < 0.75 {
            Self.drawReducedLevel(
                config: config,
                outX: outX, outY: outY, outW: outW, outH: outH,
                clipRect: clipRect,
                deviceScale: deviceScale,
                in: ctx,
                colorSpace: colorSpace,
                bitmapInfo: bitmapInfo
            )
            return
        }

        switch config.renderMode {
        case .upscaledWithLiveGrain:
            guard outW <= Int.max / 8 else { return }
            let rowBytes = outW * 8
            guard outH <= Int.max / rowBytes else { return }
            let byteCount = rowBytes * outH
            let tempBuf = UnsafeMutableRawPointer.allocate(byteCount: byteCount, alignment: 64)
            defer { tempBuf.deallocate() }

            LanczosGrainBlender.renderBlendedRegion(
                outX: outX,
                outY: outY,
                outWidth: outW,
                outHeight: outH,
                scaleFactor: config.scaleFactor,
                naturalGrainAmount: config.naturalGrainAmount,
                sourceBuffer: config.sourceBuffer,
                hatOutputBuffer: config.hatOutputBuffer,
                destinationRGBA16F: tempBuf,
                destinationRowBytes: rowBytes
            )

            let data = Data(bytes: tempBuf, count: byteCount)
            guard let provider = CGDataProvider(data: data as CFData),
                  let cgImage = CGImage(
                      width: outW,
                      height: outH,
                      bitsPerComponent: 16,
                      bitsPerPixel: 64,
                      bytesPerRow: rowBytes,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo,
                      provider: provider,
                      decode: nil,
                      shouldInterpolate: false,
                      intent: .defaultIntent
                  ) else { return }

            ctx.saveGState()
            ctx.interpolationQuality = .none
            ctx.translateBy(x: clipRect.minX, y: clipRect.maxY)
            ctx.scaleBy(x: 1.0, y: -1.0)
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: clipRect.width, height: clipRect.height))
            ctx.restoreGState()

        case .originalNearestNeighbor:
            let s = max(1, config.scaleFactor)
            // Cover both clip endpoints, including odd output coordinates, and retain a source
            // sampling halo. Rounding only the clip width left a one-pixel gap at some tile edges.
            // The halo lets interpolation use the same neighbours on either side of a tile boundary.
            let srcX = max(0, min(config.sourceBuffer.width - 1, outX / s - 2))
            let srcY = max(0, min(config.sourceBuffer.height - 1, outY / s - 2))
            let srcEndX = min(config.sourceBuffer.width, (outX + outW + s - 1) / s + 2)
            let srcEndY = min(config.sourceBuffer.height, (outY + outH + s - 1) / s + 2)
            let srcW = max(1, srcEndX - srcX)
            let srcH = max(1, srcEndY - srcY)

            guard srcW <= Int.max / 8 else { return }
            let rowBytes = srcW * 8
            guard srcH <= Int.max / rowBytes else { return }
            let byteCount = rowBytes * srcH
            let tempBuf = UnsafeMutableRawPointer.allocate(byteCount: byteCount, alignment: 64)
            defer { tempBuf.deallocate() }

            config.sourceBuffer.readRegion(
                x: srcX,
                y: srcY,
                regionWidth: srcW,
                regionHeight: srcH,
                into: tempBuf,
                destinationRowBytes: rowBytes
            )

            let data = Data(bytes: tempBuf, count: byteCount)
            guard let provider = CGDataProvider(data: data as CFData),
                  let cgImage = CGImage(
                      width: srcW,
                      height: srcH,
                      bitsPerComponent: 16,
                      bitsPerPixel: 64,
                      bytesPerRow: rowBytes,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo,
                      provider: provider,
                      decode: nil,
                      shouldInterpolate: false,
                      intent: .defaultIntent
                  ) else { return }

            let drawRect = CGRect(
                x: CGFloat(srcX * s),
                y: CGFloat(srcY * s),
                width: CGFloat(srcW * s),
                height: CGFloat(srcH * s)
            )
            ctx.saveGState()
            ctx.interpolationQuality = .high
            ctx.translateBy(x: drawRect.minX, y: drawRect.maxY)
            ctx.scaleBy(x: 1.0, y: -1.0)
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: drawRect.width, height: drawRect.height))
            ctx.restoreGState()
        }
    }

    /// Zoomed-out tile: box-filter the canvas straight to the tile's device resolution instead of
    /// rendering the whole clip at full resolution. Grain is invisible at these scales, so it is
    /// skipped. Memory per tile stays bounded by the tile size, not the clip size.
    nonisolated private static func drawReducedLevel(
        config: RenderConfiguration,
        outX: Int, outY: Int, outW: Int, outH: Int,
        clipRect: CGRect,
        deviceScale: CGFloat,
        in ctx: CGContext,
        colorSpace: CGColorSpace,
        bitmapInfo: CGBitmapInfo
    ) {
        let targetW = max(1, Int((CGFloat(outW) * deviceScale).rounded(.up)))
        let targetH = max(1, Int((CGFloat(outH) * deviceScale).rounded(.up)))
        guard targetW <= 8_192, targetH <= 8_192 else { return }
        let stepX = Double(outW) / Double(targetW)
        let stepY = Double(outH) / Double(targetH)
        let samplesX = min(4, max(1, Int(stepX.rounded(.up))))
        let samplesY = min(4, max(1, Int(stepY.rounded(.up))))
        let useOriginal = config.renderMode == .originalNearestNeighbor
        let canvas = useOriginal ? config.sourceBuffer : config.hatOutputBuffer
        let divisor = useOriginal ? max(1, config.scaleFactor) : 1
        let inverseCount = 1 / Float(samplesX * samplesY)

        let rowBytes = targetW * 8
        let byteCount = rowBytes * targetH
        let tempBuf = UnsafeMutableRawPointer.allocate(byteCount: byteCount, alignment: 64)
        defer { tempBuf.deallocate() }

        for ty in 0..<targetH {
            let row = tempBuf.advanced(by: ty * rowBytes).assumingMemoryBound(to: Float16.self)
            for tx in 0..<targetW {
                var r: Float = 0, g: Float = 0, b: Float = 0, a: Float = 0
                for sy in 0..<samplesY {
                    let y = outY + Int((Double(ty) + (Double(sy) + 0.5) / Double(samplesY)) * stepY)
                    for sx in 0..<samplesX {
                        let x = outX + Int((Double(tx) + (Double(sx) + 0.5) / Double(samplesX)) * stepX)
                        let pixel = canvas.unsafePixelPointer(x: x / divisor, y: y / divisor)
                        r += Float(pixel[0])
                        g += Float(pixel[1])
                        b += Float(pixel[2])
                        a += Float(pixel[3])
                    }
                }
                row[tx * 4] = Float16(r * inverseCount)
                row[tx * 4 + 1] = Float16(g * inverseCount)
                row[tx * 4 + 2] = Float16(b * inverseCount)
                row[tx * 4 + 3] = Float16(a * inverseCount)
            }
        }

        let data = Data(bytes: tempBuf, count: byteCount)
        guard let provider = CGDataProvider(data: data as CFData),
              let cgImage = CGImage(
                  width: targetW,
                  height: targetH,
                  bitsPerComponent: 16,
                  bitsPerPixel: 64,
                  bytesPerRow: rowBytes,
                  space: colorSpace,
                  bitmapInfo: bitmapInfo,
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: true,
                  intent: .defaultIntent
              ) else { return }

        ctx.saveGState()
        ctx.interpolationQuality = .medium
        ctx.translateBy(x: clipRect.minX, y: clipRect.maxY)
        ctx.scaleBy(x: 1.0, y: -1.0)
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: clipRect.width, height: clipRect.height))
        ctx.restoreGState()
    }
}
#endif
