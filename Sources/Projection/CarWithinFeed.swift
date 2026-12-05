import Foundation
import CoreGraphics

/// Read-only consumer of CarWithin's published browser output. Session callbacks
/// decode on a serial queue; the transmitter takes only the most recent picture.
final class CarWithinFeed: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let frames: CarPlayFrameStore

    init(frames: CarPlayFrameStore) { self.frames = frames; super.init() }
    private var latest: (image: CGImage, time: Date)?
    private var message = "等待 CarWithin 画面"
    private var decoder: NRCarPlayDecoder?
    private var session: URLSession?

    static func endpoint(_ input: String) -> URL? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = trimmed.contains("://") ? trimmed : "http://" + trimmed
        guard var url = URLComponents(string: address),
              let host = url.host, !host.isEmpty,
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              ["", "/", "/video", "/video.h264", "/video.h265"].contains(url.path),
              (1...65535).contains(url.port ?? 80) else { return nil }
        url.path = "/video"
        return url.url
    }

    func start(_ url: URL) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 12 * 3600
        configuration.urlCache = nil
        let callbacks = OperationQueue()
        callbacks.maxConcurrentOperationCount = 1
        callbacks.qualityOfService = .userInitiated
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: callbacks)
        self.session = session
        session.dataTask(with: url).resume()
    }

    func stop() {
        session?.invalidateAndCancel()
        session = nil
    }

    func current(now: Date) -> (CGImage?, String) {
        lock.withLock {
            guard let latest, now.timeIntervalSince(latest.time) <= 5 else {
                return (nil, latest == nil ? message : "CarWithin 画面已超时")
            }
            return (latest.image, message)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        guard let response = response as? HTTPURLResponse, response.statusCode == 200,
              let type = response.mimeType?.lowercased(), ["video/h264", "video/h265"].contains(type),
              let decoder = NRCarPlayDecoder(hevc: type == "video/h265", maximumWidth: 640, maximumHeight: 800) else {
            lock.withLock { message = "地址没有返回 CarWithin 视频" }
            completionHandler(.cancel)
            return
        }
        self.decoder = decoder
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let image = decoder?.decodeChunk(data) else { return }
        frames.publish(image)
        lock.withLock {
            latest = (image, Date())
            message = "CarWithin 画面已接入"
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        decoder = nil
        frames.publish(nil)
        lock.withLock {
            latest = nil
            if (error as? URLError)?.code != .cancelled {
                message = error == nil ? "CarWithin 视频源已结束" : "无法连接 CarWithin 视频源"
            }
        }
    }
}
