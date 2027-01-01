# Brilliancy
Free, offline chess game review for iPhone. Play both sides on the board and every move is rated
from blunder to brilliant by Stockfish 17.1 running on the phone.

- `Sources/Core` chess rules, move rating, engine wrapper. `Sources/App` SwiftUI. `Engine` C bridge to Stockfish.
- `tools/tune.py` is the desktop prototype of the rating rules. `scripts/test-core.sh` runs the tests on a Mac.
- Every legal move is scored while the player thinks, so ratings show at once. Deeper searches then confirm them.
- `Resources/book.tsv` holds the book moves, made by `tools/book.py` from the lichess opening list (CC0).
- GitHub Actions builds the unsigned IPA and puts it in the `latest` release.

Stockfish and the piece drawings (Colin M.L. Burnett) are GPL, so this app is GPL-3.0 too.
