// Clock generator of the MSX2 Next core: 50 MHz in, VCO 1075 MHz (MMCME2)
//   clk_master  21.500 MHz  (MSX master clock, 6 x 3.58 MHz)
//   clk_pix     26.875 MHz  (720x480p pixel clock, exactly 5/4 of the master)
//   clk_pix_ph  26.875 MHz, 29.25 deg late (~3 ns: VGA DAC data)
//   clk_tmds   134.375 MHz  (HDMI serializer, 5 x pixel, DDR)
// An MMCM with its feedback through a BUFG: on the Next hardware a PLLE2 built
// by the open-source flow gives no clock, an MMCM in this form does (board
// test D, as the Vivado-built QL core). In Verilog (not VHDL) so that the
// real-valued parameters reach nextpnr in the form it reads.
module clock_mmcm (
    input  wire clk_in,
    output wire clk_master,
    output wire clk_pix,
    output wire clk_pix_ph,
    output wire clk_tmds,
    output wire locked
);
    wire fb_out, fb_in;

    // Bottom clock region: nextpnr-xilinx only knows the dedicated MMCM -> BUFG
    // route from there (placed in the top region the outputs get fabric-routed
    // and the design does not route at all).
    (* BEL = "MMCME2_ADV_X1Y0/MMCME2_ADV" *)
    MMCME2_BASE #(
        .BANDWIDTH          ("OPTIMIZED"),
        .CLKIN1_PERIOD      (20.000),
        .DIVCLK_DIVIDE      (2),
        .CLKFBOUT_MULT_F    (43.000),
        .CLKFBOUT_PHASE     (0.000),
        .CLKOUT0_DIVIDE_F   (50.000),
        .CLKOUT0_PHASE      (0.000),
        .CLKOUT0_DUTY_CYCLE (0.500),
        .CLKOUT1_DIVIDE     (40),
        .CLKOUT1_PHASE      (0.000),
        .CLKOUT1_DUTY_CYCLE (0.500),
        .CLKOUT2_DIVIDE     (40),
        .CLKOUT2_PHASE      (29.250),
        .CLKOUT2_DUTY_CYCLE (0.500),
        .CLKOUT3_DIVIDE     (8),
        .CLKOUT3_PHASE      (0.000),
        .CLKOUT3_DUTY_CYCLE (0.500),
        .REF_JITTER1        (0.010),
        .STARTUP_WAIT       ("FALSE")
    ) mmcm_i (
        .CLKIN1   (clk_in),
        .CLKFBIN  (fb_in),
        .CLKFBOUT (fb_out),
        .CLKFBOUTB(),
        .CLKOUT0  (clk_master),
        .CLKOUT0B (),
        .CLKOUT1  (clk_pix),
        .CLKOUT1B (),
        .CLKOUT2  (clk_pix_ph),
        .CLKOUT2B (),
        .CLKOUT3  (clk_tmds),
        .CLKOUT3B (),
        .CLKOUT4  (),
        .CLKOUT5  (),
        .CLKOUT6  (),
        .LOCKED   (locked),
        .PWRDWN   (1'b0),
        .RST      (1'b0)
    );

    BUFG bufg_fb (.I(fb_out), .O(fb_in));
endmodule
