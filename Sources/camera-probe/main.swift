// Opens the default camera and logs frames per second, to test whether blocking works.
// Usage: camera-probe <seconds> <logfile>
import AVFoundation

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
let seconds = args.count > 1 ? Int(args[1]) ?? 10 : 10
if args.count > 2 { freopen(args[2], "w", stdout); setvbuf(stdout, nil, _IOLBF, 0) }

func say(_ s: String) {
    let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"
    print(f.string(from: Date()), s)
}

final class Counter: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let lock = NSLock()
    private var n = 0
    func captureOutput(_ o: AVCaptureOutput, didOutput b: CMSampleBuffer, from c: AVCaptureConnection) {
        lock.lock(); n += 1; lock.unlock()
    }
    func take() -> Int { lock.lock(); defer { n = 0; lock.unlock() }; return n }
}

let counter = Counter()
let queue = DispatchQueue(label: "capture")
let session = AVCaptureSession()

func start() {
    queue.async {
        say("opening camera")
        guard let cam = AVCaptureDevice.default(for: .video) else { say("NO CAMERA FOUND"); return }
        do {
            let input = try AVCaptureDeviceInput(device: cam)
            let out = AVCaptureVideoDataOutput()
            out.setSampleBufferDelegate(counter, queue: DispatchQueue(label: "frames"))
            session.beginConfiguration()
            session.addInput(input); session.addOutput(out)
            session.commitConfiguration()
            session.startRunning()
            say("startRunning returned, running=\(session.isRunning) device=\(cam.localizedName)")
        } catch { say("OPEN FAILED \(error)") }
    }
    var left = seconds
    Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
        say("frames=\(counter.take())")
        left -= 1
        if left <= 0 { say("done"); exit(0) }
    }
}

say("permission=\(AVCaptureDevice.authorizationStatus(for: .video).rawValue)")
AVCaptureDevice.requestAccess(for: .video) { ok in
    DispatchQueue.main.async {
        guard ok else { say("PERMISSION DENIED"); exit(2) }
        start()
    }
}
RunLoop.main.run()
