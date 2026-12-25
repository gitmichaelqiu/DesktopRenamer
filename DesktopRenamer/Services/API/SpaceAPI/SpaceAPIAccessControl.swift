import AppKit
import Combine
import Foundation
import Security

/// Keeps the allowlist in the app's private Data Protection Keychain access group.
/// Authentication reads a lock-protected in-memory snapshot and never trusts peer-supplied
/// process IDs, bundle identifiers, or paths.
final class SpaceAPIAccessController: ObservableObject {
    private struct PendingApproval {
        let client: SpaceAPIApprovedClient
        var requestedAccess: SpaceAPIRequestAccess?
        var completions: [() -> Void]
    }

    @Published private(set) var isRestrictedForSettings = true
    @Published private(set) var approvedClients: [SpaceAPIApprovedClient] = []
    @Published private(set) var pendingApprovalRequest: SpaceAPIApprovalPrompt?
    @Published private(set) var errorMessage: String?
    @Published private(set) var canRepairPolicy = false

    @MainActor var policyDidChange: (@MainActor () -> Void)?
    var accessRequestDidArrive: (() -> Void)?

    private let lock = NSLock()
    private var policy = SpaceAPIAccessPolicy()
    private var isStoreUsable = true
    private var pendingApprovals: [String: PendingApproval] = [:]
    private var pendingApprovalOrder: [String] = []
    private var pendingApprovalIDs = Set<String>()
    private var deniedRequestUntil: [String: Date] = [:]
    @MainActor private var isPresentingSensitivePrompt = false

    private let maximumPendingApplications = 2
    private let maximumPendingRequestsPerApp = 8
    private let deniedRequestCooldown: TimeInterval = 300

    private static let keychainService = "dev.mqiu.DesktopRenamer.SpaceAPI"
    private static let keychainAccount = "access-policy-v1"

    init() {
        do {
            if let storedPolicy = try Self.readPolicy() {
                policy = storedPolicy
                isRestrictedForSettings = storedPolicy.isRestricted
                approvedClients = storedPolicy.approvedClients
            }
        } catch {
            isStoreUsable = false
            policy = SpaceAPIAccessPolicy(isRestricted: true)
            isRestrictedForSettings = true
            canRepairPolicy = true
            errorMessage = error.localizedDescription
            Self.recordPolicyFailure(error, operation: "read")
        }
    }

    var isRestricted: Bool {
        lock.lock()
        defer { lock.unlock() }
        return policy.isRestricted
    }

    var isAppleScriptRestricted: Bool {
        lock.lock()
        defer { lock.unlock() }
        return policy.isRestricted
    }

    @MainActor
    var diagnosticSummary: String {
        let snapshot = policySnapshot()
        var summary = "policyStoreUsable: \(snapshot.storeAvailable)\n"
        summary += "accessRestricted: \(snapshot.policy.isRestricted)\n"
        summary += "appleScriptAccessRestricted: \(snapshot.policy.isRestricted)\n"
        summary += "approvedClientCount: \(snapshot.policy.approvedClients.count)\n"
        for client in snapshot.policy.approvedClients {
            let name = DiagnosticText.singleLine(client.name)
            let bundleID = client.bundleIdentifier.map(DiagnosticText.singleLine) ?? "unknown"
            let identityType: String
            if client.designatedRequirement != nil {
                identityType = "signedRequirement"
            } else if client.codeHash != nil {
                identityType = "adHocCodeHash"
            } else {
                identityType = "unavailable"
            }
            summary += "  approvedClient: \(name) bundleID=\(bundleID) identityType=\(identityType) access=\(client.accessLevel.rawValue)\n"
        }
        summary += "pendingApprovalCount: \(pendingApprovals.count)\n"
        if let request = pendingApprovalRequest {
            summary += "currentApprovalRequest: \(DiagnosticText.singleLine(request.client.name)) requestedAccess=\(request.requestedAccess?.rawValue ?? "unspecified")\n"
        } else {
            summary += "currentApprovalRequest: nil\n"
        }
        summary += "canRepairPolicy: \(canRepairPolicy)\n"
        summary += "policyError: \(errorMessage.map(DiagnosticText.singleLine) ?? "nil")\n"
        return summary
    }

    func isAuthorized(_ identity: SpaceAPIPeerIdentity?) -> Bool {
        let snapshot = policySnapshot()
        return SpaceAPIAuthorization.isAuthorized(identity, restricted: snapshot.policy.isRestricted,
                                                   approvedClients: snapshot.policy.approvedClients,
                                                   storeAvailable: snapshot.storeAvailable)
    }

    func accessLevel(for identity: SpaceAPIPeerIdentity?) -> SpaceAPIClientAccessLevel {
        let snapshot = policySnapshot()
        return SpaceAPIAuthorization.accessLevel(
            for: identity,
            restricted: snapshot.policy.isRestricted,
            approvedClients: snapshot.policy.approvedClients,
            storeAvailable: snapshot.storeAvailable
        )
    }

    func authorizedRecipients<Client>(
        from clients: [Client],
        identity: (Client) -> SpaceAPIPeerIdentity?
    ) -> [Client] {
        let snapshot = policySnapshot()
        return SpaceAPIAuthorization.authorizedRecipients(
            from: clients,
            identity: identity,
            restricted: snapshot.policy.isRestricted,
            approvedClients: snapshot.policy.approvedClients,
            storeAvailable: snapshot.storeAvailable
        )
    }

    @MainActor
    func setRestricted(_ isRestricted: Bool) {
        var updated = currentPolicy()
        updated.isRestricted = isRestricted
        guard persistAndApply(updated) else { return }
        DiagnosticEventLog.shared.record(
            subsystem: "SpaceAPI.Access",
            level: "info",
            "Access restriction set to \(isRestricted)."
        )
        if !isRestricted {
            finishPendingApprovalsForUnrestrictedMode()
        }
    }

    @MainActor
    func appleScriptDenialReason(
        for authenticatedClient: SpaceAPIAuthenticatedClient?,
        requiredAccess: SpaceAPIRequestAccess,
        requestApproval: (SpaceAPIApprovedClient) -> SpaceAPIClientAccessLevel?
    ) -> String? {
        let snapshot = policySnapshot()
        guard snapshot.storeAvailable else {
            return NSLocalizedString(
                "The AppleScript access policy could not be verified. Access remains restricted.",
                comment: ""
            )
        }
        guard snapshot.policy.isRestricted else { return nil }
        guard let authenticatedClient else {
            return NSLocalizedString(
                "The calling app could not be verified. AppleScript access remains restricted.",
                comment: ""
            )
        }

        if let approvedClient = SpaceAPIAuthorization.approvedClient(
            for: authenticatedClient.peerIdentity,
            in: snapshot.policy.approvedClients
        ), approvedClient.accessLevel != .ask {
            return Self.denialReason(for: approvedClient.accessLevel, requiredAccess: requiredAccess)
        }

        guard let requestingApplication = authenticatedClient.application else {
            return NSLocalizedString(
                "The calling app could not be identified. AppleScript access remains restricted.",
                comment: ""
            )
        }
        guard let chosenAccess = requestApproval(requestingApplication) else {
            return NSLocalizedString("AppleScript access was not approved.", comment: "")
        }

        var approvedClient = requestingApplication
        approvedClient.accessLevel = chosenAccess
        var updated = currentPolicy()
        if let existing = updated.approvedClients.first(where: { $0.id == approvedClient.id }) {
            approvedClient.closeWindowsPermission = existing.closeWindowsPermission
            approvedClient.closeSpacesPermission = existing.closeSpacesPermission
        }
        updated.approvedClients.removeAll { $0.id == approvedClient.id }
        updated.approvedClients.append(approvedClient)
        updated.approvedClients.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        guard persistAndApply(updated) else {
            return NSLocalizedString(
                "The AppleScript access decision could not be saved. Access remains restricted.",
                comment: ""
            )
        }

        DiagnosticEventLog.shared.record(
            subsystem: "AppleScript.Access",
            level: chosenAccess == .noAccess ? "warning" : "info",
            "Access request for \(approvedClient.name) resolved as \(chosenAccess.rawValue)."
        )
        return Self.denialReason(for: chosenAccess, requiredAccess: requiredAccess)
    }

    @MainActor
    func approveApplication(at url: URL) {
        do {
            var client = try Self.approvedClient(at: url)
            var updated = currentPolicy()
            if let existing = updated.approvedClients.first(where: { $0.id == client.id }) {
                client.accessLevel = existing.accessLevel == .ask ? .readOnly : existing.accessLevel
                client.closeWindowsPermission = existing.closeWindowsPermission
                client.closeSpacesPermission = existing.closeSpacesPermission
            }
            updated.approvedClients.removeAll { $0.id == client.id }
            updated.approvedClients.append(client)
            updated.approvedClients.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            if persistAndApply(updated) {
                DiagnosticEventLog.shared.record(
                    subsystem: "SpaceAPI.Access",
                    level: "info",
                    "Approved application \(client.name) with access=\(client.accessLevel.rawValue)."
                )
                if pendingApprovalRequest?.client.id == client.id {
                    finishPendingApproval(with: client.accessLevel, persistApproval: false)
                }
            }
        } catch {
            errorMessage = error.localizedDescription
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceAPI.Access",
                level: "error",
                "Could not approve selected application: \(error.localizedDescription)"
            )
        }
    }

    @MainActor
    func revokeClient(id: String) {
        var updated = currentPolicy()
        let clientName = updated.approvedClients.first(where: { $0.id == id })?.name ?? "unknown"
        updated.approvedClients.removeAll { $0.id == id }
        if persistAndApply(updated) {
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceAPI.Access",
                level: "info",
                "Revoked application \(clientName)."
            )
        }
    }

    @MainActor
    func setAccessLevel(forClientID id: String, to accessLevel: SpaceAPIClientAccessLevel) {
        var updated = currentPolicy()
        guard let index = updated.approvedClients.firstIndex(where: { $0.id == id }) else { return }
        updated.approvedClients[index].accessLevel = accessLevel
        if persistAndApply(updated) {
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceAPI.Access",
                level: "info",
                "Changed access for \(updated.approvedClients[index].name) to \(accessLevel.rawValue)."
            )
        }
    }

    @MainActor
    func setSensitivePermission(_ permission: SpaceAPISensitivePermission, for action: SpaceAPISensitiveAction, clientID: String) {
        var updated = currentPolicy()
        guard let index = updated.approvedClients.firstIndex(where: { $0.id == clientID }) else { return }
        updated.approvedClients[index].setPermission(permission, for: action)
        _ = persistAndApply(updated)
    }

    /// The client must come from a verified transport identity.
    @MainActor
    func authorizeSensitiveAction(
        _ action: SpaceAPISensitiveAction,
        client: SpaceAPIApprovedClient?,
        isRequestActive: () -> Bool = { true },
        prompt: () -> SpaceAPISensitiveDecision
    ) -> Bool {
        guard isRequestActive(), let client else { return false }
        let identity = Self.peerIdentity(for: client)
        guard identity.designatedRequirement != nil || identity.codeHash != nil else { return false }
        func authorizedClient() -> (Bool, SpaceAPIApprovedClient?) {
            let snapshot = policySnapshot()
            let approved = SpaceAPIAuthorization.approvedClient(for: identity, in: snapshot.policy.approvedClients)
            let hasWrite = !snapshot.policy.isRestricted || approved?.accessLevel == .fullAccess
            return (SpaceManager.isAPIEnabled && snapshot.storeAvailable && hasWrite, approved)
        }
        let (canWrite, approved) = authorizedClient()
        guard canWrite else { return false }
        switch approved?.permission(for: action) ?? .ask {
        case .allow: return true
        case .deny: return false
        case .ask: break
        }
        guard !isPresentingSensitivePrompt else { return false }
        isPresentingSensitivePrompt = true
        defer { isPresentingSensitivePrompt = false }
        let decision = prompt()
        let (stillCanWrite, current) = authorizedClient()
        guard isRequestActive(), stillCanWrite,
              (current?.permission(for: action) ?? .ask) == .ask else { return false }
        switch decision {
        case .allow: return true
        case .deny: return false
        case .alwaysAllow, .alwaysDeny:
            var updated = currentPolicy()
            var entry = current ?? client
            if current == nil { entry.accessLevel = .ask }
            entry.setPermission(decision == .alwaysAllow ? .allow : .deny, for: action)
            updated.approvedClients.removeAll { $0.id == entry.id }
            updated.approvedClients.append(entry)
            guard persistAndApply(updated) else { return false }
            return decision == .alwaysAllow
        }
    }

    @MainActor
    func requestApproval(
        for client: SpaceAPIApprovedClient,
        requestedAccess: SpaceAPIRequestAccess?,
        completion: @escaping () -> Void
    ) {
        DiagnosticEventLog.shared.record(
            subsystem: "SpaceAPI.Access",
            level: "info",
            "Access requested by \(client.name); requestedAccess=\(requestedAccess?.rawValue ?? "unspecified")."
        )
        guard isRestrictedForSettings else {
            completion()
            return
        }

        if currentPolicy().approvedClients.contains(where: { $0.id == client.id && $0.accessLevel == .noAccess }) {
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceAPI.Access",
                level: "warning",
                "Ignored access request from \(client.name): access is explicitly denied."
            )
            completion()
            return
        }

        let now = Date()
        deniedRequestUntil = deniedRequestUntil.filter { $0.value > now }
        if deniedRequestUntil[client.id] != nil {
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceAPI.Access",
                level: "warning",
                "Ignored access request from \(client.name): denial cooldown is active."
            )
            completion()
            return
        }

        if var pending = pendingApprovals[client.id] {
            guard pending.completions.count < maximumPendingRequestsPerApp else {
                DiagnosticEventLog.shared.record(
                    subsystem: "SpaceAPI.Access",
                    level: "warning",
                    "Ignored access request from \(client.name): per-app pending request limit reached."
                )
                completion()
                return
            }
            pending.requestedAccess = Self.combinedRequestedAccess(pending.requestedAccess, requestedAccess)
            pending.completions.append(completion)
            pendingApprovals[client.id] = pending
            if pendingApprovalRequest?.id == client.id {
                pendingApprovalRequest = SpaceAPIApprovalPrompt(
                    client: client,
                    requestedAccess: pending.requestedAccess
                )
            }
            return
        }

        guard pendingApprovals.count < maximumPendingApplications else {
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceAPI.Access",
                level: "warning",
                "Ignored access request from \(client.name): pending application limit reached."
            )
            completion()
            return
        }

        pendingApprovals[client.id] = PendingApproval(
            client: client,
            requestedAccess: requestedAccess,
            completions: [completion]
        )
        pendingApprovalOrder.append(client.id)
        lock.lock()
        pendingApprovalIDs.insert(client.id)
        lock.unlock()
        showNextPendingApproval()
    }

    @MainActor
    func resolvePendingApproval(with accessLevel: SpaceAPIClientAccessLevel?) {
        finishPendingApproval(with: accessLevel)
    }

    @MainActor
    func cancelPendingApprovals() {
        guard !pendingApprovals.isEmpty else { return }
        pendingApprovalRequest = nil
        let completions = pendingApprovals.values.flatMap(\.completions)
        pendingApprovals.removeAll()
        pendingApprovalOrder.removeAll()
        lock.lock()
        pendingApprovalIDs.removeAll()
        lock.unlock()
        completions.forEach { $0() }
    }

    func isPendingApproval(for identity: SpaceAPIPeerIdentity?) -> Bool {
        guard let identity, let id = Self.clientIdentifier(for: identity) else { return false }
        lock.lock()
        defer { lock.unlock() }
        return pendingApprovalIDs.contains(id)
    }

    @MainActor
    func repairUnreadablePolicy() {
        let replacement = SpaceAPIAccessPolicy(isRestricted: true)
        do {
            try Self.deleteStoredPolicy()
            try Self.writePolicy(replacement)
            lock.lock()
            policy = replacement
            isStoreUsable = true
            lock.unlock()
            isRestrictedForSettings = true
            approvedClients = []
            canRepairPolicy = false
            errorMessage = nil
            policyDidChange?()
            DiagnosticEventLog.shared.record(
                subsystem: "SpaceAPI",
                level: "warning",
                "Replaced an unreadable access policy with a restricted policy and no approved clients."
            )
        } catch {
            failClosed(after: error)
        }
    }

    private func currentPolicy() -> SpaceAPIAccessPolicy {
        lock.lock()
        defer { lock.unlock() }
        return policy
    }

    private func policySnapshot() -> (policy: SpaceAPIAccessPolicy, storeAvailable: Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (policy, isStoreUsable)
    }

    @MainActor
    @discardableResult
    private func persistAndApply(
        _ updated: SpaceAPIAccessPolicy,
        notifyPolicyChange: Bool = true
    ) -> Bool {
        do {
            try Self.writePolicy(updated)
            lock.lock()
            policy = updated
            isStoreUsable = true
            lock.unlock()
            isRestrictedForSettings = updated.isRestricted
            approvedClients = updated.approvedClients
            canRepairPolicy = false
            errorMessage = nil
            if notifyPolicyChange {
                policyDidChange?()
            }
            return true
        } catch {
            failClosed(after: error, notifyPolicyChange: notifyPolicyChange)
            return false
        }
    }

    @MainActor
    private func finishPendingApproval(
        with accessLevel: SpaceAPIClientAccessLevel?,
        persistApproval: Bool = true,
        applyCooldown: Bool = true
    ) {
        guard let prompt = pendingApprovalRequest,
              let pending = pendingApprovals.removeValue(forKey: prompt.id) else { return }
        let client = prompt.client
        pendingApprovalRequest = nil
        pendingApprovalOrder.removeAll { $0 == client.id }
        lock.lock()
        pendingApprovalIDs.remove(client.id)
        lock.unlock()

        var selectionWasPersisted = false
        if let accessLevel, persistApproval {
            var approvedClient = client
            approvedClient.accessLevel = accessLevel
            var updated = currentPolicy()
            if let existing = updated.approvedClients.first(where: { $0.id == client.id }) {
                approvedClient.closeWindowsPermission = existing.closeWindowsPermission
                approvedClient.closeSpacesPermission = existing.closeSpacesPermission
            }
            updated.approvedClients.removeAll { $0.id == client.id }
            updated.approvedClients.append(approvedClient)
            updated.approvedClients.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            // Let the denied request send its permission error before the server closes its socket.
            selectionWasPersisted = persistAndApply(
                updated,
                notifyPolicyChange: accessLevel != .noAccess
            )
        } else if let accessLevel {
            selectionWasPersisted = self.accessLevel(for: Self.peerIdentity(for: client)) == accessLevel
        }

        if !selectionWasPersisted, applyCooldown {
            deniedRequestUntil[client.id] = Date().addingTimeInterval(deniedRequestCooldown)
        }

        DiagnosticEventLog.shared.record(
            subsystem: "SpaceAPI.Access",
            level: selectionWasPersisted ? "info" : "warning",
            "Access request for \(client.name) resolved as \(accessLevel?.rawValue ?? "denied"); persisted=\(selectionWasPersisted)."
        )

        pending.completions.forEach { $0() }
        showNextPendingApproval()
    }

    @MainActor
    private func showNextPendingApproval() {
        guard pendingApprovalRequest == nil else { return }

        while let id = pendingApprovalOrder.first, let pending = pendingApprovals[id] {
            if isAuthorized(Self.peerIdentity(for: pending.client)) {
                pendingApprovalOrder.removeFirst()
                pendingApprovals.removeValue(forKey: id)
                lock.lock()
                pendingApprovalIDs.remove(id)
                lock.unlock()
                pending.completions.forEach { $0() }
                continue
            }

            pendingApprovalRequest = SpaceAPIApprovalPrompt(
                client: pending.client,
                requestedAccess: pending.requestedAccess
            )
            accessRequestDidArrive?()
            return
        }
    }

    @MainActor
    private func finishPendingApprovalsForUnrestrictedMode() {
        pendingApprovalRequest = nil
        let completions = pendingApprovals.values.flatMap(\.completions)
        pendingApprovals.removeAll()
        pendingApprovalOrder.removeAll()
        lock.lock()
        pendingApprovalIDs.removeAll()
        lock.unlock()
        completions.forEach { $0() }
    }

    private func accessLevel(for identity: SpaceAPIPeerIdentity) -> SpaceAPIClientAccessLevel {
        accessLevel(for: Optional(identity))
    }

    private static func denialReason(
        for accessLevel: SpaceAPIClientAccessLevel,
        requiredAccess: SpaceAPIRequestAccess
    ) -> String? {
        guard accessLevel != .noAccess else {
            return NSLocalizedString("This app is not allowed to use AppleScript with DesktopRenamer.", comment: "")
        }
        guard accessLevel.allows(requiredAccess) else {
            return NSLocalizedString("This app is not allowed to make changes using AppleScript.", comment: "")
        }
        return nil
    }

    private static func peerIdentity(for client: SpaceAPIApprovedClient) -> SpaceAPIPeerIdentity {
        SpaceAPIPeerIdentity(designatedRequirement: client.designatedRequirement, codeHash: client.codeHash)
    }

    private static func combinedRequestedAccess(
        _ current: SpaceAPIRequestAccess?,
        _ incoming: SpaceAPIRequestAccess?
    ) -> SpaceAPIRequestAccess? {
        guard let current, let incoming else { return nil }
        return current == .write || incoming == .write ? .write : .read
    }

    private static func clientIdentifier(for identity: SpaceAPIPeerIdentity) -> String? {
        if let requirement = identity.designatedRequirement {
            return "requirement:\(requirement)"
        }
        if let codeHash = identity.codeHash {
            return "hash:\(codeHash)"
        }
        return nil
    }

    @MainActor
    private func failClosed(after error: Error, notifyPolicyChange: Bool = true) {
        lock.lock()
        policy = SpaceAPIAccessPolicy(isRestricted: true)
        isStoreUsable = false
        lock.unlock()
        isRestrictedForSettings = true
        approvedClients = []
        canRepairPolicy = true
        errorMessage = error.localizedDescription
        Self.recordPolicyFailure(error, operation: "write")
        cancelPendingApprovals()
        if notifyPolicyChange {
            policyDidChange?()
        }
    }

    private static func recordPolicyFailure(_ error: Error, operation: String) {
        let underlyingError = error as NSError
        let verificationDetail = (error as? SpaceAPIAccessError)?.diagnosticDetail
            .map { "; detail: \($0)" } ?? ""
        DiagnosticEventLog.shared.record(
            subsystem: "SpaceAPI",
            level: "error",
            "Could not \(operation) access policy (\(underlyingError.domain), \(underlyingError.code)): \(error.localizedDescription)\(verificationDetail)"
        )
    }

    private static func approvedClient(at url: URL) throws -> SpaceAPIApprovedClient {
        var staticCode: SecStaticCode?
        try checkStatus(
            SecStaticCodeCreateWithPath(url as CFURL, SecCSFlags(), &staticCode),
            "Could not inspect the selected application."
        )
        guard let staticCode else { throw SpaceAPIAccessError.invalidApplication }
        try checkStatus(
            SecStaticCodeCheckValidity(staticCode, SecCSFlags(), nil),
            "The selected app does not have a valid code signature."
        )

        guard let identity = SpaceAPICodeIdentity.identity(for: staticCode) else {
            throw SpaceAPIAccessError.invalidApplication
        }

        let bundle = Bundle(url: url)
        let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        let bundleIdentifier = bundle?.bundleIdentifier
        let path = url.standardizedFileURL.path

        if let encodedHash = identity.codeHash {
            return SpaceAPIApprovedClient(
                id: "hash:\(encodedHash)",
                name: name,
                bundleIdentifier: bundleIdentifier,
                applicationPath: path,
                designatedRequirement: nil,
                codeHash: encodedHash,
                accessLevel: .readOnly
            )
        }

        guard let requirementText = identity.designatedRequirement else {
            throw SpaceAPIAccessError.invalidApplication
        }
        return SpaceAPIApprovedClient(
            id: "requirement:\(requirementText)",
            name: name,
            bundleIdentifier: bundleIdentifier,
            applicationPath: path,
            designatedRequirement: requirementText,
            codeHash: nil,
            accessLevel: .readOnly
        )
    }

    static func identity(forAuditToken tokenData: Data) -> SpaceAPIPeerIdentity? {
        SpaceAPICodeIdentity.identity(forAuditToken: tokenData)
    }

    private static func readPolicy() throws -> SpaceAPIAccessPolicy? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(itemQuery(returnData: true, returnReference: true) as CFDictionary, &result)
        guard status != errSecItemNotFound else { return nil }
        try checkStatus(status, "Could not read the SpaceAPI access policy from Keychain.")

        guard let values = result as? [String: Any],
              let data = values[kSecValueData as String] as? Data else {
            throw SpaceAPIAccessError.invalidKeychainItem(
                "Reading the saved policy did not return its data and Keychain item reference."
            )
        }
        try validateKeychainAccess(for: result)
        do {
            return try JSONDecoder().decode(SpaceAPIAccessPolicy.self, from: data)
        } catch {
            throw SpaceAPIAccessError.invalidKeychainItem(
                "The saved policy data does not match the expected format."
            )
        }
    }

    private static func deleteStoredPolicy() throws {
        let status = SecItemDelete(baseQuery() as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            try checkStatus(status, "Could not replace the unreadable SpaceAPI access policy in Keychain.")
            return
        }
    }

    private static func writePolicy(_ policy: SpaceAPIAccessPolicy) throws {
        let data = try JSONEncoder().encode(policy)
        var existingResult: CFTypeRef?
        let status = SecItemCopyMatching(itemQuery(returnData: false, returnReference: true) as CFDictionary,
                                         &existingResult)

        if status == errSecSuccess {
            try validateKeychainAccess(for: existingResult)
            let update = [kSecValueData as String: data]
            try checkStatus(
                SecItemUpdate(baseQuery() as CFDictionary, update as CFDictionary),
                "Could not update the SpaceAPI access policy in Keychain."
            )
            return
        }
        guard status == errSecItemNotFound else {
            try checkStatus(status, "Could not find the SpaceAPI access policy in Keychain.")
            return
        }

        let access = try makeAppOnlyAccess()
        var attributes = baseQuery()
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccess as String] = access
        let addStatus = SecItemAdd(attributes as CFDictionary, nil)
        if addStatus == errSecDuplicateItem {
            try writePolicy(policy)
            return
        }
        try checkStatus(addStatus, "Could not save the SpaceAPI access policy in Keychain.")

        do {
            var savedResult: CFTypeRef?
            try checkStatus(
                SecItemCopyMatching(itemQuery(returnData: false, returnReference: true) as CFDictionary,
                                    &savedResult),
                "Could not verify the SpaceAPI access policy in Keychain."
            )
            try validateKeychainAccess(for: savedResult)
        } catch {
            // Do not leave a newly-created but unverifiable policy item behind. It would
            // be found on the next attempt and prevent the user from correcting the policy.
            let cleanupStatus = SecItemDelete(baseQuery() as CFDictionary)
            if cleanupStatus != errSecSuccess && cleanupStatus != errSecItemNotFound {
                DiagnosticEventLog.shared.record(
                    subsystem: "SpaceAPI",
                    level: "error",
                    "Could not remove an unverifiable newly-created access policy (OSStatus \(cleanupStatus))."
                )
            }
            throw error
        }
    }

    private static func baseQuery() -> [String: Any] {
        // This non-sandboxed app has no Data Protection Keychain access-group
        // entitlement. Keep the policy in the file-based keychain, whose ACL can
        // restrict it to DesktopRenamer's code identity.
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
    }

    private static func itemQuery(returnData: Bool, returnReference: Bool) -> [String: Any] {
        var query = baseQuery()
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        if returnData { query[kSecReturnData as String] = true }
        if returnReference { query[kSecReturnRef as String] = true }
        return query
    }

    private static func makeAppOnlyAccess() throws -> SecAccess {
        guard let executablePath = Bundle.main.executableURL?.path else {
            throw SpaceAPIAccessError.keychainAccessUnavailable
        }
        var status = errSecSuccess
        guard let access = DRCreateSpaceAPIKeychainAccess(executablePath, &status) else {
            try checkStatus(status, "Could not protect the SpaceAPI access policy in Keychain.")
            throw SpaceAPIAccessError.keychainAccessUnavailable
        }
        return access
    }

    private static func validateKeychainAccess(for value: CFTypeRef?) throws {
        guard let executablePath = Bundle.main.executableURL?.path else {
            throw SpaceAPIAccessError.keychainAccessUnavailable
        }
        var failureReason: NSString?
        guard DRValidateSpaceAPIKeychainAccess(value, executablePath, &failureReason) else {
            throw SpaceAPIAccessError.invalidKeychainItem(
                failureReason as String? ?? "Could not verify the SpaceAPI access policy's Keychain access controls."
            )
        }
    }

    private static func checkStatus(_ status: OSStatus, _ message: String) throws {
        guard status == errSecSuccess else {
            throw NSError(
                domain: "DesktopRenamer.SpaceAPI.AccessControl",
                code: Int(status),
                userInfo: [NSLocalizedDescriptionKey: NSLocalizedString(message, comment: "")]
            )
        }
    }
}

private enum SpaceAPIAccessError: LocalizedError {
    case invalidApplication
    case invalidKeychainItem(String)
    case keychainAccessUnavailable

    var diagnosticDetail: String? {
        guard case let .invalidKeychainItem(detail) = self else { return nil }
        return detail
    }

    var errorDescription: String? {
        switch self {
        case .invalidApplication:
            return NSLocalizedString("Choose a valid signed app or ad-hoc development app.", comment: "")
        case .invalidKeychainItem:
            return NSLocalizedString("The SpaceAPI access policy could not be verified. Access remains restricted.", comment: "")
        case .keychainAccessUnavailable:
            return NSLocalizedString("Secure storage for the SpaceAPI access policy is unavailable.", comment: "")
        }
    }
}
