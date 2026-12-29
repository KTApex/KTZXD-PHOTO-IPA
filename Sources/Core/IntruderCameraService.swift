import Foundation
import AVFoundation
import UIKit

/// Silently captures a single front-camera JPEG frame on failed passcode entry
/// when camera permission is already authorized.
final class IntruderCameraService: NSObject, AVCapturePhotoCaptureDelegate {
    private var session: AVCaptureSession?
    private var photoOutput: AVCapturePhotoOutput?
    private var completion: ((Data?) -> Void)?

    static let shared = IntruderCameraService()

    func captureSilentSelfie(completion: @escaping (Data?) -> Void) {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            completion(nil)
            return
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let session = AVCaptureSession()
            session.sessionPreset = .photo

            guard let frontCamera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
                  let input = try? AVCaptureDeviceInput(device: frontCamera),
                  session.canAddInput(input) else {
                completion(nil)
                return
            }

            let output = AVCapturePhotoOutput()
            guard session.canAddOutput(output) else {
                completion(nil)
                return
            }

            session.addInput(input)
            session.addOutput(output)

            self.session = session
            self.photoOutput = output
            self.completion = completion

            session.startRunning()

            // Brief warmup so auto-exposure settles
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.35) {
                let settings = AVCapturePhotoSettings()
                output.capturePhoto(with: settings, delegate: self)
            }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = photo.fileDataRepresentation()
        session?.stopRunning()
        session = nil
        photoOutput = nil
        let cb = completion
        completion = nil

        if let data = data, let img = UIImage(data: data) {
            let resized = img.thumbnailData(maxPixel: 720) ?? data
            cb?(resized)
        } else {
            cb?(nil)
        }
    }
}
