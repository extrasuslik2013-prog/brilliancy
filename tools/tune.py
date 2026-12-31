"""Prototype of the move-rating rules (Sources/Core/Classifier.swift is the port).
Runs well-known games through desktop Stockfish. Games run in parallel."""
import chess, chess.engine, chess.pgn, io, math, os, sys
from concurrent.futures import ThreadPoolExecutor
SF=os.path.expanduser('~/Chessmaster/engine/stockfish.exe')
V={1:1,2:3,3:3,4:5,5:9,6:100}
GAMES={
'Opera':'1.e4 e5 2.Nf3 d6 3.d4 Bg4 4.dxe5 Bxf3 5.Qxf3 dxe5 6.Bc4 Nf6 7.Qb3 Qe7 8.Nc3 c6 9.Bg5 b5 10.Nxb5 cxb5 11.Bxb5+ Nbd7 12.O-O-O Rd8 13.Rxd7 Rxd7 14.Rd1 Qe6 15.Bxd7+ Nxd7 16.Qb8+ Nxb8 17.Rd8# 1-0',
'Byrne-Fischer':'1.Nf3 Nf6 2.c4 g6 3.Nc3 Bg7 4.d4 O-O 5.Bf4 d5 6.Qb3 dxc4 7.Qxc4 c6 8.e4 Nbd7 9.Rd1 Nb6 10.Qc5 Bg4 11.Bg5 Na4 12.Qa3 Nxc3 13.bxc3 Nxe4 14.Bxe7 Qb6 15.Bc4 Nxc3 16.Bc5 Rfe8+ 17.Kf1 Be6 18.Bxb6 Bxc4+ 19.Kg1 Ne2+ 20.Kf1 Nxd4+ 21.Kg1 Ne2+ 22.Kf1 Nc3+ 23.Kg1 axb6 24.Qb4 Ra4 25.Qxb6 Nxd1 0-1',
'Scholar':'1.e4 e5 2.Bc4 Nc6 3.Qh5 Nf6 4.Qxf7# 1-0',
'Legal':'1.e4 e5 2.Nf3 d6 3.Bc4 Bg4 4.Nc3 g6 5.Nxe5 Bxd1 6.Bxf7+ Ke7 7.Nd5# 1-0',
'Quiet':'1.d4 d5 2.c4 e6 3.Nc3 Nf6 4.cxd5 exd5 5.Bg5 Be7 6.e3 O-O 7.Bd3 Nbd7 8.Nge2 Re8 9.O-O Nf8 10.f3 c6 11.Bxf6 Bxf6 12.e4 dxe4 13.fxe4 Bg4 1-0',
'Hangs':'1.e4 e5 2.Nf3 Nc6 3.Bc4 Nd4 4.Nxe5 Qg5 5.Nxf7 Qxg2 6.Rf1 Qxe4+ 7.Be2 Nf3# 0-1',
}
def win(s):
    if s.is_mate(): return 1.0 if s.mate()>0 else 0.0
    return 1/(1+math.exp(-0.00368208*s.score()))
def see(b,sq):
    p=b.piece_at(sq); m=[m for m in b.legal_moves if m.to_square==sq]
    if not p or not m: return 0
    a=min(m,key=lambda m:V[b.piece_type_at(m.from_square)])
    b.push(a); r=V[p.piece_type]-see(b,sq); b.pop(); return max(0,r)
def offered(b,mv):
    "Material (points) the mover leaves up for grabs, net of what the move captured."
    me=b.turn; cap=b.piece_type_at(mv.to_square); got=V[cap] if cap else (1 if b.is_en_passant(mv) else 0)
    if mv.promotion: return 0
    b.push(mv); worst=0
    for sq,p in b.piece_map().items():
        if p.color==me and p.piece_type not in(1,6): worst=max(worst,see(b,sq))
    b.pop(); return worst-got
def rate(b,mv,before,after,last_to):
    """before: list of (move,score) top2 pov mover; after: win prob for mover after move"""
    best=win(before[0][1]); isbest=mv==before[0][0]
    if isbest: w=best
    elif len(before)>1 and mv==before[1][0]: w=win(before[1][1])
    else: w=after
    loss=0 if isbest else max(0,best-w)
    if loss>.20: k='BLUNDER'
    elif loss>.10: k='mistake'
    elif loss>.05: k='inaccuracy'
    else:
        k='best' if isbest or loss<=.005 else 'good'
        n=b.legal_moves.count()
        second=win(before[1][1]) if len(before)>1 else None
        alt=second if isbest else best
        if n>1 and loss<=.02 and w>=.5 and alt is not None and alt<.97 and offered(b,mv)>=2: k='BRILLIANT!!'
        elif isbest and n>1 and second is not None and best-second>.12 and best>=.45 and mv.to_square!=last_to: k='STRONG!'
    return k,loss,w
def run(name):
    g=chess.pgn.read_game(io.StringIO(GAMES[name])); b=g.board(); out=[]; res=[]
    e=chess.engine.SimpleEngine.popen_uci(SF); e.configure({'Threads':1,'Hash':64})
    mvs=list(g.mainline_moves()); infos=[]
    for i in range(len(mvs)+1):
        infos.append(None if b.is_game_over() else [(x['pv'][0],x['score'].relative) for x in e.analyse(b,chess.engine.Limit(time=T),multipv=2)])
        if i<len(mvs): b.push(mvs[i])
    over=b.is_checkmate(); e.quit(); b=g.board(); last=None
    for i,m in enumerate(mvs):
        a=(1.0 if over else .5) if infos[i+1] is None else 1-win(infos[i+1][0][1])
        k,l,w=rate(b,m,infos[i],a,last)
        res.append(f"{b.fullmove_number}{'.' if b.turn else '...'}{b.san(m)} {k} -{l*100:.0f}% off={offered(b,m)} best={b.san(infos[i][0][0])}")
        cap=b.is_capture(m); b.push(m); last=m.to_square if cap else None
    return name,res
T=float(sys.argv[1]) if len(sys.argv)>1 else .4
if __name__=='__main__':
    with ThreadPoolExecutor(6) as ex:
        for n,r in ex.map(run,GAMES): print('##',n); print('\n'.join(r))
