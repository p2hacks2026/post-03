//
//  CameraCapture.swift
//  blink
//
//  Created by miu on 2026/12/05.
//

#if os(macOS)
import AVFoundation
import Dispatch
import Foundation
import Vision // 画像解析用。カメラ映像から顔の位置と大きさを検出する

nonisolated final class CameraCapture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "me-yasume.camera")
    // Session configuration and frame counting run on the capture queue.
    private let session = AVCaptureSession()
    private let onFrameCount: @Sendable (Int) -> Void
    private let onFaceWidth: @Sendable (Double?, TimeInterval) -> Void // 顔の幅と検出時刻を通知
    private var frameCount = 0

    init(onFrameCount: @escaping @Sendable (Int) -> Void,
         onFaceWidth: @escaping @Sendable (Double?, TimeInterval) -> Void) {
        self.onFrameCount = onFrameCount
        self.onFaceWidth = onFaceWidth // 追加
        super.init()
    }
    @MainActor
    func connectPreview(_ layer: AVCaptureVideoPreviewLayer) {
        layer.session = session
    }

    func start() async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: self.startOnQueue())
            }
        }
    }

    func stop() async {
        await withCheckedContinuation { continuation in
            queue.async {
                self.session.stopRunning()
                self.onFrameCount(self.frameCount)
                continuation.resume()
            }
        }
    }

    private func startOnQueue() -> Bool {
        guard !session.isRunning else { return true }
        if session.inputs.isEmpty {
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device) else { return false }

            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = true
            guard session.canAddInput(input) else { return false }
            session.addInput(input)
            guard session.canAddOutput(output) else {
                session.removeInput(input)
                return false
            }
            session.addOutput(output)
            output.setSampleBufferDelegate(self, queue: queue)
        }

        frameCount = 0
        session.startRunning()
        return session.isRunning
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        frameCount += 1
        if frameCount == 1 || frameCount.isMultiple(of: 10) {
            onFrameCount(frameCount)
        }

        // 負荷を減らすため3フレームに1回だけ検出する
        guard frameCount.isMultiple(of: 3) else { return }
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up)
        do {
            try handler.perform([request])
        } catch {
            return
        }
        // 複数の顔があれば、一番大きいものを使う
        let width = request.results?.map { Double($0.boundingBox.width) }.max()
        onFaceWidth(width, ProcessInfo.processInfo.systemUptime)
    }
}
#endif
