# Scoresheet

Scoresheet is a macOS app that reads a USB chessboard and displays the game. It also shows the time of the Mac in large
digits, so that a camera or eye tracking glasses can film it. Scoresheet saves what the Mac receives separately from the moves
it recognises. An optional webcam films the board and physical clock. The app runs offline.

## Installation

Scoresheet runs on Macs with Apple silicon or Intel and macOS 14 or later.

1. Download `Scoresheet.zip` from the [latest release](https://github.com/mcanzi/scoresheet/releases/latest).
   Unzip it and move `Scoresheet.app` to Applications before you open it, so that the recordings stay in one folder.
2. Open it. If macOS says that it cannot check the app, open System Settings, choose Privacy & Security and click Open Anyway
   ([Apple](https://support.apple.com/102445)). This is needed once for each version that Apple has not notarised.
3. Allow the camera when macOS asks, which happens when you first select one.

Only the DGT USB-C board has been tested with the reader.
Other USB boards must use the DGT serial protocol at 9600 baud, 8N1.

## Building

Use Swift 6 with the macOS 26 SDK or newer, Python 3 and `rsvg-convert`. With the app closed, run `make test` and `make bundle`.
The app holds both processor types and is not notarised. On Apple silicon with Rosetta, `make test arch=x86_64` runs the tests
as on an Intel Mac. About Scoresheet shows the version, build number and credits.
[NEWS.md](NEWS.md) lists the changes in each version.

To make a copy that opens on other Macs without a warning, join the Apple Developer Program and create a Developer ID Application
certificate. Store the login once with `xcrun notarytool store-credentials scoresheet`, then run
`make release identity="Developer ID Application: Name (Team)"`. It signs the app, sends it to Apple for notarisation, attaches the ticket
and writes a zip with the version in its name, such as `Scoresheet-0.2.0.zip`. Give this one to other people. A step that fails
stops the release and leaves an earlier zip as it was.

## Structure

- `Scoresheet.app` contains the reader, chess rules, pieces, fonts and licences. The zip contains the app alone.
- `resources/` holds both theme palettes, the fonts and a copy of the chess rules for offline builds.
- The selected recording folder contains one folder per game, named after the first board message. Games stay out of Git.
- `tatiana/` holds the original pieces and their licence. `tests/` holds the Swift checks.

## Settings

The opening card appears in the centre of the screen. The kings follow a square with rounded corners at a constant speed
for 2.4 seconds. Reduce Motion in macOS skips the animation.

Open Scoresheet > Settings with Command and the comma key. Changes apply at once. Scoresheet starts in dark mode.
Every window has a colour layer at 70% opacity over a blur. Reduce Transparency or Increase Contrast in macOS makes the background solid.
Choose Light here or under View > Light mode, or press Shift, Command and T. The app remembers your choice. The board keeps the same
colours in both modes.

Choose a writable folder for both game logs and video. Games and the suggestions for the next game use
that folder. Switching folders leaves files in place. If a drive is disconnected, reconnect it and click
the refresh arrow beside Board. The folder is locked during recording.

Use default restores `~/Library/Application Support/Scoresheet/recordings/` for the installed app.
The portable app defaults to `recordings/` beside the app. A folder you choose applies to both copies on this Mac.

## Accessibility

VoiceOver reads the board one rank at a time, starting at the top. Rotate changes the reading order along with the board.
Each move includes the player colour, move number, notation and time. A bar marks the current move and selected games.
In Keyboard shortcuts, each key and its action form one entry.

## Game details

New game shows the event, venue, round and time control beside Details. All four are optional. Click the pencil
to edit them. Scoresheet saves them with each new game until you change or clear them. Check the round before each
game. Time control is a description of the physical clock. The app displays Mac time.

## Running

1. Close any other board reader. Put the USB port on White’s left, connect the board and set up the pieces.
2. Enter the numbers for White and Black and check the game number. Leave both players blank for a test.
3. Check Board. Use the refresh arrow after changing devices. If several boards appear, select one.
   Name stays with the USB serial number. Missing or shared serial numbers use the port.
4. Camera starts at Off for each game. Select a camera and allow access when macOS asks.
   The crossed camera means video is off or unavailable.
   The preview below the controls shows the full frame. Check that the board and both clock displays are visible.
   Drag the diagonal arrow beside the preview to resize it. Double click the arrow or use the VoiceOver action Reset preview size to restore the default.
   Setup and Clock view share the size. Resizing leaves the saved video unchanged.
   Scoresheet saves nothing from the preview until you connect.
5. Click Connect. The first board message starts the raw log and optional silent video. Wait for Ready
   and, if filming, Recording video. If video fails, a warning appears and the board log continues.
6. Lift a white pawn or knight to begin. The setup preview closes. Returning the piece to its
   square resets the start. Clock view enlarges the Mac time for the cameras that film it and adds tenths of a second
   during a recording. The live board and last move appear at the bottom left. An active camera appears at the bottom right.
   Drag a window edge to resize it. Rotating the board on screen leaves the players unchanged.
7. After the last move appears, lift both kings before placing either in the centre. This avoids
   recording a legal king move. Leave both in place for one second. Scoresheet saves the result and
   stops the board log and video. Wait for Games before resetting the pieces.
8. Games lists recordings by day, newest first. A camera marks games with video. Click Review beside a game
   with moves or video. The folder beside a game opens its files in Finder. The folder in the toolbar opens
   the whole collection. Keep the files of a game together. Unknown players means that `game.csv` is damaged. The pencil repairs it.

| Result | Centre squares, either king first |
|---|---|
| White won | d5 and e4, both light |
| Black won | d4 and e5, both dark |
| Draw | One light and one dark, for example e4 and e5 |

The [DGT king signals](https://metrowestchess.org/community/knowledge/dgt_boards/52-e-board-end-of-game-king-placement.pdf)
apply after the first legal move. Move a king during the one second hold to cancel the signal.
You can still use Stop to choose a result or No result. Closing the window quits Scoresheet.
During a recording it asks first. Quitting or unplugging before a result leaves it blank.

New game suggests the same two players with colours swapped. For each pair the number follows their latest
game, even after restarting the app. A connection without moves or a result does not count. Change the
suggested number to start a new session with the same players.

## Review

Review opens on the starting position. If recording stopped with an unresolved position, it opens
on the last confirmed move. Click a move or use the arrow buttons to step through the game.
The outer buttons return to the start or jump to the last move.

The board follows the moves during video playback and when you drag the video slider. Selecting a move pauses the video at its receipt
time if the frame is available. You can still review the board if a move falls outside the video,
the video timing is missing or the game has no video. Playing the video and stepping through the moves leave the recording files unchanged.

## Corrections

Select a game in Games, or open it in Review, and click the pencil to correct the players, the game number, the result
or the details. Scoresheet rewrites `game.csv`. The moves, times and video stay as recorded. If `game.csv` is
damaged, the form shows what it holds. After saving, the damaged file stays in the folder as `game-damaged-<time>.csv`.

## PGN export

Click a game to select it, hold Shift or Command to select more, or click a date to select its games. Then choose Export PGN
in the Export menu. Without a selection, Scoresheet exports all games. In Review it exports the open game.

The file holds the players, date, result and details of each game, and `Recording` names its folder. `[%emt]` after a move
is the time since the previous move on the Mac clock. The first move has no time. A time control such as `10+5` becomes
`600+5`, because PGN counts seconds. Numbers below 180 count as minutes. An unfinished game has the result `*`. A game stops at
the first faulty move and a comment names it. Scoresheet leaves out games without moves or a result and games with a damaged
`game.csv` or `moves.csv`, and lists them.

## Table for R and Excel

Export table writes the same games into one CSV file with a row for every position, from the start to the end of each game.
The columns follow `read_pgn()` in the R package [rafflesia](https://github.com/mcanzi/rafflesia-r), without the clocks, marks and variations that Scoresheet does not
record, so its functions take the table as it is. This example needs readr, dplyr and rafflesia.

```r
games <- readr::read_csv("Scoresheet games.csv", guess_max = Inf,
                         col_types = readr::cols(round = "c", recording = "c"))
games |>
  dplyr::mutate(rafflesia::judge_moves(fen, played, cp_pgn, mate_pgn, best))
```

`guess_max` makes readr read the whole file before it chooses the column types, because a mate or a comment can be rare. `col_types`
keeps round 1.10 and the folder names as text. Other readers have to read empty cells as missing, for example
`read.csv("Scoresheet games.csv", na.strings = "")`.

In Excel, import the file with Data and From Text/CSV, as UTF-8 with commas between the columns and a point as the decimal sign.
A double click can garble names, and a German Excel reads 7.218 seconds as 7218.

| Column | Contents |
|---|---|
| `game` | Number of the game in the file. |
| `event`, `site`, `date`, `round`, `white`, `black`, `result`, `time_control` | Details of the game. The time control is in seconds. An unfinished game has no result. |
| `recording` | Folder of the recording. |
| `pair_game` | Game number of the two players. The PGN joins it to the round, as in `1.2`. |
| `ply` | Half moves played before the position, from 0. |
| `fen` | The position. |
| `played`, `san` | Move played in the position, in UCI and SAN. Empty at the end of the game. |
| `comment` | Why the moves stop, if one is faulty or the last position is unresolved. |
| `time` | Receipt time of the move on the Mac clock. |
| `spent` | Seconds since the previous move. Empty for the first move. |
| `cp_pgn`, `mate_pgn` | Evaluation of the position in hundredths of a pawn or moves to mate, positive for White. Empty for the starting position. |
| `best` | Best move in the position, in UCI. |
| `engine`, `depth` | Engine and depth of the evaluation. |

## Analysis

Analysis is optional and needs [Stockfish](https://stockfishchess.org/download/), which you install yourself, for example with
`brew install stockfish`. Scoresheet finds the Homebrew and MacPorts versions. Choose any other copy in Settings, where you
also set the depth. The default is 20. On a 14 core Apple silicon Mac, a game of 33 half moves took 46 seconds at depth 20 and
12 seconds at depth 16.

Select one or more games and click Analyse. Without a selection, Scoresheet analyses all games. Stockfish evaluates every position
on one thread, so the same version and depth give the same evaluations again. Several games run at once, on up to half of the
processor cores. The evaluations of a game go into `moves.csv` when the whole game is finished. The columns recorded during the game
stay as they were, and a new analysis replaces the old one.

With several games, Scoresheet skips those already analysed by the same version at the same depth. A single game is always analysed
again. Do this after editing `moves.csv` by hand, because the old evaluations stay until then. Click Analyse again to stop. Finished games stay
saved and the others stay unchanged. Connecting a board stops the analysis, and no analysis starts during a recording. A game that
cannot be analysed is named and does not stop the others.

Review shows the evaluations of an analysed game as a bar beside the board, a graph below it and a number beside the move. `+M4` means
that White mates in 4 moves, `-M4` that Black does. Small windows leave out the graph. The light part is the expected score of
White, by the [formula of Lichess](https://github.com/lichess-org/lila/pull/11148). Half means an even position. Click or drag in the graph to
move through the game. The chart button beside the arrows hides all three. Hatching marks positions without an
evaluation, such as the starting position.

## Keyboard

The toolbar uses icons. Hover for help or open the Game menu. Press ? or click Keyboard shortcuts at the bottom of
the window for this list. When editing a text field, finish typing before pressing ?.

| Key | Action |
|---|---|
| Command + Return | Connect the board and start recording. |
| Shift + Command + V | Switch video off or return to the selected camera. |
| Shift + Command + N | Set up the next game after stopping. |
| Shift + Command + W | Stop recording and save a White win. |
| Shift + Command + B | Stop recording and save a Black win. |
| Shift + Command + D | Stop recording and save a draw. |
| Command + 1 | Return to the board from Games or Clock view. |
| Command + 2 | Enlarge the Mac clock. |
| Command + 3 | Open Games when idle. |
| Esc | Go back one view. Recording continues. |
| Shift + Command + R | Rotate the board. |
| Shift + Command + T | Switch between dark and light mode. |
| ? | Show the keyboard shortcuts. |
| Shift + Command + I | Correct the players, result or details of the selected game. |
| Shift + Command + A | Analyse the selected games with Stockfish, or stop the analysis. |
| Shift + Command + E | Export the selected games as PGN. |
| Shift + Command + C | Export the selected games as a table for R or Excel. |
| Left arrow | Step back one move. |
| Right arrow | Step forward one move. |
| Shift + Command + G | Show or hide the evaluations. |
| Command + [ | Return to Games. |

## Data

| File | Contents |
|---|---|
| `board.txt` | Board display name at connection. |
| `game.csv` | Game number, participants by colour, score and winner. A win records the participant code, a draw records `draw`. If you set any game details, Scoresheet appends `event`, `venue`, `round` and `time_control`. Tests recorded without players, details or a result have no such file. |
| `events.csv` | Each complete board message, including the first position and individual square updates, with the original bytes in hexadecimal. |
| `start.csv` | Time White lifted the piece that made the first legal move. Taking back that move clears the time. |
| `moves.csv` | One row per half move with SAN, UCI and receipt time. Check the last position if the app reports an unresolved move. After an analysis the columns below follow. |
| `moves.txt` | Space separated SAN. The two move files appear once the first move is recognised. |
| `board.mov` | Optional silent video of the game. |
| `video.csv` | Presentation time of the first frame in monotonic nanoseconds on the Mac. |
| `warning.txt` | An unresolved final position or a board or video recording error, if present. |

An analysis adds five columns to `moves.csv`.

| Column | Contents |
|---|---|
| `cp` | Evaluation after the move in hundredths of a pawn, positive when White is better. |
| `mate` | Moves to mate after the move, positive when White mates. 0 is checkmate. A row has either `cp` or `mate`. From a faulty move onwards all five columns are empty. |
| `best` | Best move for the player in the position before the move, in UCI. |
| `engine` | Name and version of the engine. |
| `depth` | Depth reached. |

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
before interpreting small timing differences.

## Licence

The code uses the [MIT Licence](LICENSE). The pieces, the icon, the fonts and chess.js keep their own licences.
The licence of the pieces and the icon excludes commercial use.

[Tatiana by sadsnake1](https://github.com/lichess-org/lila/blob/cae5887de50ff92cfc46060b0c0aace065f6c096/COPYING.md)
uses [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/). The board and icon use the square colours in the [shared theme](https://github.com/mcanzi/theme).
The four squares in the icon show the [DGT position for a White win](https://metrowestchess.org/community/knowledge/dgt_boards/52-e-board-end-of-game-king-placement.pdf).
The app includes the MIT Licence, the attribution, full piece and icon licence, Jeff Hlywa’s BSD 2-Clause licence in chess.js 1.4.0,
and the SIL Open Font Licences for Theme Serif and Atkinson Hyperlegible Next and Mono.
