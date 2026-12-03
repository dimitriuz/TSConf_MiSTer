// opl4_bus: Z80-side decode, OPL4 status on #C4, NEW2 gating, wave writes.
#include <verilated.h>
#include <map>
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

// stand-ins for the neighbours: the engine's reg 3-6 memory pointer, and
// opl4_ddr's read-back port with its latency
static std::map<uint32_t, uint8_t> wmem;
static int e_reg = 0, e_mode = 0;
static uint32_t e_ptr = 0;
static int rb_count = -1;
static long long rb_requests = 0;
static void engine_model(int port, int d) {
    if (!(port & 1)) { e_reg = d; return; }
    if (e_reg == 2) e_mode = d & 1;
    if (e_reg == 3) e_ptr = (e_ptr & 0x00FFFF) | ((d & 0x3F) << 16);
    if (e_reg == 4) e_ptr = (e_ptr & 0x3F00FF) | (d << 8);
    if (e_reg == 5) e_ptr = (e_ptr & 0x3FFF00) | d;
    if (e_reg == 6 && e_mode) { wmem[e_ptr] = d; e_ptr = (e_ptr + 1) & 0x3FFFFF; }
}

static void cycle() {
    // cen_master: one tick every second clock
    top->cen_master = (phase ^= 1);
    top->rb_done = 0;
    if (top->rb_req) {
        if (rb_count < 0) { rb_count = 40; rb_requests++; }
        else if (rb_count == 0) { top->rb_done = 1; top->rb_data = wmem[top->rb_addr]; rb_count = -1; }
        else rb_count--;
    } else rb_count = -1;
    top->clk = 0; top->eval();
    if (top->cen_master) cens++;
    top->clk = 1; top->eval();
    if (top->eng_wr) {
        strokes.push_back({top->eng_port, top->eng_data});
        engine_model(top->eng_port, top->eng_data);
    }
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
// poll #C4 bit 0 as the plugin does; returns the clk cycles it took
static int wait_ready() {
    for (int t = 0; t < 2000; t++) {
        if (!(in(0xC4).val & 1)) return t;
    }
    return -1;
}
static void wreg(int r, int v) { wait_ready(); out(0x7E, r); wait_ready(); out(0x7F, v); }
static void set_addr(uint32_t a) { wreg(3, a >> 16); wreg(4, (a >> 8) & 0xFF); wreg(5, a & 0xFF); }
static void select(int r) { wait_ready(); out(0x7E, r); wait_ready(); }
static int rd7f() { wait_ready(); Rd r = in(0x7F); return r.en ? r.val : -1; }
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
    top->hold = 0;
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

    // ---- read-back ----
    top->opl3_status = 0; top->rom_loaded = 1;
    fm(1, 0x05, 0x03);      // the FM busy probes above wrote bank 1 reg 5 again
    idle(400);
    // (a) RAM round trip through register 6 with auto-increment
    wreg(2, 0x11); set_addr(0x200010);
    select(6);
    for (int v : {0xA1, 0xA2, 0xA3}) { wait_ready(); out(0x7F, v); }
    CHECK(wmem[0x200010] == 0xA1 && wmem[0x200012] == 0xA3, "upload %02x %02x", wmem[0x200010], wmem[0x200012]);
    set_addr(0x200010); select(6);
    int b0 = rd7f(), b1 = rd7f(), b2 = rd7f();
    CHECK(b0 == 0xA1 && b1 == 0xA2 && b2 == 0xA3, "read %02x %02x %02x", b0, b1, b2);
    // a write after reads lands where the chip's pointer is (0x200013)
    wait_ready(); out(0x7F, 0xB4); idle(100);
    CHECK(wmem[0x200013] == 0xB4, "write after read %02x ptr %06x", wmem[0x200013], e_ptr);
    wait_ready(); out(0x7F, 0xB5); idle(100);
    CHECK(wmem[0x200014] == 0xB5, "second write %02x", wmem[0x200014]);
    // (b) register read-back masks
    select(2); CHECK(rd7f() == 0x31, "reg 2 %02x", rd7f());
    wreg(3, 0xE0); select(3); CHECK(rd7f() == 0x20, "reg 3 %02x", rd7f());
    wreg(4, 0xC7); select(4); CHECK(rd7f() == 0x07, "reg 4 %02x", rd7f());
    select(0x68); CHECK(rd7f() == 0xFF, "other reg");
    CHECK(in(0x7E).val == 0xFF, "#7E read");
    // register 6 outside memory-access mode
    wreg(2, 0x10); select(6); CHECK(rd7f() == 0xFF, "reg 6 without MA");
    wreg(2, 0x11);
    // (c) beyond the SRAM, and the ROM with an empty socket: FF, no request
    set_addr(0x300000); long long q0 = rb_requests; select(6);
    CHECK(rd7f() == 0xFF && rb_requests == q0, "beyond: requests %lld", rb_requests - q0);
    wmem[0x000100] = 0x42; top->rom_loaded = 0;
    set_addr(0x000100); q0 = rb_requests; select(6);
    CHECK(rd7f() == 0xFF && rb_requests == q0, "empty socket");
    top->rom_loaded = 1; set_addr(0x000100); select(6);
    CHECK(rd7f() == 0x42, "rom byte");
    // (d) no wait states: BUSY covers the 40-clk memory and clears soon after
    set_addr(0x200010); wait_ready(); out(0x7E, 6);
    int polls = wait_ready();
    CHECK(polls >= 0 && polls < 20, "ready after %d polls", polls);
    CHECK(in(0x7F).val == 0xA1, "after poll");
    // wave reads before NEW2 are FF
    top->en = 0; idle(2); top->en = 1; idle(2);
    CHECK(in(0x7F).val == 0xFF, "read before NEW2");
    fm(1, 0x05, 0x03);

    // while the card initialises, BUSY is up
    idle(400); top->hold = 1; CHECK(in(0xC4).val & 1, "hold not busy"); top->hold = 0;
    CHECK(!(in(0xC4).val & 1), "busy after hold");

    // switching the card off forgets NEW2
    top->en = 0; idle(2); top->en = 1; idle(2);
    CHECK(!top->new2, "NEW2 survived the switch");

    std::printf("tb_opl4_bus: %s\n", fails ? "FAIL" : "PASS");
    return fails ? 1 : 0;
}
