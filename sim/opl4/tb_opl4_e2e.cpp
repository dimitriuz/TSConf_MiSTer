// opl4 top, end to end: what the Wild Commander VGMPlay plugin does, against
// the DDR model - upload a sample into wave RAM while polling BUSY, play it,
// re-load the wave ROM underneath, switch the card off and on.
#include <verilated.h>
#include <cmath>
#include <cstdlib>
#include <memory>
#include <vector>
#include "Vopl4.h"
#include "ddr_model.h"

static constexpr uint32_t ROMQ = 0x06000000u, RAMQ = 0x06080000u;
static constexpr double CLK_HZ = 84000000.0;
static int fails = 0;
static std::unique_ptr<Vopl4> top;
static DdrModel ddr;
static long long clks = 0, stbs = 0, nonzero = 0, first_stb = -1, last_stb = 0;

static void cycle() {
    top->clk = 0; ddr.drive(*top); top->eval();
    ddr.sample(*top);
    top->clk = 1; top->eval();
    clks++;
    if (top->smp_stb) {
        stbs++;
        if (first_stb < 0) first_stb = clks;
        last_stb = clks;
    }
    if (top->smp_l || top->smp_r) nonzero++;
}
static void idle(long long n) { for (long long i = 0; i < n; i++) cycle(); }

static void out(int port, int val) {
    top->a = port; top->d_in = val; top->iorq = 1; idle(3);
    top->wr_n = 0;
    top->opl3_wr = (port & 0xFC) == 0xC4; top->opl3_a = port & 3; top->opl3_d = val;
    idle(24);
    top->wr_n = 1; top->opl3_wr = 0; idle(2);
    top->iorq = 0; idle(4);
}
static int in(int port) {
    top->a = port; top->iorq = 1; idle(3);
    top->rd_n = 0; idle(6);
    int v = top->dout_en ? top->dout : -1;
    idle(2); top->rd_n = 1; top->iorq = 0; idle(4);
    return v;
}
static bool chip_wait() {
    for (int t = 0; t < 400000; t++) {
        int s = in(0xC4);
        if (s < 0 || !(s & 1)) return true;
    }
    CHECK(false, "BUSY never cleared");
    return false;
}
static void wreg(int r, int v) { chip_wait(); out(0x7E, r); chip_wait(); out(0x7F, v); }
static void new2() { chip_wait(); out(0xC6, 0x05); chip_wait(); out(0xC7, 0x03); }
static void set_addr(uint32_t a) { wreg(3, a >> 16); wreg(4, (a >> 8) & 0xFF); wreg(5, a & 0xFF); }
static void upload(uint32_t a, const std::vector<uint8_t>& d) {
    set_addr(a);
    wreg(2, 0x11);
    chip_wait(); out(0x7E, 0x06);
    for (uint8_t b : d) { chip_wait(); out(0x7F, b); }
    wreg(2, 0x10);
}
static uint8_t ram_byte(uint32_t chip) {
    uint32_t o = chip - 0x200000;
    return ddr.byte(RAMQ + (o >> 3), o & 7);
}
static int read_ram(uint32_t a) {
    set_addr(a);
    wreg(2, 0x11);
    chip_wait(); out(0x7E, 0x06); chip_wait();
    int v = in(0x7F);
    wreg(2, 0x10);
    return v;
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    top = std::make_unique<Vopl4>();
    top->rd_n = 1; top->wr_n = 1;
    ddr.latency = 30;
    top->en = 1;
    top->reset = 1; idle(20); top->reset = 0; idle(20);
    CHECK((in(0xC4) & 1) == 1, "not busy while the wave RAM is cleared");

    new2();
    chip_wait();
    new2();             // after the clear: the plugin's own init
    // header of wave 384 at the RAM base (bank 4), 4 KB of 8-bit saw behind it
    std::vector<uint8_t> hdr = {0x20, 0x01, 0x00, 0x00, 0x00, 0xF0, 0x00,
                                0x00, 0xC6, 0xA4, 0x04, 0x00};
    std::vector<uint8_t> smp(4096);
    for (size_t i = 0; i < smp.size(); i++) smp[i] = (uint8_t)((i * 5) ^ 0x7B);
    upload(0x200000, hdr);
    upload(0x200100, smp);
    idle(5000);
    bool ok = true;
    for (size_t i = 0; i < hdr.size(); i++) ok &= ram_byte(0x200000 + i) == hdr[i];
    CHECK(ok, "header in DDR");
    int bad = 0;
    for (size_t i = 0; i < smp.size(); i++) bad += ram_byte(0x200100 + i) != smp[i];
    CHECK(bad == 0, "%d sample bytes wrong", bad);
    CHECK(read_ram(0x200105) == smp[5], "read-back");

    // one note: channel 0, wave 384
    nonzero = 0;
    wreg(0x20, 0x41); wreg(0x38, 0x22); wreg(0x50, 0x00);
    wreg(0x08, 0x80); wreg(0x50, 0x01); wreg(0x68, 0x80);
    idle(100000);
    stbs = 0; first_stb = -1; nonzero = 0;
    idle(1000000);
    double hz = (stbs - 1) * CLK_HZ / (double)(last_stb - first_stb);
    CHECK(std::fabs(hz - 44100.0) < 44100.0 * 0.005, "sample rate %.1f", hz);
    CHECK(nonzero > 100000, "silent: %lld", nonzero);

    // a ROM download while playing: quiet, nothing hangs, RAM stays
    top->ld_act = 1; idle(100);
    nonzero = 0;
    for (uint32_t i = 0; i < 2048; i++) {
        top->ld_wr = 1; top->ld_addr = i; top->ld_data = (uint8_t)(i ^ 0xA5); cycle();
        top->ld_wr = 0;
        for (int t = 0; t < 500; t++) { cycle(); if (!top->ld_wait) break; }
        idle(3);
    }
    CHECK(nonzero == 0, "noise during the download: %lld", nonzero);
    top->ld_act = 0; idle(5000);
    CHECK(ddr.byte(ROMQ + 0, 0) == 0xA5 && ddr.byte(ROMQ + 255, 7) == (uint8_t)(2047 ^ 0xA5), "ROM bytes");
    CHECK((in(0xC4) & 1) == 0, "busy after the download");
    CHECK(ram_byte(0x200100 + 77) == smp[77], "RAM lost by a ROM load");
    new2();
    CHECK(read_ram(0x200105) == smp[5], "RAM read after the load");
    set_addr(0x000003); wreg(2, 0x11); chip_wait(); out(0x7E, 6); chip_wait();
    CHECK(in(0x7F) == (3 ^ 0xA5), "ROM read after the load");
    wreg(2, 0x10);

    // switch the card off and on: gone, then back with empty RAM
    top->en = 0; idle(100);
    CHECK(in(0xC4) == -1 && !top->dout_en, "claimed while off");
    top->en = 1; idle(10);
    chip_wait();
    new2();
    CHECK(read_ram(0x200105) == 0, "RAM not cleared");
    CHECK(ram_byte(0x200100 + 77) == 0, "DDR not cleared");

    // a core reset keeps the loaded ROM
    top->reset = 1; idle(50); top->reset = 0; idle(50);
    chip_wait(); new2();
    set_addr(0x000003); wreg(2, 0x11); chip_wait(); out(0x7E, 6); chip_wait();
    CHECK(in(0x7F) == (3 ^ 0xA5), "ROM forgotten by a reset");

    // DDR3 stuck busy while the Z80 writes without polling: writes get
    // dropped, and that must show until the next reset
    CHECK(!top->ovf, "overflow flagged in normal use");
    chip_wait(); new2();
    set_addr(0x200000); wreg(2, 0x11); chip_wait(); out(0x7E, 6);
    ddr.busy_left = 200000;
    for (int i = 0; i < 300; i++) out(0x7F, i & 0xFF);
    CHECK(top->ovf, "dropped writes not flagged");
    idle(250000);
    CHECK(top->ovf, "flag not sticky");
    top->reset = 1; idle(50); top->reset = 0; idle(50);
    CHECK(!top->ovf, "flag survives a reset");

    CHECK(ddr.errors == 0, "DDR protocol errors %lld", ddr.errors);
    std::printf("tb_opl4_e2e: %s (rate %.1f Hz)\n", fails ? "FAIL" : "PASS", hz);
    return fails ? 1 : 0;
}
