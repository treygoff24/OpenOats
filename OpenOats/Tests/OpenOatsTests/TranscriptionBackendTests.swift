import XCTest
@testable import OpenOatsKit

final class TranscriptionBackendTests: XCTestCase {

    // MARK: - ParakeetBackend

    func testParakeetV2DisplayName() {
        let backend = ParakeetBackend(version: .v2)
        XCTAssertEqual(backend.displayName, "Parakeet TDT v2")
    }

    func testParakeetV3DisplayName() {
        let backend = ParakeetBackend(version: .v3)
        XCTAssertEqual(backend.displayName, "Parakeet TDT v3")
    }

    func testParakeetCheckStatusReturnsNeedsDownloadOrReady() {
        let backend = ParakeetBackend(version: .v3)
        let status = backend.checkStatus()
        switch status {
        case .ready, .needsDownload:
            break
        default:
            XCTFail("Expected .ready or .needsDownload, got \(status)")
        }
    }

    func testParakeetTranscribeWithoutPrepareThrows() async {
        let backend = ParakeetBackend(version: .v3)
        do {
            _ = try await backend.transcribe([0.0, 0.1, 0.2], locale: Locale(identifier: "en-US"))
            XCTFail("Expected error")
        } catch is TranscriptionBackendError {
            // Expected
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    // MARK: - Qwen3Backend

    func testQwen3DisplayName() {
        let backend = Qwen3Backend()
        XCTAssertEqual(backend.displayName, "Qwen3 ASR 0.6B")
    }

    func testQwen3CheckStatusReturnsNeedsDownloadOrReady() {
        let backend = Qwen3Backend()
        let status = backend.checkStatus()
        switch status {
        case .ready, .needsDownload:
            break
        default:
            XCTFail("Expected .ready or .needsDownload, got \(status)")
        }
    }

    func testQwen3TranscribeWithoutPrepareThrows() async {
        let backend = Qwen3Backend()
        do {
            _ = try await backend.transcribe([0.0, 0.1, 0.2], locale: Locale(identifier: "en-US"))
            XCTFail("Expected error")
        } catch is TranscriptionBackendError {
            // Expected
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    // MARK: - Qwen3SidecarBackend

    func testQwen3SidecarDisplayName() {
        let backend = Qwen3SidecarBackend()
        XCTAssertEqual(backend.displayName, "Qwen3 ASR 1.7B")
    }

    func testQwen3SidecarCheckStatusReturnsReady() {
        let backend = Qwen3SidecarBackend()
        switch backend.checkStatus() {
        case .ready:
            break
        case .needsDownload:
            XCTFail("Expected Qwen3 sidecar backend to report ready asset status")
        }
    }

    func testWavEncodingProducesRIFFHeader() {
        let data = WavEncoding.encodeMono16BitPCM(samples: [0.0, 1.0, -1.0])
        XCTAssertEqual(String(data: data.prefix(4), encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: data.subdata(in: 8..<12), encoding: .ascii), "WAVE")
        XCTAssertEqual(String(data: data.subdata(in: 12..<16), encoding: .ascii), "fmt ")
        XCTAssertEqual(String(data: data.subdata(in: 36..<40), encoding: .ascii), "data")
        XCTAssertEqual(data.count, 44 + 6)
    }

    func testQwen3SidecarPrepareAndTranscribe() async throws {
        let recorder = RequestRecorder()
        let session = makeMockSession(recorder: recorder) { request in
            guard let path = request.url?.path else {
                return (makeHTTPResponse(url: request.url, statusCode: 404), Data())
            }

            if path == "/health" {
                return (
                    makeHTTPResponse(url: request.url, statusCode: 200),
                    Data(#"{"ready":true,"modelLoaded":true,"model":"Qwen/Qwen3-ASR-1.7B"}"#.utf8)
                )
            }

            if path == "/transcribe" {
                return (makeHTTPResponse(url: request.url, statusCode: 200), Data(#"{"text":"hello world"}"#.utf8))
            }

            return (makeHTTPResponse(url: request.url, statusCode: 404), Data())
        }

        let backend = Qwen3SidecarBackend(baseURLString: "http://127.0.0.1:51878", session: session)
        try await backend.prepare { _ in }
        let text = try await backend.transcribe([0.0, 0.25, -0.25], locale: Locale(identifier: "en-US"), previousContext: "follow up")
        XCTAssertEqual(text, "hello world")

        XCTAssertEqual(recorder.requests.map { $0.url?.path }, ["/health", "/transcribe"])
        let transcribeRequest = try XCTUnwrap(recorder.requests.last)
        XCTAssertEqual(transcribeRequest.httpMethod, "POST")
        XCTAssertTrue(transcribeRequest.value(forHTTPHeaderField: "Content-Type")?.contains("multipart/form-data") ?? false)
        let body = try XCTUnwrap(recorder.requestBodies.last)
        XCTAssertNotNil(body.range(of: "Content-Disposition: form-data; name=\"language\"".data(using: .utf8)!))
        XCTAssertNotNil(body.range(of: "en-US".data(using: .utf8)!))
        XCTAssertNotNil(body.range(of: "Content-Disposition: form-data; name=\"prompt\"".data(using: .utf8)!))
        XCTAssertNotNil(body.range(of: "follow up".data(using: .utf8)!))
        XCTAssertNotNil(body.range(of: "audio/wav".data(using: .utf8)!))
        XCTAssertNotNil(body.range(of: "RIFF".data(using: .utf8)!))
    }

    func testQwen3SidecarPrepareThrowsActionableErrorWhenUnavailable() async {
        let session = makeMockSession { request in
            let error = URLError(.cannotConnectToHost)
            throw error
        }

        let backend = Qwen3SidecarBackend(baseURLString: "http://127.0.0.1:51878", session: session)
        do {
            try await backend.prepare { _ in }
            XCTFail("Expected sidecar availability error")
        } catch let error as Qwen3SidecarBackendError {
            XCTAssertTrue(error.localizedDescription.contains("Qwen3 ASR sidecar is not reachable"))
            XCTAssertTrue(error.localizedDescription.contains("127.0.0.1:51878"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testQwen3SidecarPrepareRejectsUnexpectedHealthPayload() async {
        let session = makeMockSession { request in
            guard request.url?.path == "/health" else {
                return (makeHTTPResponse(url: request.url, statusCode: 404), Data())
            }
            return (makeHTTPResponse(url: request.url, statusCode: 200), Data(#"{"ok":true}"#.utf8))
        }

        let backend = Qwen3SidecarBackend(baseURLString: "http://127.0.0.1:51878", session: session)
        do {
            try await backend.prepare { _ in }
            XCTFail("Expected invalid health response error")
        } catch let error as Qwen3SidecarBackendError {
            XCTAssertTrue(error.localizedDescription.contains("invalid response"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testQwen3SidecarTranscribeWithoutPrepareThrows() async {
        let backend = Qwen3SidecarBackend(baseURLString: "http://127.0.0.1:51878")
        do {
            _ = try await backend.transcribe([0.0, 0.1], locale: Locale(identifier: "en-US"))
            XCTFail("Expected notPrepared error")
        } catch is TranscriptionBackendError {
            // Expected
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testQwen3SidecarRejectsNonLocalhostURL() async {
        let backend = Qwen3SidecarBackend(baseURLString: "https://example.com")
        do {
            try await backend.prepare { _ in }
            XCTFail("Expected localhost validation error")
        } catch let error as Qwen3SidecarBackendError {
            XCTAssertTrue(error.localizedDescription.contains("must point to localhost"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testQwen3SidecarTranscribeSurfacesServerError() async throws {
        let session = makeMockSession { request in
            guard let path = request.url?.path else {
                return (makeHTTPResponse(url: request.url, statusCode: 404), Data())
            }

            if path == "/health" {
                return (
                    makeHTTPResponse(url: request.url, statusCode: 200),
                    Data(#"{"ready":true,"modelLoaded":true,"model":"Qwen/Qwen3-ASR-1.7B"}"#.utf8)
                )
            }

            if path == "/transcribe" {
                return (makeHTTPResponse(url: request.url, statusCode: 500), Data(#"{"error":"model busy"}"#.utf8))
            }

            return (makeHTTPResponse(url: request.url, statusCode: 404), Data())
        }

        let backend = Qwen3SidecarBackend(baseURLString: "http://127.0.0.1:51878", session: session)
        try await backend.prepare { _ in }

        do {
            _ = try await backend.transcribe([0.0, 0.1], locale: Locale(identifier: "en-US"))
            XCTFail("Expected server error")
        } catch let error as Qwen3SidecarBackendError {
            XCTAssertTrue(error.localizedDescription.contains("HTTP 500"))
            XCTAssertTrue(error.localizedDescription.contains("model busy"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    // MARK: - TranscriptionModel factory

    func testMakeBackendParakeetV2() {
        let backend = TranscriptionModel.parakeetV2.makeBackend()
        XCTAssertEqual(backend.displayName, "Parakeet TDT v2")
    }

    func testMakeBackendParakeetV3() {
        let backend = TranscriptionModel.parakeetV3.makeBackend()
        XCTAssertEqual(backend.displayName, "Parakeet TDT v3")
    }

    func testMakeBackendQwen3() {
        let backend = TranscriptionModel.qwen3ASR06B.makeBackend()
        XCTAssertEqual(backend.displayName, "Qwen3 ASR 0.6B")
    }

    func testMakeBackendQwen3Sidecar() {
        let backend = TranscriptionModel.qwen3ASR17B.makeBackend(qwen3AsrSidecarBaseURL: "http://127.0.0.1:51878")
        XCTAssertEqual(backend.displayName, "Qwen3 ASR 1.7B")
    }

    func testMakeBackendWhisperBase() {
        let backend = TranscriptionModel.whisperBase.makeBackend()
        XCTAssertEqual(backend.displayName, "Whisper Base")
    }

    func testMakeBackendWhisperSmall() {
        let backend = TranscriptionModel.whisperSmall.makeBackend()
        XCTAssertEqual(backend.displayName, "Whisper Small")
    }

    // MARK: - Mock Backend (protocol contract)

    func testMockBackendPrepareSetStatus() async throws {
        let mock = MockTranscriptionBackend()
        let collector = StatusCollector()
        try await mock.prepare { status in
            collector.append(status)
        }
        XCTAssertEqual(collector.statuses, ["Preparing Mock..."])
    }

    func testMockBackendTranscribeAfterPrepare() async throws {
        let mock = MockTranscriptionBackend()
        try await mock.prepare { _ in }
        let text = try await mock.transcribe([1.0, 2.0, 3.0], locale: Locale(identifier: "en-US"))
        XCTAssertEqual(text, "mock transcription")
    }

    func testMockBackendTranscribeWithoutPrepareThrows() async {
        let mock = MockTranscriptionBackend()
        do {
            _ = try await mock.transcribe([1.0], locale: Locale(identifier: "en-US"))
            XCTFail("Expected error")
        } catch is TranscriptionBackendError {
            // Expected: notPrepared
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testMockBackendCheckStatus() {
        let mock = MockTranscriptionBackend()
        XCTAssertEqual(mock.checkStatus(), .ready)
    }

    // MARK: - BackendStatus

    func testBackendStatusEquality() {
        XCTAssertEqual(BackendStatus.ready, BackendStatus.ready)
        XCTAssertNotEqual(BackendStatus.ready, BackendStatus.needsDownload(prompt: "test"))
        XCTAssertEqual(
            BackendStatus.needsDownload(prompt: "a"),
            BackendStatus.needsDownload(prompt: "a")
        )
    }
}

// MARK: - Test Helpers

private final class StatusCollector: @unchecked Sendable {
    var statuses: [String] = []
    func append(_ status: String) { statuses.append(status) }
}

private final class RequestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var requests: [URLRequest] = []
    private(set) var requestBodies: [Data] = []

    func append(_ request: URLRequest, body: Data?) {
        lock.lock()
        requests.append(request)
        requestBodies.append(body ?? Data())
        lock.unlock()
    }
}

private func makeMockSession(
    recorder: RequestRecorder? = nil,
    handler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)
) -> URLSession {
    MockURLProtocol.requestHandler = { request in
        return try handler(request)
    }
    MockURLProtocol.requestRecorder = recorder
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockURLProtocol.self]
    return URLSession(configuration: configuration)
}

private func makeHTTPResponse(url: URL?, statusCode: Int) -> HTTPURLResponse {
    HTTPURLResponse(
        url: url ?? URL(string: "http://127.0.0.1")!,
        statusCode: statusCode,
        httpVersion: "HTTP/1.1",
        headerFields: nil
    )!
}

private final class MockURLProtocol: URLProtocol {
    nonisolated(unsafe) static var requestHandler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    nonisolated(unsafe) static var requestRecorder: RequestRecorder?

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let handler = Self.requestHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        let body = request.httpBody ?? request.httpBodyStream.flatMap { Self.streamData(from: $0) }
        if let recorder = Self.requestRecorder {
            recorder.append(request, body: body)
        }

        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    private static func streamData(from stream: InputStream) -> Data? {
        stream.open()
        defer { stream.close() }

        let bufferSize = 4_096
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: bufferSize)

        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: bufferSize)
            if count < 0 {
                return nil
            }
            if count == 0 {
                break
            }
            data.append(buffer, count: count)
        }

        return data
    }
}

// MARK: - Mock Backend

private final class MockTranscriptionBackend: TranscriptionBackend, @unchecked Sendable {
    let displayName = "Mock"
    private var prepared = false

    func checkStatus() -> BackendStatus { .ready }

    func prepare(onStatus: @Sendable (String) -> Void) async throws {
        onStatus("Preparing Mock...")
        prepared = true
    }

    func transcribe(_ samples: [Float], locale: Locale, previousContext: String? = nil) async throws -> String {
        guard prepared else { throw TranscriptionBackendError.notPrepared }
        return "mock transcription"
    }
}
