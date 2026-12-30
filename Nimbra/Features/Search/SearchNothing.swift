import SwiftUI

/// No results: what was not looked in, and a button to look there with the same search.
struct SearchNothing: View {
    let searched: String
    /// Looks in Trash and Spam too; nil when they were.
    var searchAnywhere: (() -> Void)?
    /// Looks in every account; nil when they all were.
    var searchEveryAccount: (() -> Void)?

    var body: some View {
        VStack(spacing: 6) {
            VStack(spacing: 6) {
                Text("No results")
                    .nimbraText(.headline)
                    .foregroundStyle(Color.textPrimary)
                if !searched.isEmpty {
                    Text("Nothing matches “\(searched)”.")
                        .nimbraText(.subhead)
                        .foregroundStyle(Color.textTertiary)
                }
                if searchAnywhere != nil {
                    Text("Trash and Spam were not searched.")
                        .nimbraText(.subhead)
                        .foregroundStyle(Color.textTertiary)
                }
            }
            .accessibilityElement(children: .combine)
            VStack(spacing: 0) {
                if let searchAnywhere {
                    PillButton(title: Text("Search Trash and Spam too"), isAccent: true, action: searchAnywhere)
                }
                if let searchEveryAccount {
                    PillButton(title: Text("Search all accounts"), isAccent: searchAnywhere == nil, action: searchEveryAccount)
                }
            }
            .padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40)
        .padding(.vertical, 24)
    }
}
