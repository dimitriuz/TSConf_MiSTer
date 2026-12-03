// opl4_bus: Z80-side decode, OPL4 status on #C4, NEW2 gating, wave writes.
#include <verilated.h>
#include <memory>
#include <utility>
#include <vector>
#include "Vopl4_bus.h"
#include "ddr_model.h"

static int fails = 0;
static std::unique_ptr<Vopl4_bus> top;
static std::vector<std::pair<int, int>> strokes;    // {port, data} to the engine
static long long cens = 0;
static int phase = 0;

static void cycle() {
    // cen_master: one tick every second clock
    top->cen_master = (phase ^= 1);
    top->clk = 0; top->eval();
    if (top->cen_master) cens++;
    top->clk = 1; top->eval();
    if (top->eng_wr) strokes.push_back({top->eng_port, top->eng_data});
}
static void idle(int n) { for (int i = 0; i < n; i++) cycle(); }

// A Z80 OUT: the strobes stay up for many clk cycles
static void out(int port, int val) {
    top->a = port; top->din = val; top->iorq = 1; idle(3);
    top->wr_n = 0;
    top->opl3_wr = (port & 0xFC) == 0xC4; top->opl3_a = port & 3; top->opl3_d = val;
    idle(24);
    top->wr_n = 1; top->opl3_wr = 0; idle(2);
    top->iorq = 0; idle(4);
}
struct Rd { int en, val; };
static Rd in(int port) {
    top->a = port; top->iorq = 1; idle(3);
    top->rd_n = 0; idle(6);
    Rd r{top->dout_en, top->dout};
    idle(2); top->rd_n = 1; top->iorq = 0; idle(4);
    return r;
}
static void fm(int bank, int reg, int val) { out(bank ? 0xC6 : 0xC4, reg); out(bank ? 0xC7 : 0xC5, val); }
// how many cen_master ticks #C4 bit 0 / bit 1 stay set after the strobe edge
static long long busy_ticks(int port, int val, int bit) {
    top->a = port; top->din = val; top->iorq = 1; idle(3);
    top->wr_n = 0;
    top->opl3_wr = (port & 0xFC) == 0xC4; top->opl3_a = port & 3; top->opl3_d = val;
    long long c0 = cens;
    idle(2);
    top->wr_n = 1; top->opl3_wr = 0; top->iorq = 0; idle(1);
    top->a = 0xC4; top->iorq = 1; top->rd_n = 0;
    long long n = -1;
    for (int t = 0; t < 1000; t++) {
        cycle();
        if (!((top->dout >> bit) & 1)) { n = cens - c0; break; }
    }
    top->rd_n = 1; top->iorq = 0; idle(4);
    return n;
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    top = std::make_unique<Vopl4_bus>();
    top->rd_n = 1; top->wr_n = 1; top->opl3_status = 0;
    top->reset = 1; idle(4); top->reset = 0; idle(4);

    // (a) disabled, or the TR-DOS gate: not our ports
    top->en = 0; idle(2);
    CHECK(in(0xC4).en == 0, "#C4 claimed while off");
    top->a = 0x7F; top->iorq = 1; top->eval(); CHECK(!top->wave_en, "#7F claimed while off"); top->iorq = 0;
    fm(1, 0x05, 0x03); out(0x7E, 0x08); out(0x7F, 0x12);
    CHECK(strokes.empty() && !top->new2, "writes while off");
    top->en = 1; top->dos_gate = 1; idle(2);
    CHECK(in(0xC4).en == 0, "#C4 claimed under DOS");
    top->a = 0x7F; top->iorq = 1; top->eval(); CHECK(!top->wave_en, "#7F claimed under DOS"); top->iorq = 0;
    top->dos_gate = 0; idle(2);
    top->a = 0x7F; top->iorq = 1; top->eval(); CHECK(top->wave_en, "#7F not claimed");
    top->a = 0x7E; top->eval(); CHECK(top->wave_en, "#7E not claimed");
    top->a = 0x7D; top->eval(); CHECK(!top->wave_en, "#7D claimed");
    top->iorq = 0; idle(2);

    // (b) before NEW2 the wave section ignores everything
    out(0x7E, 0x08); out(0x7F, 0x12);
    CHECK(strokes.empty(), "%zu strokes before NEW2", strokes.size());
    CHECK((in(0xC4).val & 1) == 0, "busy from an ignored write");
    // bank 0 reg 5 is not NEW2
    fm(0, 0x05, 0x03); CHECK(!top->new2, "bank 0 set NEW2");

    // (c) NEW2 through bank 1 reg 5; then one latch and one write stroke
    fm(1, 0x05, 0x03); CHECK(top->new2, "NEW2 not set");
    idle(300); strokes.clear();
    out(0x7E, 0x68); idle(300); out(0x7F, 0x80);
    CHECK(strokes.size() == 2, "%zu strokes", strokes.size());
    if (strokes.size() == 2) {
        CHECK((strokes[0].first & 1) == 0 && strokes[0].second == 0x68, "latch %d %02x", strokes[0].first, strokes[0].second);
        CHECK((strokes[1].first & 1) == 1 && strokes[1].second == 0x80, "write %d %02x", strokes[1].first, strokes[1].second);
    }

    // (d) BUSY / LD windows in master-clock ticks
    idle(400);
    long long n = busy_ticks(0x7F, 0x80, 0);
    CHECK(n >= 87 && n <= 89, "wave write busy %lld", n);
    idle(400);
    CHECK(busy_ticks(0x7F, 0x80, 1) <= 2, "LD set by a register write");
    out(0x7E, 0x02); out(0x7F, 0x11); out(0x7E, 0x06); idle(400);
    n = busy_ticks(0x7F, 0xAA, 0); CHECK(n >= 27 && n <= 29, "mem write busy %lld", n);
    idle(400);
    n = busy_ticks(0x7F, 0xAA, 1); CHECK(n >= 27 && n <= 29, "mem write LD %lld", n);
    out(0x7E, 0x02); out(0x7F, 0x10); idle(400);
    n = busy_ticks(0xC5, 0x20, 0); CHECK(n >= 55 && n <= 57, "FM write busy %lld", n);
    idle(400);
    n = busy_ticks(0xC7, 0x00, 0); CHECK(n >= 55 && n <= 57, "FM bank 1 busy %lld", n);
    idle(400);

    // (e) the OPL3 timer flags stay; bits 1:0 are the OPL4's
    top->opl3_status = 0xC3;
    Rd r = in(0xC4);
    CHECK(r.en == 1 && r.val == 0xC0, "status %d %02x", r.en, r.val);
    CHECK(in(0xC5).en == 0 && in(0xC6).en == 0, "other FM ports claimed");

    // switching the card off forgets NEW2
    top->en = 0; idle(2); top->en = 1; idle(2);
    CHECK(!top->new2, "NEW2 survived the switch");

    std::printf("tb_opl4_bus: %s\n", fails ? "FAIL" : "PASS");
    return fails ? 1 : 0;
}
