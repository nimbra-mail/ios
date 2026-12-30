import SwiftUI

/// The labels a filter puts on, several of them, or the one folder it moves to (None takes
/// it back).
struct FilterPlacesSheet: View {
    @Bindable var form: FilterForm
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 320

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 8) {
                    let nodes = LabelTree.nodes(app.labels(form.account))
                    if form.hasFolders || !nodes.isEmpty {
                        GroupCard {
                            if form.hasFolders {
                                row(Text("None"), isOn: form.places.isEmpty, divider: false) { pick(nil) }
                            }
                            ForEach(Array(nodes.enumerated()), id: \.element.id) { index, node in
                                row(
                                    Text(verbatim: node.own), icon: form.hasFolders ? .folder : .tag, tint: node.tint, depth: node.depth,
                                    isOn: form.places.contains(node.label.id), divider: form.hasFolders || index > 0
                                ) { pick(node.label.id) }
                                .accessibilityLabel(Text(verbatim: node.label.name))
                            }
                        }
                    } else {
                        GroupFootnote("You have no labels yet.")
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            // The bar with it.
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height + $0.contentInsets.top } action: { _, new in height = new }
            .navigationTitle(form.hasFolders ? Text("Move to folder") : Text("Apply labels"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    NavTitle(title: form.hasFolders ? Text("Move to folder") : Text("Apply labels"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.tint(Color.accent)
                }
            }
        }
        .sheetFits(height)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.surfaceRaised)
    }

    /// Picks a folder, and closes; or puts a label on or off, and leaves out those gone.
    private func pick(_ place: String?) {
        let known = app.filterPlaces(form.account)
        guard !form.hasFolders, let place else {
            form.places = [place].compactMap(\.self)
            dismiss()
            return
        }
        form.places = form.places.contains(place)
            ? form.places.filter { $0 != place }
            : form.places.filter { known.isEmpty || known.contains($0) } + [place]
    }

    private func row(
        _ title: Text, icon: NimbraIcon? = nil, tint: Color = .accent, depth: Int = 0, isOn: Bool, divider: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ListRow(title, icon: icon, iconColor: tint, divider: false) {
                if isOn { Icon(.done).foregroundStyle(Color.accent) }
            }
            .padding(.leading, 22 * CGFloat(depth))
            .overlay(alignment: .top) {
                if divider { VStack(spacing: 0) { Divider().overlay(Color.borderSubtle) } }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
