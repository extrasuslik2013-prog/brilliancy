#pragma once
#ifdef __cplusplus
extern "C" {
#endif
// Called for every finished search line. rank is 1 for the best line, 2 for the runner-up.
// mate is in moves and only valid when has_mate is set. pv holds the first move in UCI form.
typedef void (*sf_line_fn)(void* ctx, int rank, int depth, int cp, int has_mate, int mate, const char* move);

// net_dir must contain the two .nnue files. Returns 0 if it cannot start.
int  sf_start(const char* net_dir, int threads, int hash_mb);
// Blocks until the search ends, at the first limit reached (max_nodes 0 means none). moves is a space-separated UCI list played from fen.
void sf_analyze(const char* fen, const char* moves, int movetime_ms, long long max_nodes, int max_depth, int multipv, sf_line_fn fn, void* ctx);
void sf_stop(void);
#ifdef __cplusplus
}
#endif
