import Foundation
import AppKit
import Combine

extension SpaceAPI {

    @objc nonisolated func handleActiveSpaceRequest() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard SpaceManager.isAPIEnabled, !self.accessController.isRestricted else { return }
            DiagnosticEventLog.shared.record(subsystem: "SpaceAPI", level: "info", "handleActiveSpaceRequest")
            self.broadcastCurrentSpace()
        }
    }
    @objc nonisolated func handleSpaceListRequest() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard SpaceManager.isAPIEnabled, !self.accessController.isRestricted else { return }
            DiagnosticEventLog.shared.record(subsystem: "SpaceAPI", level: "info", "handleSpaceListRequest")
            self.broadcastSpaceList()
        }
    }

    @objc nonisolated func handleAPIVersionRequest() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard SpaceManager.isAPIEnabled, !self.accessController.isRestricted else { return }
            DiagnosticEventLog.shared.record(subsystem: "SpaceAPI", level: "info", "handleAPIVersionRequest")
            self.broadcastAPIVersion()
        }
    }

    @objc nonisolated func handleCommandRequest(_ notification: Notification) {
        let userInfo = notification.userInfo ?? [:]
        let requestID = (userInfo["requestID"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? UUID().uuidString
        let command = userInfo["command"] as? String ?? ""
        var arguments: [String: String] = [:]
        var argumentError: String?
        if let argumentsJSON = userInfo["argumentsJSON"] as? String {
            if let data = argumentsJSON.data(using: .utf8),
               let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
                arguments = decoded
            } else {
                argumentError = "Arguments must be a JSON object containing only string values."
            }
        } else if let rawArguments = userInfo["arguments"] {
            if let decoded = rawArguments as? [String: String] {
                arguments = decoded
            } else {
                argumentError = "Arguments must be a dictionary containing only string values."
            }
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            guard SpaceManager.isAPIEnabled, !self.accessController.isRestricted else { return }
            if let argumentError {
                self.postCommandResult(requestID: requestID, error: argumentError)
                return
            }
            do {
                let validatedArguments = try SpaceAPIArgumentValidator.stringArguments(
                    from: .object(arguments.mapValues { .string($0) }),
                    method: command
                )
                guard SpaceAPISensitiveAction.action(method: command, arguments: validatedArguments) == nil else {
                    throw SpaceAPIError.operationFailed("Sensitive actions require an authenticated SpaceAPI connection.")
                }
                let result = try await self.executeCommand(command, arguments: validatedArguments)
                self.postCommandResult(requestID: requestID, result: result)
            } catch {
                self.postCommandResult(requestID: requestID, error: error.localizedDescription)
            }
        }
    }

    @objc nonisolated func handleRPCRequest(_ notification: Notification) {
        let payload = notification.userInfo?[DesktopRenamerAPIContract.payloadKey] as? String
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard SpaceManager.isAPIEnabled, !self.accessController.isRestricted else { return }
            await self.processRPCRequest(payload)
        }
    }

    private func processRPCRequest(_ payload: String?) async {
        guard SpaceManager.isAPIEnabled, !accessController.isRestricted else { return }
        postRPCResponse(await makeRPCResponse(payload, peerIdentity: nil, isSocket: false))
    }

    func processSocketRequest(
        _ payload: String,
        peerIdentity: SpaceAPIPeerIdentity?,
        requestingApplication: SpaceAPIApprovedClient?,
        isRequestActive: @escaping () -> Bool,
        completion: @escaping (String) -> Void
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard SpaceManager.isAPIEnabled else {
                completion(self.encodeResponse(SpaceAPIJSONRPCCodec.errorResponse(
                    id: Self.recoverableRequestID(from: payload),
                    code: SpaceAPIJSONRPCCode.apiDisabled,
                    message: SpaceAPIError.apiDisabled.localizedDescription
                )))
                return
            }
            if !self.accessController.isAuthorized(peerIdentity),
               let requestingApplication,
               let request = try? SpaceAPIJSONRPCCodec.decodeRequest(payload) {
                let requiredAccess = DesktopRenamerAPIContract.definition(for: request.method)?.access
                if request.requestedAccess == .read, requiredAccess == .write {
                    completion(self.encodeResponse(SpaceAPIJSONRPCCodec.errorResponse(
                        id: request.id,
                        code: SpaceAPIJSONRPCCode.permissionDenied,
                        message: "This request declares read-only access, but the method requires write access."
                    )))
                    return
                }
                self.accessController.requestApproval(
                    for: requestingApplication,
                    requestedAccess: request.requestedAccess
                ) { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        let response = await self.makeRPCResponse(
                            payload,
                            peerIdentity: peerIdentity,
                            isSocket: true,
                            clientApplication: requestingApplication,
                            isRequestActive: isRequestActive
                        )
                        completion(self.encodeResponse(response))
                    }
                }
                return
            }

            let response = await self.makeRPCResponse(
                payload,
                peerIdentity: peerIdentity,
                isSocket: true,
                clientApplication: requestingApplication,
                isRequestActive: isRequestActive
            )
            guard self.accessController.isAuthorized(peerIdentity) else {
                completion(self.encodeResponse(SpaceAPIJSONRPCCodec.errorResponse(
                    id: response.id,
                    code: SpaceAPIJSONRPCCode.permissionDenied,
                    message: "SpaceAPI access was revoked."
                )))
                return
            }
            completion(self.encodeResponse(response))
        }
    }

    private func makeRPCResponse(
        _ payload: String?,
        peerIdentity: SpaceAPIPeerIdentity?,
        isSocket: Bool,
        clientApplication: SpaceAPIApprovedClient? = nil,
        isRequestActive: () -> Bool = { true }
    ) async -> SpaceAPIJSONRPCResponse {
        let requesterName = clientApplication?.name ?? (isSocket ? "unidentified peer" : "legacy DNC client")
        let requesterBundleID = clientApplication?.bundleIdentifier.map(DiagnosticText.singleLine) ?? "unknown"
        let identityType: String
        if peerIdentity?.designatedRequirement != nil {
            identityType = "signedRequirement"
        } else if peerIdentity?.codeHash != nil {
            identityType = "adHocCodeHash"
        } else {
            identityType = isSocket ? "unavailable" : "legacyDNC"
        }
        let requesterContext = "\(DiagnosticText.singleLine(requesterName)) bundleID=\(requesterBundleID) identityType=\(identityType)"
        guard let payload else {
            return SpaceAPIJSONRPCCodec.errorResponse(
                id: nil,
                code: SpaceAPIJSONRPCCode.invalidRequest,
                message: "A JSON-RPC payload is required."
            )
        }

        let recoverableRequestID = Self.recoverableRequestID(from: payload)

        let request: SpaceAPIJSONRPCRequest
        do {
            request = try SpaceAPIJSONRPCCodec.decodeRequest(payload)
        } catch let error as SpaceAPIContractError {
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceAPI",
                level: "warning",
                "Rejected structured request: \(error.localizedDescription)"
            )
            return SpaceAPIJSONRPCCodec.errorResponse(
                id: recoverableRequestID,
                code: error.jsonRPCCode,
                message: error.localizedDescription,
                data: error.jsonRPCData
            )
        } catch {
            let nsError = error as NSError
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceAPI",
                level: "warning",
                "Rejected structured request from \(requesterContext) that could not be decoded: \(nsError.domain):\(nsError.code) \(error.localizedDescription)"
            )
            return SpaceAPIJSONRPCCodec.errorResponse(
                id: recoverableRequestID,
                code: SpaceAPIJSONRPCCode.invalidRequest,
                message: "Request could not be validated."
            )
        }

        guard SpaceManager.isAPIEnabled else {
            return SpaceAPIJSONRPCCodec.errorResponse(
                id: request.id,
                code: SpaceAPIError.apiDisabled.jsonRPCCode,
                message: SpaceAPIError.apiDisabled.localizedDescription
            )
        }
        guard isSocket || !accessController.isRestricted,
              !isSocket || accessController.isAuthorized(peerIdentity) else {
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceAPI",
                level: "warning",
                "Denied request from \(requesterContext) method=\(request.method): client is not approved."
            )
            return SpaceAPIJSONRPCCodec.errorResponse(
                id: request.id,
                code: SpaceAPIJSONRPCCode.permissionDenied,
                message: "This app is not approved to use SpaceAPI."
            )
        }

        let requiredAccess = DesktopRenamerAPIContract.definition(for: request.method)?.access ?? .write
        let clientAccess = isSocket
            ? accessController.accessLevel(for: peerIdentity)
            : .fullAccess
        guard clientAccess.allows(requiredAccess) else {
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceAPI",
                level: "warning",
                "Denied request from \(requesterContext) method=\(request.method): required=\(requiredAccess.rawValue), granted=\(clientAccess.rawValue)."
            )
            return SpaceAPIJSONRPCCodec.errorResponse(
                id: request.id,
                code: SpaceAPIJSONRPCCode.permissionDenied,
                message: "This app is approved for read-only SpaceAPI access and cannot perform write operations."
            )
        }

        if isSocket, let clientApplication {
            usageStatistics.record(requestingApplication: clientApplication, access: requiredAccess)
        }

        do {
            if let arguments = try? SpaceAPIArgumentValidator.stringArguments(from: request.params, method: request.method),
               let action = SpaceAPISensitiveAction.action(method: request.method, arguments: arguments) {
                guard isSocket, accessController.authorizeSensitiveAction(
                    action, client: clientApplication, isRequestActive: isRequestActive, prompt: {
                        AppDelegate.shared.statusBarController?.presentSensitiveActionRequest(
                            action: action, client: clientApplication, arguments: arguments
                        ) ?? .deny
                    }
                ) else {
                    return SpaceAPIJSONRPCCodec.errorResponse(
                        id: request.id, code: SpaceAPIJSONRPCCode.permissionDenied,
                        message: "The requested sensitive action was denied."
                    )
                }
                guard isRequestActive() else {
                    return SpaceAPIJSONRPCCodec.errorResponse(
                        id: request.id, code: SpaceAPIJSONRPCCode.operationFailed,
                        message: "The request is no longer active."
                    )
                }
            }
            let result = try await executeRPCMethod(request)
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceAPI",
                level: "info",
                "Completed structured request method=\(request.method) id=\(request.id)"
            )
            return SpaceAPIJSONRPCResponse(id: request.id, result: result)
        } catch let error as SpaceAPIContractError {
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceAPI",
                level: "error",
                "Structured request failed method=\(request.method): \(error.localizedDescription)"
            )
            return SpaceAPIJSONRPCCodec.errorResponse(
                id: request.id,
                code: error.jsonRPCCode,
                message: error.localizedDescription,
                data: error.jsonRPCData(command: request.method)
            )
        } catch let error as SpaceAPIError {
            let nsError = error as NSError
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceAPI",
                level: "error",
                "Structured request failed method=\(request.method) error=\(nsError.domain):\(nsError.code) \(error.localizedDescription)"
            )
            return SpaceAPIJSONRPCCodec.errorResponse(
                id: request.id,
                code: error.jsonRPCCode,
                message: error.localizedDescription,
                data: error.jsonRPCData(command: request.method)
            )
        } catch {
            let nsError = error as NSError
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceAPI",
                level: "error",
                "Structured request failed method=\(request.method) error=\(nsError.domain):\(nsError.code) \(error.localizedDescription)"
            )
            return SpaceAPIJSONRPCCodec.errorResponse(
                id: request.id,
                code: SpaceAPIJSONRPCCode.internalError,
                message: "DesktopRenamer could not complete the request."
            )
        }
    }

    private func encodeResponse(_ response: SpaceAPIJSONRPCResponse) -> String {
        if let payload = try? SpaceAPIJSONRPCCodec.encode(response) { return payload }
        let fallback = SpaceAPIJSONRPCCodec.errorResponse(
            id: response.id,
            code: SpaceAPIJSONRPCCode.internalError,
            message: "DesktopRenamer could not encode the response."
        )
        return (try? SpaceAPIJSONRPCCodec.encode(fallback)) ?? ""
    }

    private static func recoverableRequestID(from payload: String) -> String? {
        guard payload.utf8.count <= DesktopRenamerAPIContract.maxPayloadBytes,
              let data = payload.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let dictionary = object as? [String: Any],
              let id = dictionary["id"] as? String,
              !id.isEmpty else {
            return nil
        }
        return id
    }
}

enum SpaceAPIError: LocalizedError {
    case apiDisabled
    case appUnavailable
    case invalidArgument(String)
    case operationFailed(String)
    case unsupportedCommand(String)

    var errorDescription: String? {
        switch self {
        case .apiDisabled: return "SpaceAPI Disabled"
        case .appUnavailable: return "DesktopRenamer is not ready."
        case .invalidArgument(let message), .operationFailed(let message): return message
        case .unsupportedCommand(let command): return "Unsupported SpaceAPI command: \(command)"
        }
    }
}

private extension SpaceAPIError {
    var jsonRPCCode: Int {
        switch self {
        case .apiDisabled:
            return SpaceAPIJSONRPCCode.apiDisabled
        case .appUnavailable:
            return SpaceAPIJSONRPCCode.appUnavailable
        case .invalidArgument:
            return SpaceAPIJSONRPCCode.invalidParams
        case .operationFailed:
            return SpaceAPIJSONRPCCode.operationFailed
        case .unsupportedCommand:
            return SpaceAPIJSONRPCCode.methodNotFound
        }
    }

    func jsonRPCData(command: String? = nil) -> SpaceAPIErrorData? {
        switch self {
        case .invalidArgument:
            return SpaceAPIErrorData(expected: "valid command parameters", command: command)
        case .operationFailed:
            return command.map { SpaceAPIErrorData(command: $0) }
        case .unsupportedCommand(let command):
            return SpaceAPIErrorData(command: command)
        default:
            return nil
        }
    }
}
