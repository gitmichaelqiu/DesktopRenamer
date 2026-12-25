import Foundation

enum SpaceAPIClientAccessLevel: String, Codable, CaseIterable, Identifiable {
    case ask
    case noAccess
    case readOnly
    case fullAccess

    var id: Self { self }

    func allows(_ requiredAccess: SpaceAPIRequestAccess) -> Bool {
        switch (self, requiredAccess) {
        case (.fullAccess, _), (.readOnly, .read):
            return true
        case (.ask, _), (.noAccess, _), (.readOnly, .write):
            return false
        }
    }
}

enum SpaceAPISensitivePermission: String, Codable, CaseIterable, Identifiable {
    case ask, allow, deny

    var id: Self { self }
}

enum SpaceAPISensitiveDecision {
    case allow, alwaysAllow, deny, alwaysDeny
}

enum SpaceAPISensitiveAction: Equatable {
    case closeWindowsAndQuitApps
    case closeSpaces

    static func action(method: String, arguments: [String: String]) -> Self? {
        if method == "closeSpace" { return .closeSpaces }
        if method == "executeWindowAction", ["close", "quit"].contains(arguments["action"] ?? "") {
            return .closeWindowsAndQuitApps
        }
        return nil
    }
}

struct SpaceAPIApprovedClient: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    let bundleIdentifier: String?
    let applicationPath: String
    let designatedRequirement: String?
    let codeHash: String?
    var accessLevel: SpaceAPIClientAccessLevel
    var closeWindowsPermission: SpaceAPISensitivePermission = .ask
    var closeSpacesPermission: SpaceAPISensitivePermission = .ask

    func permission(for action: SpaceAPISensitiveAction) -> SpaceAPISensitivePermission {
        action == .closeSpaces ? closeSpacesPermission : closeWindowsPermission
    }

    mutating func setPermission(_ permission: SpaceAPISensitivePermission, for action: SpaceAPISensitiveAction) {
        if action == .closeSpaces {
            closeSpacesPermission = permission
        } else {
            closeWindowsPermission = permission
        }
    }

    init(
        id: String,
        name: String,
        bundleIdentifier: String?,
        applicationPath: String,
        designatedRequirement: String?,
        codeHash: String?,
        accessLevel: SpaceAPIClientAccessLevel = .fullAccess
    ) {
        self.id = id
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.applicationPath = applicationPath
        self.designatedRequirement = designatedRequirement
        self.codeHash = codeHash
        self.accessLevel = accessLevel
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case bundleIdentifier
        case applicationPath
        case designatedRequirement
        case codeHash
        case accessLevel
        case closeWindowsPermission
        case closeSpacesPermission
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        bundleIdentifier = try values.decodeIfPresent(String.self, forKey: .bundleIdentifier)
        applicationPath = try values.decode(String.self, forKey: .applicationPath)
        designatedRequirement = try values.decodeIfPresent(String.self, forKey: .designatedRequirement)
        codeHash = try values.decodeIfPresent(String.self, forKey: .codeHash)
        accessLevel = try values.decodeIfPresent(SpaceAPIClientAccessLevel.self, forKey: .accessLevel) ?? .fullAccess
        closeWindowsPermission = try values.decodeIfPresent(SpaceAPISensitivePermission.self, forKey: .closeWindowsPermission) ?? .ask
        closeSpacesPermission = try values.decodeIfPresent(SpaceAPISensitivePermission.self, forKey: .closeSpacesPermission) ?? .ask
    }
}

struct SpaceAPIApprovalPrompt: Equatable, Identifiable {
    let client: SpaceAPIApprovedClient
    let requestedAccess: SpaceAPIRequestAccess?

    var id: String { client.id }
}

struct SpaceAPIPeerIdentity: Equatable {
    let designatedRequirement: String?
    let codeHash: String?
}

struct SpaceAPIAccessPolicy: Codable, Equatable {
    var isRestricted: Bool
    var approvedClients: [SpaceAPIApprovedClient]

    // Preserve source compatibility while both transports share one policy.
    var isAppleScriptRestricted: Bool { isRestricted }

    init(
        isRestricted: Bool = true,
        approvedClients: [SpaceAPIApprovedClient] = []
    ) {
        self.isRestricted = isRestricted
        self.approvedClients = approvedClients
    }

    private enum CodingKeys: String, CodingKey {
        case isRestricted
        case isAppleScriptRestricted
        case approvedClients
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let spaceAPIRestriction = try values.decodeIfPresent(Bool.self, forKey: .isRestricted) ?? true
        let legacyAppleScriptRestriction = try values.decodeIfPresent(Bool.self, forKey: .isAppleScriptRestricted) ?? false
        isRestricted = spaceAPIRestriction || legacyAppleScriptRestriction
        approvedClients = try values.decodeIfPresent([SpaceAPIApprovedClient].self, forKey: .approvedClients) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(isRestricted, forKey: .isRestricted)
        // Older app builds still read this field, so write the unified value there too.
        try values.encode(isRestricted, forKey: .isAppleScriptRestricted)
        try values.encode(approvedClients, forKey: .approvedClients)
    }
}

enum SpaceAPIAuthorization {
    static func authorizedRecipients<Client>(
        from clients: [Client],
        identity: (Client) -> SpaceAPIPeerIdentity?,
        restricted: Bool,
        approvedClients: [SpaceAPIApprovedClient],
        storeAvailable: Bool
    ) -> [Client] {
        clients.filter {
            isAuthorized(
                identity($0),
                restricted: restricted,
                approvedClients: approvedClients,
                storeAvailable: storeAvailable
            )
        }
    }

    static func isAuthorized(
        _ identity: SpaceAPIPeerIdentity?,
        restricted: Bool,
        approvedClients: [SpaceAPIApprovedClient],
        storeAvailable: Bool
    ) -> Bool {
        accessLevel(
            for: identity,
            restricted: restricted,
            approvedClients: approvedClients,
            storeAvailable: storeAvailable
        ).allows(.read)
    }

    static func accessLevel(
        for identity: SpaceAPIPeerIdentity?,
        restricted: Bool,
        approvedClients: [SpaceAPIApprovedClient],
        storeAvailable: Bool
    ) -> SpaceAPIClientAccessLevel {
        guard storeAvailable else { return .noAccess }
        guard restricted else { return .fullAccess }
        guard let identity else { return .noAccess }

        return approvedClient(for: identity, in: approvedClients)?.accessLevel ?? .noAccess
    }

    static func approvedClient(
        for identity: SpaceAPIPeerIdentity,
        in approvedClients: [SpaceAPIApprovedClient]
    ) -> SpaceAPIApprovedClient? {
        approvedClients.first { approved in
            if let requirement = approved.designatedRequirement,
               let peerRequirement = identity.designatedRequirement,
               requirement == peerRequirement {
                return true
            }
            return approved.codeHash != nil && approved.codeHash == identity.codeHash
        }
    }
}
