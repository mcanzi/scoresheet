import SwiftUI

struct Setup: View {
  @ObservedObject var monitor: Monitor
  @Binding var form: GameForm

  var devices: some View {
    let summary = monitor.settings.summary
    return Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
      GridRow {
        Text("Details")
        HStack(spacing: 8) {
          Text(summary.isEmpty ? "None" : summary).lineLimit(1).help(summary)
            .frame(maxWidth: .infinity, alignment: .leading)
          Button("Edit game details", systemImage: "pencil") { form.editingDetails = true }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Edit the event, venue, round and time control")
            .popover(isPresented: $form.editingDetails, arrowEdge: .leading) { GameDetails(monitor: monitor) }
        }
      }
      GridRow {
        Text("Board")
        HStack(spacing: 8) {
          if form.ports.isEmpty {
            Text(form.error ?? "Connect a USB board.").frame(maxWidth: .infinity, alignment: .leading)
          } else {
            Picker("USB board", selection: $form.selected) {
              Text("Choose a board").tag(BoardPort?.none)
              ForEach(form.ports, id: \.self) { port in
                Text("\(port.name)   \(port.path)").tag(Optional(port))
              }
            }
            .labelsHidden()
            .frame(maxWidth: .infinity, alignment: .leading)
          }
          Button("Refresh devices", systemImage: "arrow.clockwise") {
            if monitor.folderError != nil { monitor.refresh() }
            form.scan()
          }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Refresh boards and cameras")
        }
      }
      if let selected = form.selected {
        GridRow {
          Text("Name")
          Field(label: "Board display name", text: $form.name, prompt: selected.product)
        }
        if !selected.isDGT { Text("Use a board with the DGT serial protocol.").font(.callout) }
      }
      GridRow {
        Text("Camera")
        Picker("Camera", selection: $form.cameraID) {
          Text("Off").tag(String?.none)
          ForEach(form.cameras) { camera in
            Text(camera.name).tag(Optional(camera.id))
          }
        }
        .labelsHidden()
      }
      if let message = form.cameraError ?? form.cameraHint {
        Text(message).font(.callout).foregroundStyle(Palette.hornbill)
      }
    }
    .foregroundStyle(Palette.mist)
    .tint(Palette.mist)
  }

  var body: some View {
    let canConnect = form.canConnect && monitor.folderError == nil
    VStack(alignment: .leading, spacing: 14) {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          Text("New game").font(.heading(26)).foregroundStyle(Palette.pandan)
          PlayerFields(players: $form.players)
          Divider().overlay(Palette.vine)
          devices
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 2)
      }
      .scrollBounceBehavior(.basedOnSize)
      Button {
        guard let board = form.selected else { return }
        board.name = form.name
        monitor.connect(form.players.pairing, board: board)
      } label: {
        Label("Connect", systemImage: "cable.connector.horizontal")
          .font(.nextBold(17))
          .frame(maxWidth: .infinity, minHeight: 40)
          .foregroundStyle(canConnect ? Palette.floor : Palette.strong)
          .background(canConnect ? Palette.pandan : Palette.vine, in: RoundedRectangle(cornerRadius: 7))
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .hotkey(.connect)
      .help("Connect and start the board log")
      .disabled(!canConnect)
      .padding(.horizontal, 18)
      .padding(.bottom, 16)
    }
    .controlSize(.regular)
    .onChange(of: form.selected) { form.name = form.selected?.name ?? "" }
    .onChange(of: [form.players.white, form.players.black].sorted()) {
      form.players.updateNumber(in: monitor.games)
    }
  }
}

struct GameDetails: View {
  @ObservedObject var monitor: Monitor

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Game details").font(.heading(20)).foregroundStyle(Palette.pandan)
      TagFields { tag in Binding { monitor.settings.tags[text: tag] } set: { monitor.save($0, as: tag) } }
      Text("Saved with each new game until you change them.").font(.callout).foregroundStyle(Palette.muted)
    }
    .padding(18)
    .frame(width: 340)
    .presentationBackground(Palette.raised)
  }
}
