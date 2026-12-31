# Scoresheet

Scoresheet reads a USB chessboard and displays the game and the Mac clock for both pairs of glasses.
It saves what the Mac receives separately from the moves it recognises. An optional webcam films the
board and physical clock. The app runs offline.

## Structure

- `Scoresheet.app` contains the reader, chess rules, pieces, fonts and licences. The zip contains the app alone.
- `resources/` holds the night palette and fonts and a copy of the chess rules for offline builds.
- The selected recording folder contains one folder per game, named after the first board message. Games stay out of Git.
- `tatiana/` holds the original pieces and their licence. `tests/` holds the Swift checks.

## Requirements

The app targets Apple silicon Macs with macOS 14 or later. Only the DGT USB-C board has been tested with the reader.
Other USB boards must use the DGT serial protocol at 9600 baud, 8N1.

To rebuild, use Swift 6 with the macOS 26 SDK or newer, Python 3 and `rsvg-convert`.
With the app closed, run `make test` and `make bundle`.
The build signs the app locally. About Scoresheet shows the version and build number.

Copy `Scoresheet.app` to Applications for regular use.

## Settings

Open Scoresheet > Settings with Command and the comma key. Choose a writable folder for both game logs
and video. Click Save. Games and the suggestions for the next game use that folder. Switching folders
leaves files in place. If a drive is disconnected, reconnect it and save the settings again.

Use default restores `~/Library/Application Support/Scoresheet/recordings/` for the installed app.
The portable app defaults to `recordings/` beside the app. A folder you choose applies to both copies on this Mac.

Event, venue, round and time control are optional. Scoresheet saves them with each new game until
you change or clear them. Time control is a description of the physical clock. The app displays Mac time.
Settings are locked during recording.

## Running

1. Close any other board reader. Put the USB port on White’s left, connect the board and set up the pieces.
2. Enter the numbers for White and Black and check the game number. Leave both players blank for a test.
3. Check Board. Use the refresh arrow after changing devices. If several boards appear, select one.
   Name stays with the USB serial number. Missing or shared serial numbers use the port.
4. Camera starts at Off for each game. Select a camera and allow access when macOS asks.
   The crossed camera means video is off or unavailable.
   The small preview below the controls shows the full frame. Check that the board and both clock displays are visible.
   Scoresheet saves nothing from the preview until you connect.
5. Click Connect. The first board message starts the raw log and optional silent video. Wait for Ready
   and, if filming, Recording video. If video fails, a warning appears and the board log continues.
6. Lift a white pawn or knight to begin. The preview closes. Returning the piece to its
   square resets the start. Clock view enlarges the Mac time for the glasses.
   Drag a window edge to resize it. Rotating the board on screen leaves the players unchanged.
7. After the last move appears, lift both kings before placing either in the centre. This avoids
   recording a legal king move. Leave both in place for one second. Scoresheet saves the result and
   stops the board log and video. Wait for Games before resetting the pieces.
8. Games lists recordings newest first. Click Review beside a game with video, then click a move to pause
   at its receipt time. Dimmed moves fall outside the video. Finder opens the folder for a game or the
   whole collection. Keep the files together.

| Result | Centre squares, either king first |
|---|---|
| White won | d5 and e4, both light |
| Black won | d4 and e5, both dark |
| Draw | One light and one dark, for example e4 and e5 |

The [DGT king signals](https://metrowestchess.org/community/knowledge/dgt_boards/52-e-board-end-of-game-king-placement.pdf)
apply after the first legal move. Move a king during the one second hold to cancel the signal.
You can still use Stop to choose a result or No result. Quitting or unplugging before a result leaves it blank.

New game suggests the same two players with colours swapped. For each pair the number follows their latest
game, even after restarting the app. A connection without moves or a result does not count. Change the
suggested number to start a new session with the same players.

## Keyboard

The toolbar uses icons. Hover for help or open the Game menu. When editing a text field, finish typing
before using a letter shortcut.

| Key | Action |
|---|---|
| Esc | Return from video review to Games, or from Games or Clock view to the board. Recording continues. |
| V | During setup, switch video off or return to the selected camera. If there are several, choose one first. |
| Command + Return | Connect. |
| Command + R | Rotate the board. |
| Command + 2 | Enlarge the Mac clock. |
| Command + 3 | Open Games when idle. |
| Command + 1 | Return to the board from Games or Clock view. |
| Command + [ | Return from video review to Games. |
| W, B or D | Stop recording immediately and save a White win, Black win or draw, respectively. Works in Clock view too. |
| Command + N | Set up the next game after stopping. |

## Data

| File | Contents |
|---|---|
| `board.txt` | Board display name at connection. |
| `game.csv` | Game number, participants by colour, score and winner. A win records the participant code, a draw records `draw`. If you set any game details, Scoresheet appends `event`, `venue`, `round` and `time_control`. Tests with no players, details or result omit the file. |
| `events.csv` | Each complete board message, including the first position and individual square updates, with the original bytes in hexadecimal. |
| `start.csv` | Time White lifted the piece that made the first legal move. Taking back that move clears the time. |
| `moves.csv` | One row per half move with SAN, UCI and receipt time. Check the last position if the app reports an unresolved move. |
| `moves.txt` | Space separated SAN for the study’s `raw/moves/<game>.txt`. The two move files appear once the first move is recognised. |
| `board.mov` | Optional silent video of the game. |
| `video.csv` | Presentation time of the first frame in monotonic nanoseconds on the Mac. |
| `warning.txt` | An unresolved final position or a board or video recording error, if present. |

Games shows the first lift time. Older recordings and sessions without a move show the first board message.
Film the opening press on the physical clock.
The recorder waits for the standard starting position before recognising moves. It revises the last move
if a piece slides through a legal square or a player takes the move back. The raw events stay unchanged.

The Mac timestamps each USB read in local time with its UTC offset, Unix milliseconds and monotonic
nanoseconds. Messages in a single read share a timestamp. Move time is the report of the piece on its
destination. For castling it is the report that completes the position.

Review subtracts `first_frame_monotonic_ns` in `video.csv` from `monotonic_ns` in `moves.csv`.
Changing the Mac wall clock during a game leaves these offsets unchanged. The physical clock press
can come later than the move. Check it in the video and measure board, camera and display delay
before interpreting small timing differences. Keep the study’s phone clock recording for the heart sensors.

## Licence

[Tatiana by sadsnake1](https://github.com/lichess-org/lila/blob/cae5887de50ff92cfc46060b0c0aace065f6c096/COPYING.md)
uses [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/). The squares use colours from the Taipei theme.
The four squares in the icon show the [DGT position for a White win](https://metrowestchess.org/community/knowledge/dgt_boards/52-e-board-end-of-game-king-placement.pdf).
The app includes the attribution, full piece and icon licence, Jeff Hlywa’s BSD 2-Clause licence in chess.js 1.4.0,
and the SIL Open Font Licences for Theme Serif and Atkinson Hyperlegible Next and Mono.
