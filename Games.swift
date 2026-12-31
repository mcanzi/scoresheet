import SwiftUI

struct FinderButton: View {
  let folder: URL
  let monitor: Monitor
  var body: some View {
    Button("Open in Finder", systemImage: "folder") { monitor.open(folder) }
      .help("Open \(folder.lastPathComponent) in Finder")
  }
}

struct ExportMenu: View {
  @ObservedObject var monitor: Monitor
  var body: some View {
    Menu {
      ForEach(ExportFormat.allCases, id: \.self) { format in
        Button("Export \(format.name)…") { monitor.export(as: format) }.hotkey(format.hotkey)
      }
    } label: {
      Label("Export", systemImage: "square.and.arrow.up")
    }
    .disabled(monitor.chosen.isEmpty)
    .help("Export \(monitor.chosenLabel) as PGN or as a table")
  }
}

struct AnalyseButton: View {
  @ObservedObject var monitor: Monitor
  @ObservedObject var analysis: Analysis
  var body: some View {
    Button(analysis.running ? "Stop analysis" : "Analyse", systemImage: analysis.running ? "stop.fill" : "chart.xyaxis.line",
           action: monitor.analyse)
      .hotkey(.analyse)
      .disabled(!analysis.running && !monitor.canAnalyse)
      .help(analysis.running ? "Stop the analysis. Finished games stay saved." : "Evaluate every move of \(monitor.chosenLabel) with Stockfish")
  }
}

struct GamesReport: View {
  @ObservedObject var analysis: Analysis
  let report: String?
  var body: some View {
    let text = [analysis.status, report].compactMap { $0 }.joined(separator: ". ")
    if !text.isEmpty { Text(text).monospacedDigit().help(text) }
  }
}

struct Games: View {
  @ObservedObject var monitor: Monitor

  func row(_ game: RecordedGame) -> some View {
    let details = [game.tags[.event], game.tags[.venue], game.board].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    return HStack(alignment: .firstTextBaseline, spacing: 16) {
      Text(game.time).font(.digits(15)).foregroundStyle(Palette.muted).fixedSize().frame(minWidth: 76, alignment: .leading)
      VStack(alignment: .leading, spacing: 5) {
        let title = Text(game.title).font(.nextBold(16))
        let result = Text(game.result).foregroundStyle(game.outcome == nil ? Palette.muted : Palette.strong)
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .firstTextBaseline, spacing: 16) { title; result }
          VStack(alignment: .leading, spacing: 5) { title.fixedSize(horizontal: false, vertical: true); result }
        }
        if !game.opening.isEmpty || game.issue == nil {
          Text(game.opening.isEmpty ? "No moves recorded" : game.opening).foregroundStyle(Palette.mist)
        }
        if !details.isEmpty { Text(details).font(.callout).foregroundStyle(Palette.muted).lineLimit(1).help(details) }
        if let issue = game.issue {
          Label(issue, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(Palette.hornbill)
        }
      }
      Spacer(minLength: 0)
      if game.analysed {
        Image(systemName: "chart.xyaxis.line").foregroundStyle(Palette.muted).help("Analysed").accessibilityLabel("Analysed")
      }
      if game.hasVideo {
        Image(systemName: "video").foregroundStyle(Palette.muted).help("Includes video").accessibilityLabel("Includes video")
      }
      if game.reviewable { Button("Review") { monitor.review = game } }
      FinderButton(folder: game.folder, monitor: monitor).labelStyle(.iconOnly).buttonStyle(.borderless)
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 12)
    .highlighted(monitor.selection.contains(game.folder))
    .background(HostReader { view in
      var parent = view.superview
      while let current = parent, !(current is NSTableView) { parent = current.superview }
      guard let table = parent as? NSTableView else { return }
      table.selectionHighlightStyle = .none
      if let window = table.window, window.firstResponder === window { window.makeFirstResponder(table) }
    })
    .alignmentGuide(.listRowSeparatorLeading) { _ in 20 }
    .alignmentGuide(.listRowSeparatorTrailing) { $0.width - 20 }
  }

  var body: some View {
    let days = Dictionary(grouping: monitor.games, by: \.day)
    if monitor.games.isEmpty {
      Text(monitor.folderError == nil ? "No games recorded" : "Games unavailable")
        .font(.heading(22)).foregroundStyle(Palette.muted)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      List(selection: $monitor.selection) {
        ForEach(days.keys.sorted(by: >), id: \.self) { day in
          Button(day.isEmpty ? "Unknown date" : day) { monitor.selection = Set(days[day]!.map(\.folder)) }
            .buttonStyle(.plain)
            .font(.heading(20)).foregroundStyle(Palette.pandan)
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
            .help("Select the games of this day")
            .selectionDisabled()
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
          ForEach(days[day]!) { game in
            row(game)
              .listRowInsets(EdgeInsets())
              .listRowSeparatorTint(Palette.vine)
          }
        }
      }
      .listStyle(.plain)
      .scrollContentBackground(.hidden)
      .contextMenu(forSelectionType: URL.self) { _ in } primaryAction: { folders in
        monitor.review = monitor.games.first { folders.contains($0.folder) && $0.reviewable }
      }
      .clipped()
    }
  }
}
