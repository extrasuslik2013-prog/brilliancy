#include "sfbridge.h"

#include <cstdlib>
#include <fstream>
#include <map>
#include <memory>
#include <sstream>
#include <string>
#include <vector>

#include "Stockfish/bitboard.h"
#include "Stockfish/engine.h"
#include "Stockfish/evaluate.h"
#include "Stockfish/misc.h"
#include "Stockfish/position.h"

using namespace Stockfish;

static std::unique_ptr<Engine> engine;

static void set_option(const std::string& name, const std::string& value) {
    std::istringstream is("name " + name + " value " + value);
    engine->get_options().setoption(is);
}

int sf_start(const char* net_dir, int threads, int hash_mb) {
    if (engine) return 1;
    const std::string dir = std::string(net_dir) + "/";
    // Stockfish exits the whole process if a network is missing, so check first.
    for (const char* f : {EvalFileDefaultNameBig, EvalFileDefaultNameSmall})
        if (!std::ifstream(dir + f, std::ios::binary)) return 0;
    Bitboards::init();
    Position::init();
    engine = std::make_unique<Engine>(dir + "app");
    engine->set_on_update_no_moves([](const auto&) {});
    engine->set_on_iter([](const auto&) {});
    engine->set_on_bestmove([](std::string_view, std::string_view) {});
    engine->set_on_update_full([](const auto&) {});
    set_option("Threads", std::to_string(threads));
    set_option("Hash", std::to_string(hash_mb));
    return 1;
}

void sf_analyze(const char* fen, const char* moves, int movetime_ms, long long max_nodes, int max_depth, int multipv, sf_line_fn fn, void* ctx) {
    if (!engine) return;
    engine->wait_for_search_finished();
    set_option("MultiPV", std::to_string(multipv));
    std::vector<std::string> list;
    std::istringstream is(moves);
    for (std::string m; is >> m;) list.push_back(m);
    struct Exact { int depth, cp, has_mate, mate; };
    std::map<std::string, Exact> exact;
    engine->set_on_update_full([fn, ctx, exact](const Engine::InfoFull& i) mutable {
        if (i.pv.empty()) return;
        int cp = 0, has_mate = 0, mate = 0;
        if (i.score.is<Score::Mate>()) {
            const int plies = i.score.get<Score::Mate>().plies;
            has_mate = 1;
            mate = (plies > 0 ? plies + 1 : plies) / 2;
        } else if (i.score.is<Score::Tablebase>()) {
            cp = i.score.get<Score::Tablebase>().win ? 20000 : -20000;
        } else {
            cp = i.score.get<Score::InternalUnits>().value;
        }
        const std::string first(i.pv.substr(0, i.pv.find(' ')));
        Exact e{i.depth, cp, has_mate, mate};
        // The move being searched when time runs out only has a bound. Its last finished score is better.
        if (i.bound.empty()) exact[first] = e;
        else if (auto it = exact.find(first); it != exact.end()) e = it->second;
        fn(ctx, int(i.multiPV), e.depth, e.cp, e.has_mate, e.mate, first.c_str());
    });
    engine->set_position(fen, list);
    Search::LimitsType limits;
    limits.startTime = now();
    limits.movetime = movetime_ms;
    limits.nodes = max_nodes;  // 0 means no limit
    limits.depth = max_depth;
    engine->go(limits);
    engine->wait_for_search_finished();
}

void sf_stop(void) {
    if (engine) engine->stop();
}
