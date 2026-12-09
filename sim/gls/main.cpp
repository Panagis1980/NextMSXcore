// Gate-level simulation driver (Verilator) for the synthesized MSX2 netlist.
//   gls FRAMES OUTDIR [resource FILE PAGE]... [sd0 IMAGE] [sd1 IMAGE]
// env GLS_KEYS="frame:row:col ..." presses a Next membrane key (row 0-7 driven
// by keyb_row, column 0-6) for 3 frames from that frame on.
// Clocks (unit u = 1/2150 MHz): master 21.5 MHz (half 50u), pix 26.875 MHz
// (half 40u), pix_ph = pix delayed by 7u (29.25 deg = 3.25 ns), tmds 134.375 MHz
// (half 8u, only with GLS_TMDS=1). SRAM: 2M x 16, loaded like the Next firmware
// (16 KiB pages, byte address = page * 16384 + offset, even bytes on D7:0).
// Output: OUTDIR/raw_NNN.ppm, one per VGA frame (vsync to vsync, all pixels
// from hsync to hsync), and gls_log.txt lines on stdout.
#include "Vgls_tb.h"
#include "Vgls_tb___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#include <deque>

// SD card in SPI mode (mode 0): CMD0/8/55/41/58/16/17, SDHC block addressing.
struct SDCard {
    std::vector<uint8_t> img;
    std::deque<uint8_t> out;
    std::vector<uint8_t> cmd;
    bool acmd = false, loaded = false;
    int rbits = 0, reads = 0;
    uint8_t rin = 0, cur = 0xFF;
    bool open(const char *fn) {
        FILE *f = fopen(fn, "rb");
        if (!f) return false;
        fseek(f, 0, SEEK_END); long n = ftell(f); fseek(f, 0, SEEK_SET);
        img.resize(n);
        if (fread(img.data(), 1, n, f) != (size_t)n) return false;
        fclose(f);
        printf("SD image %s: %ld bytes\n", fn, n);
        return true;
    }
    uint8_t pop() { if (out.empty()) return 0xFF; uint8_t b = out.front(); out.pop_front(); return b; }
    void byte(uint8_t b) {
        if (cmd.empty() && (b & 0xC0) != 0x40) return;
        cmd.push_back(b);
        if (cmd.size() < 6) return;
        int c = cmd[0] & 0x3F;
        uint32_t arg = (cmd[1] << 24) | (cmd[2] << 16) | (cmd[3] << 8) | cmd[4];
        bool a = acmd; acmd = false;
        cmd.clear();
        out.clear();
        out.push_back(0xFF);
        switch (c) {
        case 0:  out.push_back(0x01); break;
        case 8:  for (uint8_t x : {0x01, 0x00, 0x00, 0x01, 0xAA}) out.push_back(x); break;
        case 55: out.push_back(0x01); acmd = true; break;
        case 41: out.push_back(a ? 0x00 : 0x04); break;
        case 58: for (uint8_t x : {0x00, 0xC0, 0xFF, 0x80, 0x00}) out.push_back(x); break;
        case 16: out.push_back(0x00); break;
        case 17:
            reads++;
            for (uint8_t x : {0x00, 0xFF, 0xFF, 0xFE}) out.push_back(x);
            for (uint32_t i = 0; i < 512; i++) {
                uint64_t o = (uint64_t)arg * 512 + i;
                out.push_back(o < img.size() ? img[o] : 0);
            }
            out.push_back(0); out.push_back(0);
            break;
        default: out.push_back(0x04);
        }
    }
};
static SDCard sd[2];
static bool sd_on[2];

static std::vector<uint16_t> sram(1 << 21, 0);

static void load(const char *file, int page) {
    FILE *f = fopen(file, "rb");
    if (!f) { fprintf(stderr, "cannot open %s\n", file); exit(1); }
    uint32_t a = page * 16384u;
    int c, n = 0;
    while ((c = fgetc(f)) != EOF) {
        uint16_t &w = sram[(a >> 1) & 0x1FFFFF];
        if (a & 1) w = (w & 0x00FF) | (c << 8); else w = (w & 0xFF00) | c;
        a++; n++;
    }
    fclose(f);
    printf("loaded %s: %d bytes at page %d\n", file, n, page);
}

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    if (argc < 3) { fprintf(stderr, "usage: gls FRAMES OUTDIR [resource FILE PAGE]...\n"); return 1; }
    int frames = atoi(argv[1]);
    std::string out = argv[2];
    for (int i = 3; i < argc;) {
        if (!strcmp(argv[i], "resource") && i + 2 < argc) { load(argv[i + 1], atoi(argv[i + 2])); i += 3; }
        else if ((!strcmp(argv[i], "sd0") || !strcmp(argv[i], "sd1")) && i + 1 < argc) {
            int n = argv[i][2] - '0';
            if (!sd[n].open(argv[i + 1])) { fprintf(stderr, "cannot open %s\n", argv[i + 1]); return 1; }
            sd_on[n] = true; i += 2;
        } else i++;
    }
    // key schedule
    struct Key { int frame, row, col; };
    std::vector<Key> keys;
    if (getenv("GLS_KEYS")) {
        std::string ks = getenv("GLS_KEYS");
        size_t p = 0;
        while (p < ks.size()) {
            Key k;
            if (sscanf(ks.c_str() + p, "%d:%d:%d", &k.frame, &k.row, &k.col) == 3) keys.push_back(k);
            p = ks.find(' ', p);
            if (p == std::string::npos) break;
            p++;
        }
    }
    int prev_sclk = 0, prev_cs[2] = {1, 1};
    bool tmds = getenv("GLS_TMDS") && atoi(getenv("GLS_TMDS"));

    Vgls_tb *t = new Vgls_tb;
    t->pll_clk = 0; t->pll_locked = 0; t->sram_drive = 0; t->sram_q = 0;
    t->keyb_col = 0x7F; t->ps2_clk_drv0 = 0; t->ps2_dat_drv0 = 0; t->sd_miso = 1;
    t->eval();

    // clock state: period halves and next toggle times
    const uint64_t half[4] = {50, 40, 40, 8};
    uint64_t next[4] = {50, 40, 47, 8};
    uint64_t now = 0;
    uint64_t lock_at = 2150ull * 20;     // 20 us after start: PLL locked
    int frame = 0, prev_hs = 1, prev_vs = 1;
    uint8_t lo_r = 0, lo_g = 0, lo_b = 0;
    std::vector<uint8_t> line;
    std::vector<std::vector<uint8_t>> lines;
    uint64_t sram_reads = 0, sram_writes = 0, last_report = 0;

    while (frame < frames) {
        uint64_t tn = UINT64_MAX;
        for (int i = 0; i < 4; i++) if ((i != 3 || tmds) && next[i] < tn) tn = next[i];
        now = tn;
        if (!t->pll_locked && now >= lock_at) t->pll_locked = 1;
        int rose = 0, fell = 0;
        for (int i = 0; i < 4; i++) {
            if ((i == 3 && !tmds) || next[i] != now) continue;
            int bit = 1 << i;
            if (t->pll_clk & bit) { t->pll_clk &= ~bit; fell |= bit; } else { t->pll_clk |= bit; rose |= bit; }
            next[i] += half[i];
        }
        t->eval();
        // SRAM model on the pins (asynchronous, settled before the next edge)
        bool cs = !t->ram_cs_n, we = !t->ram_we_n, oe = !t->ram_oe_n;
        uint32_t a = t->ram_addr & 0x1FFFFF;
        if (cs && we) {
            uint16_t d = t->ram_d, &w = sram[a];
            uint16_t nw = w;
            if (!t->ram_lb_n) nw = (nw & 0xFF00) | (d & 0x00FF);
            if (!t->ram_ub_n) nw = (nw & 0x00FF) | (d & 0xFF00);
            if (nw != w || (rose & 1)) sram_writes += (rose & 1);
            w = nw;
        }
        bool drive = cs && oe && !we;
        uint16_t q = drive ? sram[a] : 0;
        if (drive != (bool)t->sram_drive || q != t->sram_q) {
            t->sram_drive = drive; t->sram_q = q;
            t->eval();
        }
        if (drive && (rose & 1)) sram_reads++;

        // SD cards: sample MOSI on SCLK rise, shift MISO out on SCLK fall
        if (rose & 1) {
            int sclk = t->sd_sclk, csn[2] = {t->sd_cs0_n, t->sd_cs1_n};
            int miso = 1;
            for (int n = 0; n < 2; n++) {
                SDCard &c = sd[n];
                if (!sd_on[n]) continue;
                if (csn[n]) { c.rbits = 0; c.loaded = false; prev_cs[n] = 1; continue; }
                if (prev_cs[n] || (!c.loaded && !sclk && prev_sclk)) {   // selected, or a byte ended
                    c.cur = c.pop(); c.loaded = true;
                }
                prev_cs[n] = 0;
                if (sclk && !prev_sclk) {
                    c.rin = (c.rin << 1) | (t->sd_mosi & 1);
                    if (++c.rbits == 8) { c.byte(c.rin); c.rbits = 0; c.loaded = false; }
                }
                if (c.loaded) miso &= (c.cur >> (7 - c.rbits)) & 1;
                else miso &= c.cur & 1;     // last bit of the finished byte until SCLK falls
            }
            prev_sclk = sclk;
            // keyboard: pressed keys pull their column low while their row is driven low
            int col = 0x7F;
            for (auto &k : keys)
                if (frame >= k.frame && frame < k.frame + 3 && !((t->keyb_row >> k.row) & 1)) col &= ~(1 << k.col);
            if (miso != t->sd_miso || col != t->keyb_col) { t->sd_miso = miso; t->keyb_col = col; t->eval(); }
        }
        static long trace = getenv("GLS_TRACE") ? atol(getenv("GLS_TRACE")) : 0;
        static uint32_t last_a = 0xFFFFFFFF;
        static int last_ctl = -1;
        if (trace > 0 && (rose & 1)) {
            int ctl = (t->ram_cs_n << 4) | (t->ram_oe_n << 3) | (t->ram_we_n << 2) | (t->ram_ub_n << 1) | t->ram_lb_n;
            if (a != last_a || ctl != last_ctl) {
                printf("t=%.3fus a=%06X(byte %06X) cs%d oe%d we%d ub%d lb%d pins=%04X mem=%04X\n", now / 2150.0, a,
                       a * 2 + (t->ram_lb_n ? 1 : 0), t->ram_cs_n, t->ram_oe_n, t->ram_we_n, t->ram_ub_n, t->ram_lb_n,
                       t->ram_d, sram[a]);
                last_a = a; last_ctl = ctl; trace--;
            }
        }

        // VGA capture: low nibbles on the pix_ph rising edge, high on the falling edge
        if (rose & 4) { lo_r = t->r; lo_g = t->g; lo_b = t->b; }
        if (fell & 4) {
            line.push_back((t->r << 4) | lo_r);
            line.push_back((t->g << 4) | lo_g);
            line.push_back((t->b << 4) | lo_b);
        }
        if (rose & 2) {
            int hs = t->hs, vs = t->vs;
            if (prev_hs && !hs) { lines.push_back(line); line.clear(); }
            if (prev_vs && !vs) {
                size_t w = 0;
                for (auto &l : lines) if (l.size() > w) w = l.size();
                char fn[512];
                snprintf(fn, sizeof fn, "%s/raw_%03d.ppm", out.c_str(), frame);
                FILE *f = fopen(fn, "wb");
                fprintf(f, "P6\n%zu %zu\n255\n", w / 3, lines.size());
                for (auto &l : lines) { l.resize(w, 0); fwrite(l.data(), 1, w, f); }
                fclose(f);
                printf("frame %d: %zu x %zu at %.3f ms, sram reads %llu writes %llu, sd reads %d/%d%s\n", frame, w / 3,
                       lines.size(), now / 2150000.0, (unsigned long long)sram_reads, (unsigned long long)sram_writes,
                       sd[0].reads, sd[1].reads, t->icap_wr ? " ICAP WRITE" : "");
                fflush(stdout);
                lines.clear();
                frame++;
            }
            prev_hs = hs; prev_vs = vs;
        }
        if (now - last_report > 2150ull * 100000) {  // every 100 ms of sim time
            last_report = now;
        }
    }
    t->final();
    delete t;
    return 0;
}
