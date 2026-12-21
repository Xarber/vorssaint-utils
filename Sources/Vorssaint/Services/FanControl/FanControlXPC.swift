// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import Security
import CryptoKit

enum FanControlIdentifiers {
    #if VORSSAINT_DEVELOPMENT
    static let appBundleID = "com.vorssaint.utils.dev"
    #else
    static let appBundleID = "com.vorssaint.utils"
    #endif

    static let helperID = "\(appBundleID).fan-control"
    static let plistName = "\(helperID).plist"

    static var appCodeRequirement: String { codeRequirement(identifier: appBundleID) }
    static var helperCodeRequirement: String { codeRequirement(identifier: helperID) }

    private static func codeRequirement(identifier: String) -> String {
        let identity = "identifier \"\(identifier)\""
        let info = currentSigningInformation()
        #if !VORSSAINT_DEVELOPMENT
        if let team = info?[kSecCodeInfoTeamIdentifier as String] as? String,
           team.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil {
            return "\(identity) and anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
        }
        #endif
        if let leaf = (info?[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first {
            let certificate = SecCertificateCopyData(leaf) as Data
            let digest = Insecure.SHA1.hash(data: certificate).map { String(format: "%02x", $0) }.joined()
            return "\(identity) and certificate leaf = H\"\(digest)\""
        }
        return "\(identity) and certificate leaf = H\"0000000000000000000000000000000000000000\""
    }

    private static func currentSigningInformation() -> [String: Any]? {
        var dynamicCode: SecCode?
        guard SecCodeCopySelf([], &dynamicCode) == errSecSuccess, let dynamicCode else { return nil }

        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(dynamicCode, [], &staticCode) == errSecSuccess, let staticCode else { return nil }

        var signingInfo: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &signingInfo)
            == errSecSuccess else { return nil }
        return signingInfo as? [String: Any]
    }
}

@objc protocol FanControlXPCProtocol {
    func status(withReply reply: @escaping (Data) -> Void)
    func startMaximumCooling(withReply reply: @escaping (Data) -> Void)
    func applyConfiguration(_ configuration: Data, withReply reply: @escaping (Data) -> Void)
    func heartbeat(withReply reply: @escaping (Data) -> Void)
    func restoreAutomatic(withReply reply: @escaping (Data) -> Void)
    func restoreOwnedControl(withReply reply: @escaping (Data) -> Void)
    func prepareForUnregister(withReply reply: @escaping (Data) -> Void)
}

enum FanControlIPC {
    static func encode(_ response: FanControlResponse) -> Data {
        // Every value in this closed response model is JSON encodable. Keeping
        // one deterministic fallback avoids ever violating the XPC reply shape.
        (try? JSONEncoder().encode(response))
            ?? Data(#"{"succeeded":false,"snapshot":{"fans":[],"isCooling":false},"error":"controlFailed"}"#.utf8)
    }

    static func decode(_ data: Data) -> FanControlResponse? {
        try? JSONDecoder().decode(FanControlResponse.self, from: data)
    }

    static func encode(_ configuration: FanControlConfiguration) -> Data? {
        try? JSONEncoder().encode(configuration)
    }

    static func decodeConfiguration(_ data: Data) -> FanControlConfiguration? {
        guard let configuration = try? JSONDecoder().decode(FanControlConfiguration.self,
                                                              from: data),
              FanControlPolicy.validConfiguration(configuration) else { return nil }
        return configuration
    }
}
