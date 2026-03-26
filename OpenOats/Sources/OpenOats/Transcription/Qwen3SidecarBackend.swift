import Foundation

/// Localhost-backed transcription backend for Qwen3 ASR 1.7B.
final class Qwen3SidecarBackend: TranscriptionBackend, @unchecked Sendable {
    let displayName = "Qwen3 ASR 1.7B"

    private let baseURLString: String
    private let session: URLSession
    private var isPrepared = false

    init(
        baseURLString: String = TranscriptionModel.qwen3AsrSidecarDefaultBaseURL,
        session: URLSession = .shared
    ) {
        self.baseURLString = baseURLString
        self.session = session
    }

    func checkStatus() -> BackendStatus {
        .ready
    }

    func prepare(onStatus: @Sendable (String) -> Void) async throws {
        onStatus("Connecting to Qwen3 ASR sidecar...")
        let baseURL = try resolvedBaseURL()
        try await probeHealth(at: baseURL)
        isPrepared = true
    }

    func transcribe(_ samples: [Float], locale: Locale, previousContext: String? = nil) async throws -> String {
        guard isPrepared else {
            throw TranscriptionBackendError.notPrepared
        }

        let baseURL = try resolvedBaseURL()
        let wavData = WavEncoding.encodeMono16BitPCM(samples: samples)
        let language = normalizedLanguageIdentifier(from: locale)
        let prompt = previousContext?.trimmingCharacters(in: .whitespacesAndNewlines)
        let transcribeURL = baseURL.appendingPathComponent("transcribe")

        var request = URLRequest(url: transcribeURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        var form = MultipartFormData()
        if let language, !language.isEmpty {
            form.appendField(name: "language", value: language)
        }
        if let prompt, !prompt.isEmpty {
            form.appendField(name: "prompt", value: prompt)
        }
        form.appendFile(
            name: "file",
            filename: "audio.wav",
            mimeType: "audio/wav",
            data: wavData
        )
        request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = form.finalize()

        do {
            let (data, response) = try await session.data(for: request)
            try validateResponse(response: response, data: data, endpoint: "transcribe", baseURL: baseURL)
            let transcript: TranscriptResponse
            do {
                transcript = try JSONDecoder().decode(TranscriptResponse.self, from: data)
            } catch {
                throw Qwen3SidecarBackendError.invalidResponse(endpoint: "transcribe")
            }
            return transcript.text.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch let error as Qwen3SidecarBackendError {
            throw error
        } catch {
            throw Qwen3SidecarBackendError.unavailable(baseURL: baseURL.absoluteString, underlying: error)
        }
    }

    func clearModelCache() {}

    // MARK: - Health

    private func probeHealth(at baseURL: URL) async throws {
        var request = URLRequest(url: baseURL.appendingPathComponent("health"))
        request.httpMethod = "GET"
        request.timeoutInterval = 5
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await session.data(for: request)
            try validateResponse(response: response, data: data, endpoint: "health", baseURL: baseURL)
        } catch let error as Qwen3SidecarBackendError {
            throw error
        } catch {
            throw Qwen3SidecarBackendError.unavailable(baseURL: baseURL.absoluteString, underlying: error)
        }
    }

    private func validateResponse(response: URLResponse, data: Data, endpoint: String, baseURL: URL) throws {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw Qwen3SidecarBackendError.invalidResponse(endpoint: endpoint)
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            let message = Self.errorMessage(from: data)
            throw Qwen3SidecarBackendError.serverError(
                statusCode: httpResponse.statusCode,
                endpoint: endpoint,
                message: message,
                baseURL: baseURL.absoluteString
            )
        }

        if endpoint == "health" {
            let health: HealthResponse
            do {
                health = try JSONDecoder().decode(HealthResponse.self, from: data)
            } catch {
                throw Qwen3SidecarBackendError.invalidResponse(endpoint: endpoint)
            }

            if !health.ready || !health.modelLoaded {
                throw Qwen3SidecarBackendError.unavailable(baseURL: baseURL.absoluteString)
            }

            if let status = health.status?.lowercased(),
               !status.isEmpty,
               status != "ready",
               status != "ok",
               status != "healthy" {
                throw Qwen3SidecarBackendError.unavailable(baseURL: baseURL.absoluteString)
            }

            if health.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw Qwen3SidecarBackendError.invalidResponse(endpoint: endpoint)
            }
        }
    }

    private func resolvedBaseURL() throws -> URL {
        let trimmed = baseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme != nil, url.host != nil else {
            throw Qwen3SidecarBackendError.invalidBaseURL(baseURLString)
        }
        let allowedHosts = Set(["127.0.0.1", "localhost", "::1"])
        guard let host = url.host?.lowercased(), allowedHosts.contains(host) else {
            throw Qwen3SidecarBackendError.nonLocalhostURL(baseURLString)
        }
        return url
    }

    private func normalizedLanguageIdentifier(from locale: Locale) -> String? {
        let identifier = locale.identifier.replacingOccurrences(of: "_", with: "-")
        return identifier.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func errorMessage(from data: Data) -> String? {
        guard let payload = try? JSONDecoder().decode(ErrorResponse.self, from: data) else {
            return nil
        }
        return payload.error.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Codable Payloads

    private struct HealthResponse: Decodable {
        let ready: Bool
        let status: String?
        let modelLoaded: Bool
        let model: String
    }

    private struct TranscriptResponse: Decodable {
        let text: String
    }

    private struct ErrorResponse: Decodable {
        let error: String
    }

    // MARK: - Multipart

    private struct MultipartFormData {
        let boundary = "Boundary-\(UUID().uuidString)"
        private var body = Data()

        var contentType: String {
            "multipart/form-data; boundary=\(boundary)"
        }

        mutating func appendField(name: String, value: String) {
            appendString("--\(boundary)\r\n")
            appendString("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
            appendString("\(value)\r\n")
        }

        mutating func appendFile(name: String, filename: String, mimeType: String, data: Data) {
            appendString("--\(boundary)\r\n")
            appendString("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n")
            appendString("Content-Type: \(mimeType)\r\n\r\n")
            body.append(data)
            appendString("\r\n")
        }

        func finalize() -> Data {
            var finalBody = body
            finalBody.appendString("--\(boundary)--\r\n")
            return finalBody
        }

        private mutating func appendString(_ string: String) {
            body.appendString(string)
        }
    }
}

// MARK: - Data Helpers

private extension Data {
    mutating func appendString(_ string: String) {
        append(contentsOf: string.utf8)
    }
}

enum Qwen3SidecarBackendError: LocalizedError {
    case invalidBaseURL(String)
    case nonLocalhostURL(String)
    case unavailable(baseURL: String, underlying: Error? = nil)
    case serverError(statusCode: Int, endpoint: String, message: String?, baseURL: String)
    case invalidResponse(endpoint: String)

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL(let raw):
            return "Qwen3 ASR sidecar URL is invalid: \(raw). Use a URL like http://127.0.0.1:51878."
        case .nonLocalhostURL(let raw):
            return "Qwen3 ASR sidecar URL must point to localhost: \(raw). Use a URL like http://127.0.0.1:51878."
        case .unavailable(let baseURL, let underlying):
            if let underlying {
                return "Qwen3 ASR sidecar is not reachable at \(baseURL). Start the local sidecar, then try again. (\(underlying.localizedDescription))"
            }
            return "Qwen3 ASR sidecar is not reachable at \(baseURL). Start the local sidecar, then try again."
        case .serverError(let statusCode, let endpoint, let message, let baseURL):
            if let message, !message.isEmpty {
                return "Qwen3 ASR sidecar returned HTTP \(statusCode) from /\(endpoint) at \(baseURL): \(message)"
            }
            return "Qwen3 ASR sidecar returned HTTP \(statusCode) from /\(endpoint) at \(baseURL)."
        case .invalidResponse(let endpoint):
            return "Qwen3 ASR sidecar returned an invalid response from /\(endpoint)."
        }
    }
}
