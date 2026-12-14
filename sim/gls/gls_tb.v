// Gate-level testbench wrapper: the synthesized zxnext_issue5_top netlist
// (build/gls/netlist.v, from build/openxc7/top.json) with its pins tied
// as on an idle Next. main.cpp drives the PLL clocks and plays the SRAM.
module gls_tb (
    input  [3:0]  pll_clk,          // master, pix, pix_ph, tmds
    input         pll_locked,
    input  [15:0] sram_q,           // SRAM model -> data pins
    input         sram_drive,
    output [20:0] ram_addr,
    output [15:0] ram_d,            // value on the data pins
    output        ram_lb_n, ram_ub_n, ram_oe_n, ram_we_n, ram_cs_n,
    output [3:0]  r, g, b,
    output        hs, vs,
    output [3:0]  hdmi_p,
    input  [6:0]  keyb_col,
    output [7:0]  keyb_row,
    input         ps2_clk_drv0,     // 1 = the testbench pulls PS/2 clock low
    input         ps2_dat_drv0,
    output        audio_l, audio_r,
    output        icap_wr,
    output        sd_cs0_n, sd_cs1_n, sd_sclk, sd_mosi,
    input         sd_miso
);
    reg icap_write = 1'b0;
    assign icap_wr = icap_write;

`ifdef GLS_IOTRACE
`ifndef GLS_NTRACE
`define GLS_NTRACE 0
`endif
    // CPU trace (netlist names): OUT writes like build/simllvm/msx2_trace.txt, first M1 fetches
    wire        t_iorq = dut.\board.the_msx.cpu.iorq_n_s ;
    wire        t_wr   = dut.\board.the_msx.cpu.wr_n_s ;
    wire        t_mreq = dut.\board.the_msx.cpu.mreq_n_s ;
    wire        t_m1   = dut.\board.the_msx.cpu.m1_n_o ;
    wire        t_rd   = dut.\board.the_msx.cpu.rd_n_s ;
    wire [15:0] t_a    = dut.\board.the_msx.cpu.address_s ;
    wire [7:0]  t_do   = dut.\board.the_msx.cpu.data_out_s ;
    wire [7:0]  t_di   = dut.\board.the_msx.cpu.data_i ;
    reg t_iow_q = 1'b1, t_m1_q = 1'b1;
    integer n_io = 0, n_m1 = 0;
    reg [15:0] t_a_q = 16'h0;
    reg [7:0] t_di_q = 8'h0;
    always @(posedge pll_clk[0]) begin
        t_iow_q <= t_iorq | t_wr;
        t_m1_q <= t_m1 | t_mreq | t_rd;
        if (!(t_m1 | t_mreq | t_rd)) begin t_a_q <= t_a; t_di_q <= t_di; end
        if (t_iow_q && !(t_iorq | t_wr) && n_io < `GLS_NTRACE) begin
            $display("OUT %02X,%02X", t_a[7:0], t_do);
            n_io = n_io + 1;
        end
        if (!t_m1_q && (t_m1 | t_mreq | t_rd) && n_m1 < `GLS_NTRACE) begin
            $display("M1 %04X %02X ipl_bw %b", t_a_q, t_di_q, dut.\board.the_msx.iplram_bw_s );
            n_m1 = n_m1 + 1;
        end
    end

`endif
`ifdef GLS_VPROBE
    // video path probe: per output frame, how many pixel clocks each stage was non-zero
    wire [5:0] p_dec = dut.\board.the_msx.vdp.u_vdp_colordec.ff_video_r ;
    wire [5:0] p_vdp = dut.\board.the_msx.vdp.ivideor_vdp ;
    wire [5:0] p_vga = dut.\board.the_msx.vdp.ivideor_vga ;
    wire [5:0] p_out = dut.\board.the_msx.vdp.ivideor ;
    wire [7:0] p_brd = dut.\board.video_r_o ;
    wire [7:0] p_q   = dut.vga_r_q;
    wire       p_blk = dut.\board.video_blank_o ;
    wire [5:0] w_r = dut.\board.vout.vdp_r_i ;
    wire [9:0] w_x = dut.\board.vout.x_w_q ;
    wire [9:0] w_l0 = dut.\board.vout.len0_q ;
    wire [17:0] w_bd = dut.\board.vout.border_q ;
    wire [17:0] w_rd = dut.\board.vout.rdata_q ;
    wire w_in = dut.\board.vout.inside1_q ;
    wire w_dk = dut.\board.vout.dark1_q ;
    integer c_wr = 0, c_rd = 0, c_in = 0, c_dk = 0, m_x = 0;
    always @(posedge pll_clk[0]) begin
        if (w_r != 0) c_wr = c_wr + 1;
        if (w_x > m_x) m_x = w_x;
    end
    integer c_dec = 0, c_vdp = 0, c_vga = 0, c_out = 0, c_brd = 0, c_q = 0, c_pin = 0, c_blk = 0;
    reg p_vs_q = 1'b1;
    always @(posedge pll_clk[1]) begin
        if (p_dec != 0) c_dec = c_dec + 1;
        if (p_vdp != 0) c_vdp = c_vdp + 1;
        if (p_vga != 0) c_vga = c_vga + 1;
        if (p_out != 0) c_out = c_out + 1;
        if (p_brd != 0) c_brd = c_brd + 1;
        if (p_q != 0) c_q = c_q + 1;
        if (r != 0) c_pin = c_pin + 1;
        if (p_blk) c_blk = c_blk + 1;
        if (w_rd != 0) c_rd = c_rd + 1;
        if (w_in) c_in = c_in + 1;
        if (w_dk) c_dk = c_dk + 1;
        p_vs_q <= vs;
        if (p_vs_q && !vs) begin
            $display("PROBE dec %0d vdp %0d vga %0d out %0d board %0d q %0d pin %0d blank %0d", c_dec, c_vdp, c_vga, c_out,
                     c_brd, c_q, c_pin, c_blk);
            $display("PROBE2 vdp_r_i %0d max_x %0d len0 %0d border %05X rdata %0d inside %0d dark %0d", c_wr, m_x, w_l0, w_bd,
                     c_rd, c_in, c_dk);
            c_wr = 0; c_rd = 0; c_in = 0; c_dk = 0; m_x = 0;
            c_dec = 0; c_vdp = 0; c_vga = 0; c_out = 0; c_brd = 0; c_q = 0; c_pin = 0; c_blk = 0;
        end
    end
`endif

    wire [15:0] ram_data_io;
    assign ram_data_io = sram_drive ? sram_q : 16'bz;
    assign ram_d = ram_data_io;

    wire ps2_clk_io, ps2_data_io;
    assign ps2_clk_io = ps2_clk_drv0 ? 1'b0 : 1'bz;
    assign ps2_data_io = ps2_dat_drv0 ? 1'b0 : 1'bz;
    pullup (ps2_clk_io);
    pullup (ps2_data_io);

    wire ps2_pin6_io, ps2_pin2_io, bus_rst_n_io, bus_ramcs_io, bus_rd_n_io;
    wire i2c_scl_io, i2c_sda_io, esp_gpio0_io, esp_gpio2_io, extras_2_io, extras_3_io;
    wire [7:0] bus_data_io;
    wire [27:0] accel_io;

    zxnext_issue5_top dut (
        .clock_50_i(1'b0), .sd_miso_i(sd_miso), .flash_miso_i(1'b1),
        .joyp1_i(1'b1), .joyp2_i(1'b1), .joyp3_i(1'b1), .joyp4_i(1'b1), .joyp6_i(1'b1), .joyp9_i(1'b1),
        .ear_port_i(1'b0), .btn_divmmc_n_i(1'b1), .btn_multiface_n_i(1'b1), .btn_reset_n_i(1'b1),
        .keyb_col_i(keyb_col), .bus_int_in_i(1'b0), .bus_nmi_n_i(1'b1), .bus_romcs_i(1'b0),
        .bus_wait_n_i(1'b1), .bus_busreq_n_i(1'b1), .bus_iorqula_n_i(1'b1), .esp_rx_i(1'b1),
        .esp_rtr_n_i(1'b1), .XADC_VP(1'b0), .XADC_VN(1'b0), .XADC_15P(1'b0), .XADC_15N(1'b0),
        .XADC_7P(1'b0), .XADC_7N(1'b0),
        .ram_addr_o(ram_addr), .ram_data_io(ram_data_io), .ram_lb_n_o(ram_lb_n), .ram_ub_n_o(ram_ub_n),
        .ram_oe_n_o(ram_oe_n), .ram_we_n_o(ram_we_n), .ram_cs_n_o(ram_cs_n),
        .ps2_clk_io(ps2_clk_io), .ps2_data_io(ps2_data_io), .ps2_pin6_io(ps2_pin6_io), .ps2_pin2_io(ps2_pin2_io),
        .sd_cs0_n_o(sd_cs0_n), .sd_cs1_n_o(sd_cs1_n), .sd_sclk_o(sd_sclk), .sd_mosi_o(sd_mosi),
        .flash_cs_n_o(), .flash_sclk_o(), .flash_mosi_o(), .flash_wp_o(), .flash_hold_o(),
        .joyp7_o(), .joysel_o(), .audioext_l_o(audio_l), .audioext_r_o(audio_r), .audioint_o(), .mic_port_o(),
        .keyb_row_o(keyb_row), .bus_rst_n_io(bus_rst_n_io), .bus_clk35_o(), .bus_addr_o(), .bus_data_io(bus_data_io),
        .bus_int_n_o(), .bus_ramcs_io(bus_ramcs_io), .bus_halt_n_o(), .bus_iorq_n_o(), .bus_m1_n_o(),
        .bus_mreq_n_o(), .bus_rd_n_io(bus_rd_n_io), .bus_wr_n_o(), .bus_rfsh_n_o(), .bus_busack_n_o(),
        .bus_y_o(), .bus_p3_mtr_n_o(), .bus_p3_drd_n_o(), .bus_p3_dwr_n_o(),
        .rgb_r_o(r), .rgb_g_o(g), .rgb_b_o(b), .hsync_o(hs), .vsync_o(vs), .vgaclk_o(), .vgaclkn_o(),
        .hdmi_p_o(hdmi_p), .hdmi_n_o(), .i2c_scl_io(i2c_scl_io), .i2c_sda_io(i2c_sda_io),
        .esp_gpio0_io(esp_gpio0_io), .esp_gpio2_io(esp_gpio2_io), .esp_tx_o(), .esp_cts_n_o(),
        .accel_io(accel_io), .adc_control_o(), .extras_o(), .extras_2_io(extras_2_io), .extras_3_io(extras_3_io)
    );
endmodule
