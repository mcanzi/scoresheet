# 0.2.0

## Unreleased changes since 0.2.0

- The app and icon read their square colours directly from the shared theme. Their colours stay the same.
- Scoresheet opens with a card in the centre of the screen. The kings move at a constant speed around a square with rounded corners.
- Rotate and Keyboard shortcuts have larger labels and buttons. The icon buttons in New game, Games and Review are easier to click.
- The window colour is 70% opaque. Grey text is lighter in dark mode. Increase Contrast and Reduce Transparency both give a solid background.
- VoiceOver can read the board by rank and each shortcut with its action. A bar marks selected games and the current move.

## Changes in 0.2.0

- Games can be exported as PGN, with move times, the time control and evaluations. They can also be exported as one CSV table for R and Excel, with a row for every position.
- Stockfish can analyse one game or several at once. It is optional and installed separately. The evaluations go into `moves.csv` after the recorded columns, which stay as they are.
- Review shows the evaluations of an analysed game as a bar beside the board, a graph below it and a number beside the move. One button hides all three.
- Review opens games without video too. It steps through the moves with buttons or the arrow keys, and the board follows the video.
- The players, game number, result and details of a saved game can be corrected, also when `game.csv` is damaged.
- Clock view shows tenths of a second during a recording. The board, the last move and the camera appear below the time.
- The app has a light mode, and the desktop shows faintly through the windows. The two kings of the icon circle each other while the app opens.
- The camera preview can be resized.
- The event, venue, round and time control moved from Settings to New game. Changes in Settings apply at once.
- All letter shortcuts use Shift and Command, for example Shift, Command and W for a White win. The ? key lists all shortcuts.
- Closing the window or quitting during a recording asks first.
- The app runs on Intel Macs and on Apple silicon.
- The code has the MIT Licence.

# 0.1.0

- First version. It records the moves of a DGT USB board with the times on the Mac clock and an optional silent video.
