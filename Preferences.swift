import SwiftUI

struct Preferences: View {
  @ObservedObject var monitor: Monitor
  @Environment(\.dismiss) private var dismiss
  @StateObject private var draft = Draft()

  private final class Draft: ObservableObject {
    @Published var value = RecordingSettings()
    @Published var problem: String?
  }

  func chooseFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.directoryURL = draft.value.root
    panel.prompt = "Choose"
    if panel.runModal() == .OK, let url = panel.url {
      draft.value.folder = url.resolvingSymlinksInPath()
      draft.problem = nil
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Games and video").font(.heading(24))
      VStack(alignment: .leading, spacing: 10) {
        Text((draft.value.root.path as NSString).abbreviatingWithTildeInPath)
          .font(.digits(14)).textSelection(.enabled)
          .lineLimit(2).truncationMode(.middle).help(draft.value.root.path)
        HStack {
          Button("Choose folder…", action: chooseFolder)
          if draft.value.folder != nil {
            Button("Use default") {
              draft.value.folder = nil
              draft.problem = nil
            }
          }
        }
        .disabled(monitor.task != nil)
        Text("Changing folders updates the game list and leaves files in place.")
          .foregroundStyle(Palette.muted).font(.callout)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(16)
      .background(Palette.raised, in: RoundedRectangle(cornerRadius: 9))
      Text("Game details").font(.heading(24))
      Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
        ForEach(GameTag.allCases, id: \.self) { tag in
          GridRow {
            Text(tag.label).foregroundStyle(Palette.mist)
            TextField(tag.label, text: $draft.value[tag], prompt: Text("Optional")).labelsHidden()
              .accessibilityLabel(tag.label)
          }
        }
      }
      .disabled(monitor.task != nil)
      Text("Scoresheet saves these details in game.csv for each new game.")
        .foregroundStyle(Palette.muted).font(.callout)
      if let problem = draft.problem { Text(problem).lineLimit(3).help(problem).foregroundStyle(Palette.hornbill) }
      HStack {
        if monitor.task != nil { Text("Finish recording to edit settings.").foregroundStyle(Palette.hornbill) }
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Save") {
          do {
            try monitor.apply(draft.value)
            dismiss()
          } catch {
            draft.problem = error.localizedDescription
          }
        }
        .keyboardShortcut(.defaultAction)
        .tint(Palette.pandan)
        .foregroundStyle(Palette.floor)
        .disabled(monitor.task != nil)
      }
    }
    .padding(24)
    .frame(width: 520)
    .scoresheetStyle()
    .onAppear {
      draft.value = monitor.settings
      draft.problem = nil
    }
  }
}
