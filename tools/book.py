"""Writes Resources/book.tsv: every position in the lichess opening list (CC0), with its opening name.
Openings that lose too much are left out, so a known trap is still rated as the mistake it is.
Usage: book.py <folder with a.tsv ... e.tsv from github.com/lichess-org/chess-openings>"""
import chess, chess.engine, chess.pgn, io, math, os, pathlib, sys
from concurrent.futures import ThreadPoolExecutor
sys.stdout.reconfigure(encoding='utf8')
SF=os.path.expanduser('~/Chessmaster/engine/stockfish.exe')
LIMIT=.10  # the "mistake" line in Classifier
def key(b): return ' '.join(b.fen().split()[:3])  # same as Position.bookKey
names={}; parents={}; boards={}
rows=[l.split('\t') for f in sorted(pathlib.Path(sys.argv[1]).glob('?.tsv')) for l in f.read_text('utf8').splitlines()[1:]]
rows=sorted(((n,[*chess.pgn.read_game(io.StringIO(p)).mainline_moves()]) for _,n,p in rows),key=lambda r:len(r[1]))
start=chess.Board(); boards[key(start)]=start
for name,moves in rows:
    b=chess.Board()
    for m in moves:
        k=key(b); b.push(m); boards.setdefault(key(b),b.copy(stack=False)); parents.setdefault(key(b),set()).add(k)
    names[key(b)]=name
def score(part):
    e=chess.engine.SimpleEngine.popen_uci(SF); out={}
    for k in part:
        if boards[k].is_game_over(): out[k]=0.0; continue
        s=e.analyse(boards[k],chess.engine.Limit(nodes=400000))['score'].relative
        out[k]=(1.0 if s.mate()>0 else 0.0) if s.is_mate() else 1/(1+math.exp(-.00368208*s.score()))
    e.quit(); return out
ks=list(boards); win={}
with ThreadPoolExecutor(10) as ex:
    for o in ex.map(score,[ks[i::10] for i in range(10)]): win.update(o)
# The mover's chance before, minus the mover's chance after. Only positions reached by sound moves stay.
start=key(chess.Board()); keep={start:''}; dropped=[]; todo=[start]; kids={}
for c,ps in parents.items():
    for p in ps: kids.setdefault(p,[]).append(c)
while todo:
    nxt=[]
    for p in todo:
        for c in kids.get(p,[]):
            if c in keep: continue
            if win[p]-(1-win[c])>LIMIT: dropped.append(names.get(c,'?')); continue
            keep[c]=names.get(c) or keep[p]; nxt.append(c)
    todo=nxt
del keep[start]
out=pathlib.Path(__file__).parent.parent/'Resources/book.tsv'
out.write_text(''.join(f'{k}\t{n}\n' for k,n in sorted(keep.items())),'utf8',newline='\n')
print(len(boards),'positions,',len(keep),'kept; refused moves:',len(dropped)); print('\n'.join(sorted(set(dropped))))
print('unnamed:',[k for k,n in keep.items() if not n][:10])
