//
//  RawCustomerRequestAPI.swift
//
//  Licensed under the Apache License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License.
//  You may obtain a copy of the License at
//
//  http://www.apache.org/licenses/LICENSE-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
//  See the License for the specific language governing permissions and
//  limitations under the License.
//

import Foundation

// MARK: - Models

enum RawAction: Equatable {
    case onFilePayout(scopeID: String)
    case onFilePayment(scopeID: String)
    case oneTimePayment(scopeID: String, amountCents: UInt, currency: String)
    case customerProfileSharing(scopeID: String)

    var displayName: String {
        switch self {
        case .onFilePayout: return "ON_FILE_PAYOUT"
        case .onFilePayment: return "ON_FILE_PAYMENT"
        case .oneTimePayment: return "ONE_TIME_PAYMENT"
        case .customerProfileSharing: return "CUSTOMER_PROFILE_SHARING"
        }
    }

    fileprivate var jsonBody: [String: Any] {
        switch self {
        case .onFilePayout(let scopeID):
            return ["type": "ON_FILE_PAYOUT", "scope_id": scopeID]
        case .onFilePayment(let scopeID):
            return ["type": "ON_FILE_PAYMENT", "scope_id": scopeID]
        case .oneTimePayment(let scopeID, let amount, let currency):
            return [
                "type": "ONE_TIME_PAYMENT",
                "scope_id": scopeID,
                "amount": amount,
                "currency": currency,
            ]
        case .customerProfileSharing(let scopeID):
            return ["type": "CUSTOMER_PROFILE_SHARING", "scope_id": scopeID]
        }
    }
}

enum RawChannel: String {
    case ONLINE
    case IN_APP
    case IN_PERSON
}

struct RawCustomerRequest: Decodable {
    struct AuthFlowTriggers: Decodable {
        let qr_code_image_url: URL?
        let qr_code_svg_url: URL?
        let mobile_url: URL?
        let refreshes_at: String?
    }

    struct Action: Decodable {
        let type: String
        let scope_id: String?
        let account_reference_id: String?
    }

    struct Grant: Decodable {
        let id: String
        let status: String
        let type: String?
        let action: Action?
        let channel: String?
        let customer_id: String?
        let request_id: String?
        let expires_at: String?
        let created_at: String?
        let updated_at: String?
    }

    struct CustomerProfile: Decodable {
        let id: String?
        let cashtag: String?
    }

    struct RequesterProfile: Decodable {
        let name: String?
        let logo_url: URL?
    }

    let id: String
    let status: String                  // PENDING | PROCESSING | APPROVED | DECLINED
    let actions: [Action]
    let auth_flow_triggers: AuthFlowTriggers?
    let grants: [Grant]?
    let customer_profile: CustomerProfile?
    let requester_profile: RequesterProfile?
    let redirect_url: String?
    let channel: String?
}

private struct RawEnvelope: Decodable {
    let request: RawCustomerRequest
}

// MARK: - Errors

enum RawCustomerRequestError: Error, LocalizedError {
    case invalidURL
    case http(statusCode: Int, body: String)
    case decoding(Error)
    case transport(Error)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid URL."
        case .http(let code, let body): return "HTTP \(code): \(body)"
        case .decoding(let err): return "Decoding error: \(err.localizedDescription)"
        case .transport(let err): return "Network error: \(err.localizedDescription)"
        }
    }
}

// MARK: - Client

final class RawCustomerRequestAPI {

    /// Reuses the public PayKit demo client identifier.
    static let sandboxClientID = CartViewController.sandboxClientID

    /// Reuses the public PayKit demo brand identifier (a sandbox brand).
    static let sandboxBrandID = CartViewController.sandboxBrandID

    /// Sandbox base URL; matches `CashAppPay.Endpoint.sandbox.baseURL` from PayKit.
    static let sandboxBaseURL = URL(string: "https://sandbox.api.cash.app/")!

    private let baseURL: URL
    private let clientID: String
    private let session: URLSession

    init(baseURL: URL = RawCustomerRequestAPI.sandboxBaseURL,
         clientID: String = RawCustomerRequestAPI.sandboxClientID,
         session: URLSession = .shared) {
        self.baseURL = baseURL
        self.clientID = clientID
        self.session = session
    }

    // MARK: Create

    /// Returns a tuple of (parsed customer request, the JSON body that was sent).
    /// The JSON body is exposed so the demo can show the exact payload.
    func createRequest(actions: [RawAction],
                       channel: RawChannel,
                       redirectURL: URL?,
                       referenceID: String? = nil) async throws -> (request: RawCustomerRequest, sentBody: [String: Any]) {
        var inner: [String: Any] = [
            "actions": actions.map(\.jsonBody),
            "channel": channel.rawValue,
        ]
        if let redirectURL { inner["redirect_url"] = redirectURL.absoluteString }
        if let referenceID { inner["reference_id"] = referenceID }

        let body: [String: Any] = [
            "idempotency_key": UUID().uuidString,
            "request": inner,
        ]

        let request = try makeRequest(path: "customer-request/v1/requests", method: "POST", body: body)
        let parsed: RawEnvelope = try await send(request)
        return (parsed.request, body)
    }

    // MARK: Get

    func getRequest(id: String) async throws -> RawCustomerRequest {
        let request = try makeRequest(path: "customer-request/v1/requests/\(id)", method: "GET", body: nil)
        let parsed: RawEnvelope = try await send(request)
        return parsed.request
    }

    /// Polls `getRequest` every `pollInterval` seconds until the request reaches a
    /// terminal status (`APPROVED` or `DECLINED`) or `timeout` elapses.
    /// Returns the final RawCustomerRequest.
    func pollUntilTerminal(id: String,
                           pollInterval: TimeInterval = 2,
                           timeout: TimeInterval = 120) async throws -> RawCustomerRequest {
        let deadline = Date().addingTimeInterval(timeout)
        let intervalNs = UInt64(pollInterval * 1_000_000_000)
        while !Task.isCancelled, Date() < deadline {
            try await Task.sleep(nanoseconds: intervalNs)
            do {
                let updated = try await getRequest(id: id)
                if updated.status == "APPROVED" || updated.status == "DECLINED" {
                    return updated
                }
            } catch {
                // Swallow transient errors and retry until timeout.
            }
        }
        throw RawCustomerRequestError.transport(NSError(
            domain: "Demo", code: -1,
            userInfo: [NSLocalizedDescriptionKey: "Timed out waiting for approval."]))
    }

    // MARK: Internals

    private func makeRequest(path: String, method: String, body: [String: Any]?) throws -> URLRequest {
        guard let url = URL(string: path, relativeTo: baseURL) else {
            throw RawCustomerRequestError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Client \(clientID)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        }
        return req
    }

    private func send<T: Decodable>(_ request: URLRequest) async throws -> T {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw RawCustomerRequestError.http(statusCode: -1, body: "")
            }
            if !(200..<300).contains(http.statusCode) {
                let body = String(data: data, encoding: .utf8) ?? ""
                throw RawCustomerRequestError.http(statusCode: http.statusCode, body: body)
            }
            do {
                return try JSONDecoder().decode(T.self, from: data)
            } catch {
                throw RawCustomerRequestError.decoding(error)
            }
        } catch let err as RawCustomerRequestError {
            throw err
        } catch {
            throw RawCustomerRequestError.transport(error)
        }
    }
}

// MARK: - JSON helpers

enum JSON {
    /// Pretty-prints any JSON-serializable value as a UTF-8 string.
    static func pretty(_ value: Any) -> String {
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value,
                                                     options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            return String(describing: value)
        }
        return str
    }
}
