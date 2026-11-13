import AVFoundation
import XCTest

/// Builds a small solid-color video (red → green → blue, one second each) for
/// trim/seek tests. H.264 chroma subsampling shifts channels slightly, so tests
/// compare dominant colors rather than exact values.
enum TestVideoFactory {
    static func makeColorVideo(at url: URL, seconds: Int = 3) throws {
        try? FileManager.default.removeItem(at: url)
        let width = 320
        let height = 180
        let fps = 30

        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ])
        writer.add(input)
        guard writer.startWriting() else {
            throw writer.error ?? NSError(domain: "TestVideoFactory", code: 1)
        }
        writer.startSession(atSourceTime: .zero)

        for frame in 0..<(seconds * fps) {
            while !input.isReadyForMoreMediaData { usleep(200) }
            guard let pool = adaptor.pixelBufferPool else {
                throw NSError(domain: "TestVideoFactory", code: 2)
            }
            var buffer: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
                  let pixelBuffer = buffer else {
                throw NSError(domain: "TestVideoFactory", code: 3)
            }

            CVPixelBufferLockBaseAddress(pixelBuffer, [])
            if let base = CVPixelBufferGetBaseAddress(pixelBuffer) {
                let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
                let time = Double(frame) / Double(fps)
                // BGRA bytes: red, green, blue by second.
                let color: (UInt8, UInt8, UInt8) = time < 1 ? (0, 0, 255)
                    : time < 2 ? (0, 255, 0) : (255, 0, 0)
                for y in 0..<height {
                    let row = base.advanced(by: y * bytesPerRow).assumingMemoryBound(to: UInt8.self)
                    for x in 0..<width {
                        let pixel = row.advanced(by: x * 4)
                        pixel[0] = color.0
                        pixel[1] = color.1
                        pixel[2] = color.2
                        pixel[3] = 255
                    }
                }
            }
            CVPixelBufferUnlockBaseAddress(pixelBuffer, [])

            let pts = CMTime(value: Int64(frame), timescale: Int32(fps))
            guard adaptor.append(pixelBuffer, withPresentationTime: pts) else {
                throw writer.error ?? NSError(domain: "TestVideoFactory", code: 4)
            }
        }

        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        guard writer.status == .completed else {
            throw writer.error ?? NSError(domain: "TestVideoFactory", code: 5)
        }
    }
}
