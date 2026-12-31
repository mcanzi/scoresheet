import Foundation

func portTests() throws {
  func device(_ path: String, _ serial: String?, _ name: String = "DGT") -> BoardPort {
    BoardPort(path: path, product: name, serial: serial, vendor: 123, model: 4)
  }
  let first = device("usb1", "A")
  var form = GameForm()
  form.toggleVideo()
  precondition(form.cameraID == nil && form.cameraHint != nil)
  let builtIn = Camera(id: "built-in", name: "MacBook")
  let external = Camera(id: "external", name: "USB")
  form.cameras = [builtIn, external]
  precondition(form.cameraHint == nil)
  form.toggleVideo()
  precondition(form.cameraID == nil && form.cameraHint != nil && form.cameraError == nil)
  form.cameras = [builtIn]
  form.toggleVideo()
  precondition(form.cameraID == builtIn.id && form.cameraError == nil)
  form.toggleVideo()
  precondition(form.cameraID == nil)
  form.cameras.append(external)
  form.cameraID = "external"
  form.toggleVideo()
  form.toggleVideo()
  precondition(form.cameraID == "external")
  form.toggleVideo()
  form.cameras = [builtIn]
  form.toggleVideo()
  precondition(form.cameraID == nil && form.cameraHint != nil)
  form.cameraID = builtIn.id
  precondition(form.cameraHint == nil)
  form.toggleVideo()
  precondition(!form.canConnect)
  form.selected = first
  precondition(form.canConnect)
  form.players.white = "3"
  precondition(!form.canConnect)
  form.players.black = "7"
  form.cameraID = "preview"
  precondition(!form.canConnect)
  form.authorizedID = form.cameraID
  precondition(form.canConnect)
  form.cameraID = "replacement"
  precondition(!form.canConnect)
  let second = device("usb2", "B")
  let other = device("usb3", "C", "Serial adapter")
  precondition(BoardPort.suggested(in: [first, other]) == first)
  precondition(BoardPort.suggested(in: [first, second]) == nil)
  precondition(BoardPort.suggested(in: [other]) == nil)
  precondition(BoardPort.suggested(in: []) == nil)
  precondition(first.key == device("usb7", "A").key)
  precondition(first.key != second.key)
  precondition(device("usb1", nil).key != device("usb2", nil).key)
  let twins = BoardPort.distinguish([first, device("usb7", "A")])
  precondition(twins[0].key != twins[1].key)
  precondition(BoardPort.suggested(in: [first], previous: second) == nil)
  let selected = try other.confirmed(in: [first, second, other])
  precondition(selected == "usb3")
  var reattached = first
  reattached.entry = 42
  for available in [[], [device("usb1", "B")], [second], [reattached]] {
    do {
      _ = try first.confirmed(in: available)
      preconditionFailure("Accepted a different board")
    } catch is BoardError {}
  }
  print("USB board choice, names and disconnection checks passed")
}
