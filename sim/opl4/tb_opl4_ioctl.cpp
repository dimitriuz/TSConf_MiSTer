// opl4_ioctl: the download indices Main_MiSTer sends, what they load and
// whether the machine is reset for them.
#include <verilated.h>
#include <cstdio>
#include <memory>
#include "Vopl4_ioctl.h"

static int fails = 0;
#define CHECK(c, ...) do { if (!(c)) { fails++; std::printf("FAIL: " __VA_ARGS__); std::printf("\n"); } } while (0)

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    auto top = std::make_unique<Vopl4_ioctl>();
    struct { int index; bool moon; const char* what; } cases[] = {
        {0x0000, false, "boot0.rom"}, {0x0040, false, "boot1.rom (GS)"},
        {0x0080, true, "boot2.rom"},  {0x0002, true, "OSD F2 .rom"},
        {0x0042, true, "OSD F2 .bin"}, {0x0001, false, "another OSD file"},
    };
    for (auto& c : cases) {
        top->ioctl_index = c.index; top->ioctl_addr = 0x1FFFFF;
        top->ioctl_download = 1; top->ioctl_wr = 1; top->eval();
        CHECK(top->ld_act == c.moon, "%s: ld_act %d", c.what, top->ld_act);
        CHECK(top->ld_wr == c.moon, "%s: ld_wr %d", c.what, top->ld_wr);
        CHECK(top->core_dl == !c.moon, "%s: resets the machine: %d", c.what, top->core_dl);
        top->ioctl_download = 0; top->eval();
        CHECK(!top->ld_act && !top->ld_wr && !top->core_dl, "%s: active with no download", c.what);
    }
    top->ioctl_index = 0x0080; top->ioctl_addr = 0x400000;
    top->ioctl_download = 1; top->ioctl_wr = 1; top->eval();
    CHECK(top->ld_act && !top->ld_wr, "bytes past the 4 MB window are written");
    std::printf("tb_opl4_ioctl: %s\n", fails ? "FAIL" : "PASS");
    return fails ? 1 : 0;
}
