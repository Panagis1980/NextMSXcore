-------------------------------------------------------------------------------
--
-- MSX2 for the ZX Spectrum Next - Issue 5 (KS3) FPGA top level (XC7A35T)
--
-- The port list is copied from the official zxnext_top_issue5.vhd so that the
-- official pin constraints apply unchanged.
-- (ZX Spectrum Next FPGA, Copyright 2025 Alvin Albrecht and Fabio Belavenuto, GPLv3)
--
-- Clocks (one MMCM, VCO = 50 * 43 / 2 = 1075 MHz):
--   21.500 MHz  MSX master clock (6 x 3.583 MHz)
--   26.875 MHz  pixel clock, 720x480p (exactly 5/4 of the master clock)
--   26.875 MHz  +29 deg (~3 ns) for the ADV7125 VGA DAC data
--   134.375 MHz HDMI serializer (5 x pixel, DDR)
--
-- Buttons: RESET = power-on reset (back to the game menu), NMI = turbo on/off,
--          DRIVE = reboot to the Next
--
-------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library unisim;
use unisim.vcomponents.all;

entity zxnext_issue5_top is
   port (
      -- Clocks
      clock_50_i        : in    std_logic;

      -- SRAM (IS61WV204816BLL-10BLI)
      ram_addr_o        : out   std_logic_vector(20 downto 0)  := (others => '0');
      ram_data_io       : inout std_logic_vector(15 downto 0)  := (others => 'Z');
      ram_lb_n_o        : out   std_logic                      := '1';
      ram_ub_n_o        : out   std_logic                      := '1';
      ram_oe_n_o        : out   std_logic                      := '1';
      ram_we_n_o        : out   std_logic                      := '1';
      ram_cs_n_o        : out   std_logic                      := '1';

      -- PS2
      ps2_clk_io        : inout std_logic                      := 'Z';
      ps2_data_io       : inout std_logic                      := 'Z';
      ps2_pin6_io       : inout std_logic                      := 'Z';  -- Mouse clock
      ps2_pin2_io       : inout std_logic                      := 'Z';  -- Mouse data

      -- SD Card
      sd_cs0_n_o        : out   std_logic                      := '1';
      sd_cs1_n_o        : out   std_logic                      := '1';
      sd_sclk_o         : out   std_logic                      := '0';
      sd_mosi_o         : out   std_logic                      := '0';
      sd_miso_i         : in    std_logic;

      -- Flash
      flash_cs_n_o      : out   std_logic                      := '1';
      flash_sclk_o      : out   std_logic                      := '0';
      flash_mosi_o      : out   std_logic                      := '0';
      flash_miso_i      : in    std_logic;
      flash_wp_o        : out   std_logic                      := '0';
      flash_hold_o      : out   std_logic                      := '1';

      -- Joystick
      joyp1_i           : in    std_logic;
      joyp2_i           : in    std_logic;
      joyp3_i           : in    std_logic;
      joyp4_i           : in    std_logic;
      joyp6_i           : in    std_logic;
      joyp7_o           : out   std_logic                      := '1';
      joyp9_i           : in    std_logic;
      joysel_o          : out   std_logic                      := '0';

      -- Audio
      audioext_l_o      : out   std_logic                      := '0';
      audioext_r_o      : out   std_logic                      := '0';
      audioint_o        : out   std_logic                      := '0';

      -- K7
      ear_port_i        : in    std_logic;
      mic_port_o        : out   std_logic                      := '0';

      -- Buttons
      btn_divmmc_n_i    : in    std_logic;
      btn_multiface_n_i : in    std_logic;
      btn_reset_n_i     : in    std_logic;

      -- Matrix keyboard
      keyb_row_o        : out   std_logic_vector( 7 downto 0)  := (others => 'Z');
      keyb_col_i        : in    std_logic_vector( 6 downto 0);

      -- Bus
      bus_rst_n_io      : inout std_logic                      := 'Z';
      bus_clk35_o       : out   std_logic                      := '1';
      bus_addr_o        : out   std_logic_vector(15 downto 0)  := (others => 'Z');
      bus_data_io       : inout std_logic_vector( 7 downto 0)  := (others => 'Z');
      bus_int_n_o       : out   std_logic                      := 'Z';
      bus_int_in_i      : in    std_logic;
      bus_nmi_n_i       : in    std_logic;
      bus_ramcs_io      : inout std_logic                      := 'Z';
      bus_romcs_i       : in    std_logic;
      bus_wait_n_i      : in    std_logic;
      bus_halt_n_o      : out   std_logic                      := '1';
      bus_iorq_n_o      : out   std_logic                      := '1';
      bus_m1_n_o        : out   std_logic                      := '1';
      bus_mreq_n_o      : out   std_logic                      := '1';
      bus_rd_n_io       : inout std_logic                      := '1';
      bus_wr_n_o        : out   std_logic                      := '1';
      bus_rfsh_n_o      : out   std_logic                      := '1';
      bus_busreq_n_i    : in    std_logic;
      bus_busack_n_o    : out   std_logic                      := '1';
      bus_iorqula_n_i   : in    std_logic;
      bus_y_o           : out   std_logic                      := '1';
      bus_p3_mtr_n_o    : out   std_logic                      := '1';
      bus_p3_drd_n_o    : out   std_logic                      := '1';
      bus_p3_dwr_n_o    : out   std_logic                      := '1';

      -- VGA
      rgb_r_o           : out   std_logic_vector(3 downto 0)   := (others => '0');   -- each bit carries double data rate bits N and N+4
      rgb_g_o           : out   std_logic_vector(3 downto 0)   := (others => '0');   -- each bit carries double data rate bits N and N+4
      rgb_b_o           : out   std_logic_vector(3 downto 0)   := (others => '0');   -- each bit carries double data rate bits N and N+4
      hsync_o           : out   std_logic                      := '1';
      vsync_o           : out   std_logic                      := '1';
      vgaclk_o          : out   std_logic                      := '1';    -- to ADV7125 clock highest 4-bits of rgb
      vgaclkn_o         : out   std_logic                      := '1';    -- to 74ALVC574 clock lowest 4-bits of rgb

      -- HDMI
      hdmi_p_o          : out   std_logic_vector(3 downto 0);
      hdmi_n_o          : out   std_logic_vector(3 downto 0);

      -- I2C (RTC and HDMI)
      i2c_scl_io        : inout std_logic                      := 'Z';
      i2c_sda_io        : inout std_logic                      := 'Z';

      -- ESP
      esp_gpio0_io      : inout std_logic                      := 'Z';
      esp_gpio2_io      : inout std_logic                      := 'Z';
      esp_rx_i          : in    std_logic;
      esp_tx_o          : out   std_logic                      := '1';
      esp_cts_n_o       : out   std_logic                      := '1';
      esp_rtr_n_i       : in    std_logic;

      -- PI GPIO
      accel_io          : inout std_logic_vector(27 downto 0)  := (others => 'Z');

      -- XADC Analog to Digital Conversion
      
      XADC_VP           : in    std_logic;
      XADC_VN           : in    std_logic;
      
      XADC_15P          : in    std_logic;
      XADC_15N          : in    std_logic;
      
      XADC_7P           : in    std_logic;
      XADC_7N           : in    std_logic;
      
      adc_control_o     : out   std_logic := 'Z';   -- J22 pin 3

      -- Vacant pins
      extras_o          : out   std_logic := 'Z';   -- J15 pin 9 (same position as issue 3)
      extras_2_io       : inout std_logic := 'Z';   -- J15 pin 21
      extras_3_io       : inout std_logic := 'Z'    -- J15 pin 22  
   );
end entity;

architecture rtl of zxnext_issue5_top is

	-- clocks
	signal clock_50_s			: std_logic;
	signal mmcm_locked_s		: std_logic;
	signal clk_master_u			: std_logic;
	signal clk_pix_u			: std_logic;
	signal clk_pix_ph_u			: std_logic;
	signal clk_tmds_u			: std_logic;

	component clock_mmcm
	port (
		clk_in		: in  std_logic;
		clk_master	: out std_logic;
		clk_pix		: out std_logic;
		clk_pix_ph	: out std_logic;
		clk_tmds	: out std_logic;
		locked		: out std_logic
	);
	end component;
	signal clk_master			: std_logic;
	signal clk_pix				: std_logic;
	signal clk_pix_ph			: std_logic;
	signal clk_tmds				: std_logic;
	signal clk_kb				: std_logic;
	signal clock_3m_en_s		: std_logic;
	signal locked_q				: std_logic_vector(3 downto 0) := (others => '0');
	signal pll_locked_s			: std_logic;

	-- SRAM
	signal ram_data_o_s			: std_logic_vector(15 downto 0);
	signal ram_data_oe_s		: std_logic;
	signal ps2_clk_o_s			: std_logic;
	signal ps2_data_o_s			: std_logic;

	-- keyboard
	signal keyb_row_n_s			: std_logic_vector(7 downto 0);

	-- video
	signal video_r_s			: std_logic_vector(7 downto 0);
	signal video_g_s			: std_logic_vector(7 downto 0);
	signal video_b_s			: std_logic_vector(7 downto 0);
	signal video_hs_n_s			: std_logic;
	signal video_vs_n_s			: std_logic;
	signal video_blank_s		: std_logic;
	signal vga_r_q				: std_logic_vector(7 downto 0) := (others => '0');
	signal vga_g_q				: std_logic_vector(7 downto 0) := (others => '0');
	signal vga_b_q				: std_logic_vector(7 downto 0) := (others => '0');
	signal vga_hs_q				: std_logic_vector(1 downto 0) := (others => '1');
	signal vga_vs_q				: std_logic_vector(1 downto 0) := (others => '1');
	signal tmds_r_s				: std_logic_vector(9 downto 0);
	signal tmds_g_s				: std_logic_vector(9 downto 0);
	signal tmds_b_s				: std_logic_vector(9 downto 0);

	-- audio
	signal audio_l_s			: std_logic;
	signal audio_r_s			: std_logic;
	signal audio_pcm_l_s		: std_logic_vector(15 downto 0);
	signal audio_pcm_r_s		: std_logic_vector(15 downto 0);

	-- reboot (ICAPE2 IPROG)
	signal reboot_s				: std_logic;
	signal reboot_q				: std_logic := '0';
	signal icap_step_q			: integer range 0 to 15 := 0;
	signal icap_csib_q			: std_logic := '1';
	signal icap_data_q			: std_logic_vector(31 downto 0) := (others => '1');

	type icap_seq_t is array (0 to 7) of std_logic_vector(31 downto 0);
	constant icap_seq_c : icap_seq_t := (
		X"FFFFFFFF",		-- dummy
		X"AA995566",		-- sync
		X"20000000",		-- noop
		X"30020001",		-- write WBSTAR
		X"00000000",		-- boot address 0 (TBBlue boot loader -> Next)
		X"30008001",		-- write CMD
		X"0000000F",		-- IPROG
		X"20000000"			-- noop
	);

	function bitswap(d : std_logic_vector(31 downto 0)) return std_logic_vector is
		variable r : std_logic_vector(31 downto 0);
	begin
		for b in 0 to 3 loop
			for i in 0 to 7 loop
				r(b*8 + i) := d(b*8 + 7 - i);
			end loop;
		end loop;
		return r;
	end function;

begin

	---------------------------------------------------------------------------
	-- Clocks
	---------------------------------------------------------------------------
	bufg50: BUFG port map (I => clock_50_i, O => clock_50_s);

	-- MMCM in Verilog (rtl/clock_mmcm.v), see there for the frequencies
	mmcm: clock_mmcm
	port map (
		clk_in		=> clock_50_s,
		clk_master	=> clk_master_u,
		clk_pix		=> clk_pix_u,
		clk_pix_ph	=> clk_pix_ph_u,
		clk_tmds	=> clk_tmds_u,
		locked		=> mmcm_locked_s
	);

	bufg_master:	BUFG	port map (I => clk_master_u,	O => clk_master);
	bufg_pix:		BUFG	port map (I => clk_pix_u,		O => clk_pix);
	bufg_pix_ph:	BUFG	port map (I => clk_pix_ph_u,	O => clk_pix_ph);
	bufg_tmds:		BUFG	port map (I => clk_tmds_u,		O => clk_tmds);

	-- PS/2 keyboard clock: master clock gated at 3.58 MHz (glitch free)
	bufg_kb: BUFGCE port map (I => clk_master_u, CE => clock_3m_en_s, O => clk_kb);

	process (clk_master, mmcm_locked_s)
	begin
		if mmcm_locked_s = '0' then
			locked_q <= (others => '0');
		elsif rising_edge(clk_master) then
			locked_q <= locked_q(2 downto 0) & '1';
		end if;
	end process;

	pll_locked_s <= locked_q(3);

	---------------------------------------------------------------------------
	-- The MSX2
	---------------------------------------------------------------------------
	-- The Next firmware loads MSXROMS.ROM (SRAM pages 0-3) and NEXTOR.ROM (pages 8-15)
	-- from machines/msx2/core.cfg before starting the core. The IPL ROM is the
	-- cartridge menu (sw/menu): it lists the .ROM files of both SD cards, loads the
	-- chosen one into the cartridge slot (pages 32-63), sets its mapper and boots.
	board: entity work.msx2_board
	generic map (
		skip_ipl_g			=> false
	)
	port map (
		clock_master_i		=> clk_master,
		clock_pix_i			=> clk_pix,
		clock_kb_i			=> clk_kb,
		clock_3m_en_o		=> clock_3m_en_s,
		pll_locked_i		=> pll_locked_s,
		-- SRAM
		ram_addr_o			=> ram_addr_o,
		ram_data_i			=> ram_data_io,
		ram_data_o			=> ram_data_o_s,
		ram_data_oe_o		=> ram_data_oe_s,
		ram_lb_n_o			=> ram_lb_n_o,
		ram_ub_n_o			=> ram_ub_n_o,
		ram_oe_n_o			=> ram_oe_n_o,
		ram_we_n_o			=> ram_we_n_o,
		ram_cs_n_o			=> ram_cs_n_o,
		-- PS/2
		ps2_clk_i			=> ps2_clk_io,
		ps2_clk_o			=> ps2_clk_o_s,
		ps2_data_i			=> ps2_data_io,
		ps2_data_o			=> ps2_data_o_s,
		-- membrane
		keyb_row_n_o		=> keyb_row_n_s,
		keyb_col_i			=> keyb_col_i,
		-- SD
		sd_cs0_n_o			=> sd_cs0_n_o,
		sd_cs1_n_o			=> sd_cs1_n_o,
		sd_sclk_o			=> sd_sclk_o,
		sd_mosi_o			=> sd_mosi_o,
		sd_miso_i			=> sd_miso_i,
		-- joysticks
		joyp1_i				=> joyp1_i,
		joyp2_i				=> joyp2_i,
		joyp3_i				=> joyp3_i,
		joyp4_i				=> joyp4_i,
		joyp6_i				=> joyp6_i,
		joyp9_i				=> joyp9_i,
		joysel_o			=> joysel_o,
		-- buttons
		btn_reset_n_i		=> btn_reset_n_i,
		btn_drive_n_i		=> btn_divmmc_n_i,
		btn_nmi_n_i			=> btn_multiface_n_i,
		-- cassette
		ear_i				=> ear_port_i,
		mic_o				=> mic_port_o,
		-- audio
		audio_l_o			=> audio_l_s,
		audio_r_o			=> audio_r_s,
		audio_pcm_l_o		=> audio_pcm_l_s,
		audio_pcm_r_o		=> audio_pcm_r_s,
		-- video
		video_r_o			=> video_r_s,
		video_g_o			=> video_g_s,
		video_b_o			=> video_b_s,
		video_hs_n_o		=> video_hs_n_s,
		video_vs_n_o		=> video_vs_n_s,
		video_blank_o		=> video_blank_s,
		--
		reboot_o			=> reboot_s,
		D_slots_o			=> open,
		D_ipl_en_o			=> open
	);

	ram_data_io	<= ram_data_o_s when ram_data_oe_s = '1' else (others => 'Z');

	-- PS/2: open drain, read back from the pins
	ps2_clk_io	<= '0' when ps2_clk_o_s = '0' else 'Z';
	ps2_data_io	<= '0' when ps2_data_o_s = '0' else 'Z';

	keyb_rows: for i in 0 to 7 generate
		keyb_row_o(i) <= '0' when keyb_row_n_s(i) = '0' else 'Z';
	end generate;

	audioext_l_o	<= audio_l_s;
	audioext_r_o	<= audio_r_s;
	audioint_o		<= '0';

	---------------------------------------------------------------------------
	-- VGA (ADV7125 + 74ALVC574, colour bits N and N+4 on the two clock edges)
	---------------------------------------------------------------------------
	process (clk_pix)
	begin
		if rising_edge(clk_pix) then
			-- sync signals need an extra clock delay due to the ADV7125 pipeline
			vga_hs_q <= vga_hs_q(0) & video_hs_n_s;
			vga_vs_q <= vga_vs_q(0) & video_vs_n_s;
		end if;
		if falling_edge(clk_pix) then
			-- half cycle setup time for the ODDRs on clk_pix_ph
			vga_r_q <= video_r_s;
			vga_g_q <= video_g_s;
			vga_b_q <= video_b_s;
		end if;
	end process;

	oddr_vgaclk: ODDR
	generic map (DDR_CLK_EDGE => "SAME_EDGE", INIT => '1', SRTYPE => "SYNC")
	port map (Q => vgaclk_o, C => clk_pix, CE => '1', D1 => '1', D2 => '0', R => '0', S => '0');

	oddr_vgaclkn: ODDR
	generic map (DDR_CLK_EDGE => "SAME_EDGE", INIT => '1', SRTYPE => "SYNC")
	port map (Q => vgaclkn_o, C => clk_pix, CE => '1', D1 => '0', D2 => '1', R => '0', S => '0');

	oddr_hsync: ODDR
	generic map (DDR_CLK_EDGE => "SAME_EDGE", INIT => '1', SRTYPE => "SYNC")
	port map (Q => hsync_o, C => clk_pix, CE => '1', D1 => vga_hs_q(1), D2 => vga_hs_q(1), R => '0', S => '0');

	oddr_vsync: ODDR
	generic map (DDR_CLK_EDGE => "SAME_EDGE", INIT => '1', SRTYPE => "SYNC")
	port map (Q => vsync_o, C => clk_pix, CE => '1', D1 => vga_vs_q(1), D2 => vga_vs_q(1), R => '0', S => '0');

	vga_rgb: for i in 0 to 3 generate
		oddr_r: ODDR
		generic map (DDR_CLK_EDGE => "SAME_EDGE", INIT => '0', SRTYPE => "SYNC")
		port map (Q => rgb_r_o(i), C => clk_pix_ph, CE => '1', D1 => vga_r_q(i), D2 => vga_r_q(i+4), R => '0', S => '0');
		oddr_g: ODDR
		generic map (DDR_CLK_EDGE => "SAME_EDGE", INIT => '0', SRTYPE => "SYNC")
		port map (Q => rgb_g_o(i), C => clk_pix_ph, CE => '1', D1 => vga_g_q(i), D2 => vga_g_q(i+4), R => '0', S => '0');
		oddr_b: ODDR
		generic map (DDR_CLK_EDGE => "SAME_EDGE", INIT => '0', SRTYPE => "SYNC")
		port map (Q => rgb_b_o(i), C => clk_pix_ph, CE => '1', D1 => vga_b_q(i), D2 => vga_b_q(i+4), R => '0', S => '0');
	end generate;

	---------------------------------------------------------------------------
	-- HDMI (encoder and serializer from the ZX Spectrum Next project)
	---------------------------------------------------------------------------
	hdmi: entity work.hdmi
	generic map (
		FREQ			=> 26875000,		-- pixel clock
		FS				=> 48000,
		CTS				=> 26875,			-- FREQ * N / (128 * FS)
		N				=> 6144
	)
	port map (
		I_CLK_PIXEL		=> clk_pix,
		I_R				=> video_r_s,
		I_G				=> video_g_s,
		I_B				=> video_b_s,
		I_BLANK			=> video_blank_s,
		I_HSYNC			=> video_hs_n_s,
		I_VSYNC			=> video_vs_n_s,
		I_576P_N		=> '1',				-- 480p
		I_AUDIO_ENABLE	=> '1',
		I_AUDIO_PCM_L	=> audio_pcm_l_s,
		I_AUDIO_PCM_R	=> audio_pcm_r_s,
		O_RED			=> tmds_r_s,
		O_GREEN			=> tmds_g_s,
		O_BLUE			=> tmds_b_s
	);

	hdmio: entity work.hdmi_out_xilinx_a7
	port map (
		clock_pixel_i	=> clk_pix,
		clock_tdms_i	=> clk_tmds,
		clock_tdms_n_i	=> '0',
		red_i			=> tmds_r_s,
		green_i			=> tmds_g_s,
		blue_i			=> tmds_b_s,
		tmds_out_p		=> hdmi_p_o,
		tmds_out_n		=> hdmi_n_o
	);

	---------------------------------------------------------------------------
	-- Reboot to the Next: ICAPE2 IPROG with WBSTAR = 0
	---------------------------------------------------------------------------
	process (clk_master)
	begin
		if rising_edge(clk_master) then
			reboot_q	<= reboot_s;
			icap_csib_q	<= '1';
			if icap_step_q = 0 then
				if reboot_q = '0' and reboot_s = '1' and pll_locked_s = '1' then
					icap_step_q <= 1;
				end if;
			elsif icap_step_q <= 8 then
				icap_csib_q	<= '0';
				icap_data_q	<= bitswap(icap_seq_c(icap_step_q - 1));
				icap_step_q	<= icap_step_q + 1;
			end if;
		end if;
	end process;

	icap: ICAPE2
	generic map (
		ICAP_WIDTH	=> "X32"
	)
	port map (
		CLK		=> clk_master,
		CSIB	=> icap_csib_q,
		RDWRB	=> '0',
		I		=> icap_data_q,
		O		=> open
	);

	---------------------------------------------------------------------------
	-- Unused / parked I/O
	---------------------------------------------------------------------------
	ps2_pin6_io		<= 'Z';
	ps2_pin2_io		<= 'Z';

	flash_cs_n_o	<= '1';
	flash_sclk_o	<= '0';
	flash_mosi_o	<= '0';
	flash_wp_o		<= '0';
	flash_hold_o	<= '1';

	joyp7_o			<= '1';

	bus_rst_n_io	<= 'Z';
	bus_clk35_o		<= '1';
	bus_addr_o		<= (others => 'Z');
	bus_data_io		<= (others => 'Z');
	bus_int_n_o		<= 'Z';
	bus_ramcs_io	<= 'Z';
	bus_rd_n_io		<= '1';
	bus_wr_n_o		<= '1';
	bus_halt_n_o	<= '1';
	bus_iorq_n_o	<= '1';
	bus_m1_n_o		<= '1';
	bus_mreq_n_o	<= '1';
	bus_rfsh_n_o	<= '1';
	bus_busack_n_o	<= '1';
	bus_y_o			<= '1';
	bus_p3_mtr_n_o	<= '1';
	bus_p3_drd_n_o	<= '1';
	bus_p3_dwr_n_o	<= '1';

	i2c_scl_io		<= 'Z';
	i2c_sda_io		<= 'Z';

	esp_gpio0_io	<= 'Z';
	esp_gpio2_io	<= 'Z';
	esp_tx_o		<= '1';
	esp_cts_n_o		<= '1';

	accel_io		<= (others => 'Z');

	adc_control_o	<= 'Z';
	extras_o		<= 'Z';
	extras_2_io		<= 'Z';
	extras_3_io		<= 'Z';

end architecture;
