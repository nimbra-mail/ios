import NimbraCore
import SwiftUI

/// A template's name: Save as template in Compose, or Rename. A name another template has is
/// replaced when saving, which it says first, and refused when renaming. A refusal stays
/// here, said under the name.
struct TemplateNameSheet: View {
    enum Job {
        case save(Composer)
        case rename(SavedTemplate)
    }

    let job: Job
    /// Saved, under the name it was kept with.
    var saved: (String) -> Void = { _ in }
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    /// The whole name was picked, once, as the sheet opened.
    @State private var wasPicked = false
    /// The last name found to be another template's. Only that very name may be replaced: once
    /// it changes, nobody was asked.
    @State private var taken: String?
    @State private var refusal: String?
    @State private var isWorking = false
    @State private var height: CGFloat = 320
    @FocusState private var isFocused: Bool

    init(job: Job, saved: @escaping (String) -> Void = { _ in }) {
        self.job = job
        self.saved = saved
        let start = switch job {
        case .save(let composer): composer.templateName
        case .rename(let template): template.name
        }
        _name = State(initialValue: start)
    }

    var body: some View {
        VStack(spacing: 0) {
            NavTitle(title: isSaving ? Text("Save as template") : Text("Rename"))
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 12)
            VStack(alignment: .leading, spacing: 0) {
                if isSaving {
                    Text("Saves your subject and message. Recipients, attachments, your signature and quoted text aren’t included.")
                        .nimbraText(.subhead)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 14)
                }
                field
                note
                    .nimbraText(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 27, alignment: .bottomLeading)
                    .padding(.horizontal, 4)
                PrimaryButton(replaces ? "Replace" : "Save", action: save)
                    .disabled(isWorking)
                    .padding(.top, 14)
                    .padding(.bottom, 16)
            }
            .padding(.horizontal, 20)
        }
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.surfaceRaised)
        .onAppear { isFocused = true }
        // All of it picked, so typing takes its place. Asked of the field itself: SwiftUI's
        // own selection is lost as the cursor comes.
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { began in
            guard !wasPicked, let field = began.object as? UITextField else { return }
            wasPicked = true
            Task { field.selectedTextRange = field.textRange(from: field.beginningOfDocument, to: field.endOfDocument) }
        }
        .onChange(of: name) { refusal = nil }
        .task(id: name) {
            guard isSaving else { return }
            let isTaken = await app.replacesTemplate(named: name)
            // It went on changing: the newer name's check answers.
            guard !Task.isCancelled else { return }
            taken = isTaken ? name : nil
        }
    }

    private var field: some View {
        TextField(text: $name, prompt: .fieldPrompt("Template name")) { Text("Template name") }
            .nimbraText(.body)
            .foregroundStyle(Color.textPrimary)
            .tint(Color.accent)
            .focused($isFocused)
            .submitLabel(.done)
            .onSubmit(save)
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .background(Color.surfaceHover, in: .rect(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.borderStrong))
    }

    private var note: some View {
        Group {
            if let refusal {
                Text(verbatim: refusal).foregroundStyle(Color.accentRose)
            } else if replaces {
                Text("A template with this name already exists. Replace it?").foregroundStyle(Color.accentAmber)
            } else if isSaving {
                Text("To replace an existing template, enter its name.").foregroundStyle(Color.textTertiary)
            } else {
                Color.clear.frame(height: 1).accessibilityHidden(true)
            }
        }
    }

    private var isSaving: Bool {
        if case .save = job { true } else { false }
    }

    /// Saving under this name takes another template's place, and the sheet says so.
    private var replaces: Bool { taken == name }

    private func save() {
        guard !isWorking else { return }
        isWorking = true
        // As they are now: the name can still change before the task starts.
        let (name, replaces) = (name, replaces)
        Task {
            defer { isWorking = false }
            switch job {
            case .save(let composer):
                switch await app.saveTemplate(named: name, of: composer, replacing: replaces) {
                case .success(let kept):
                    saved(kept)
                    dismiss()
                case .failure(.NameTaken):
                    askToReplace(name)
                case .failure(let error):
                    refuse(error)
                }
            case .rename(let template):
                switch await app.renameTemplate(template.id, to: name) {
                case .success: dismiss()
                case .failure(let error): refuse(error)
                }
            }
        }
    }

    /// Nothing was saved: another template has the name, and saving again replaces it.
    private func askToReplace(_ name: String) {
        taken = name
        isFocused = true
        AccessibilityNotification.Announcement(String(localized: "A template with this name already exists. Replace it?")).post()
    }

    private func refuse(_ error: TemplateError) {
        refusal = error.words
        isFocused = true
        AccessibilityNotification.Announcement(error.words).post()
    }
}
