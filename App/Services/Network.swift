import Foundation

enum ServiceError: Error {
    case offline, badKey, missingKey, badLogin, rateLimited, server(Int), badResponse

    var message: String {
        switch self {
        case .offline: L("error_offline")
        case .badKey: L("error_bad_key")
        case .missingKey: L("error_missing_key")
        case .badLogin: L("error_bad_login")
        case .rateLimited: L("error_rate_limited")
        case .server(let code): L("error_server", "\(code)")
        case .badResponse: L("error_bad_response")
        }
    }

    static func text(_ error: Error) -> String { (error as? ServiceError)?.message ?? ServiceError.offline.message }
}

enum Network {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 25
        c.httpMaximumConnectionsPerHost = 8
        return URLSession(configuration: c)
    }()

    /// Retries temporary failures twice. An empty body means "no data".
    static func data(_ request: URLRequest) async throws -> Data {
        var last: Error = ServiceError.offline
        for attempt in 0..<3 {
            if attempt > 0 { try await Task.sleep(for: .seconds(Double(attempt) * 1.5)) }
            do {
                let (data, response) = try await session.data(for: request)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                switch code {
                case 204: return Data()
                case 200..<300: return data
                case 401, 403: throw ServiceError.badKey
                case 404: throw ServiceError.server(404)
                case 429: last = ServiceError.rateLimited
                default: last = ServiceError.server(code)
                }
            } catch let error as ServiceError {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as URLError {
                if error.code == .cancelled { throw CancellationError() }
                last = ServiceError.offline
                if error.code == .notConnectedToInternet { throw last }
            }
        }
        throw last
    }

    static func data(_ url: URL?) async throws -> Data {
        guard let url else { throw ServiceError.badResponse }
        return try await data(URLRequest(url: url))
    }
}
