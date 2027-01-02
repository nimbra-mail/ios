import Foundation

/// A short name and a letter for each account in the widgets, as the Mac's (`short_names`): the
/// user's own name for it, else who it is with ("Gmail", "Northwind"). Several with the same one
/// are "ana@northwind" and "press@northwind", with their address's first letter, and go by the
/// whole address where even that is the same.
nonisolated enum WidgetAccountNames {
    static func of(_ accounts: [(nickname: String, email: String)]) -> [(short: String, letter: String)] {
        let with = accounts.map { $0.nickname.isEmpty ? host($0.email) : $0.nickname }
        let longer = accounts.map { "\($0.email.prefix { $0 != "@" })@\(host($0.email).lowercased())" }
        return accounts.indices.map { index in
            let email = accounts[index].email
            if with.count(where: { $0 == with[index] }) == 1 { return (with[index], letter(with[index])) }
            if longer.count(where: { $0 == longer[index] }) == 1 { return (longer[index], letter(email)) }
            return (email, letter(email))
        }
    }

    private static func letter(_ name: String) -> String {
        name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? ""
    }

    /// Who an address is with, as people say it: "Gmail", or its domain's own name.
    private static func host(_ email: String) -> String {
        let domain = (email.split(separator: "@").last.map(String.init) ?? email).lowercased()
        switch domain {
        case "gmail.com", "googlemail.com": return "Gmail"
        case "icloud.com", "me.com", "mac.com": return "iCloud"
        default: break
        }
        let parts = domain.split(separator: ".").map(String.init)
        guard parts.count > 1 else { return domain.prefix(1).uppercased() + domain.dropFirst() }
        // "northwind.co.uk"
        let second = ["co", "com", "org", "net", "ac", "gov"].contains(parts[parts.count - 2]) && parts[parts.count - 1].count == 2
        let name = second && parts.count > 2 ? parts[parts.count - 3] : parts[parts.count - 2]
        return name.prefix(1).uppercased() + name.dropFirst()
    }
}
