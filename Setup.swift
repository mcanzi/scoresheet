import SwiftUI

struct Setup: View {
  @ObservedObject var monitor: Monitor
  @Binding var form: GameForm

  func field(_ label: String, _ text: Binding<String>, player: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(label).foregroundStyle(Palette.mist)
      HStack(spacing: 4) {
        if player { Text("P").foregroundStyle(Palette.muted) }
        TextField(player ? "No." : "Game", text: text)
          .accessibilityLabel(player ? label + " participant" : label)
      }
    }
  }

  var players: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .bottom, spacing: 10) {
        field("White", $form.white, player: true)
        Button {
          (form.white, form.black) = (form.black, form.white)
        } label: { Label("Swap colours", systemImage: "arrow.left.arrow.right") }
          .labelStyle(.iconOnly)
          .buttonStyle(.borderless)
          .frame(width: 26, height: 28)
          .help("Swap colours")
        field("Black", $form.black, player: true)
        field("Game", $form.number).disabled(form.test).frame(width: 58)
      }
      if form.test {
        Text("Leave both players blank for a test.").font(.callout).foregroundStyle(Palette.muted)
      } else if form.pairing == nil {
        Text("Use two different player numbers and a game number above zero.")
          .font(.callout).foregroundStyle(Palette.hornbill)
      }
    }
  }

  var devices: some View {
    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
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
          Button("Refresh devices", systemImage: "arrow.clockwise") { form.scan() }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Refresh boards and cameras")
        }
      }
      if let selected = form.selected {
        GridRow {
          Text("Name")
          TextField(selected.product, text: $form.name).accessibilityLabel("Board display name")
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
          Text("New game").font(.heading(26))
          players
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
        monitor.connect(form.pairing, board: board)
      } label: {
        Label("Connect", systemImage: "cable.connector.horizontal")
          .font(.nextBold(17))
          .frame(maxWidth: .infinity, minHeight: 40)
          .foregroundStyle(Palette.floor)
          .background(canConnect ? Palette.pandan : Palette.muted, in: RoundedRectangle(cornerRadius: 7))
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .keyboardShortcut(.return, modifiers: .command)
      .help("Connect and start the board log")
      .disabled(!canConnect)
      .padding(.horizontal, 18)
      .padding(.bottom, 16)
    }
    .textFieldStyle(.roundedBorder)
    .controlSize(.regular)
    .onChange(of: form.selected) { form.name = form.selected?.name ?? "" }
    .onChange(of: [form.white, form.black].sorted()) {
      form.updateNumber(in: monitor.games)
    }
  }
}
