-------------------------------------------------------------------------------
--
-- MSX2 for the ZX Spectrum Next (Issue 5) - portable board level
--
-- Everything that is not a Xilinx primitive lives here, so this level can be
-- simulated with GHDL (see sim/). zxnext_issue5_top.vhd adds clocks, I/O
-- primitives, VGA DDR outputs, HDMI serializer and the reboot logic.
--
-------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.msx_pack.all;

entity msx2_board is
	generic (
		hw_id_g				: integer							:= 6;
		hw_txt_g			: string							:= "ZX Next Issue 5 MSX2";
		vdp_id_g			: std_logic_vector(4 downto 0)		:= "00010";
		bios_keymap_patch_g	: boolean							:= false;
		debounce_bits_g		: integer							:= 19;			-- ~24ms at 21.5 MHz
		skip_ipl_g			: boolean							:= false		-- simulation only
	);
	port (
		-- Clocks
		clock_master_i		: in    std_logic;							-- 21.5 MHz
		clock_pix_i			: in    std_logic;							-- 26.875 MHz (5/4 master)
		clock_kb_i			: in    std_logic;							-- master gated by clock_3m_en_o (PS/2 keyboard)
		clock_3m_en_o		: out   std_logic;
		pll_locked_i		: in    std_logic;
		-- SRAM (2M x 16)
		ram_addr_o			: out   std_logic_vector(20 downto 0);
		ram_data_i			: in    std_logic_vector(15 downto 0);
		ram_data_o			: out   std_logic_vector(15 downto 0);
		ram_data_oe_o		: out   std_logic;
		ram_lb_n_o			: out   std_logic;
		ram_ub_n_o			: out   std_logic;
		ram_oe_n_o			: out   std_logic;
		ram_we_n_o			: out   std_logic;
		ram_cs_n_o			: out   std_logic;
		-- PS/2 keyboard
		ps2_clk_i			: in    std_logic;
		ps2_clk_o			: out   std_logic;							-- '0' = pull low
		ps2_data_i			: in    std_logic;
		ps2_data_o			: out   std_logic;
		-- Membrane keyboard
		keyb_row_n_o		: out   std_logic_vector(7 downto 0);		-- '0' = drive low
		keyb_col_i			: in    std_logic_vector(6 downto 0);
		-- SD card
		sd_cs0_n_o			: out   std_logic;
		sd_cs1_n_o			: out   std_logic;
		sd_sclk_o			: out   std_logic;
		sd_mosi_o			: out   std_logic;
		sd_miso_i			: in    std_logic;
		-- Joysticks (multiplexed: joysel_o 0 = left, 1 = right)
		joyp1_i				: in    std_logic;
		joyp2_i				: in    std_logic;
		joyp3_i				: in    std_logic;
		joyp4_i				: in    std_logic;
		joyp6_i				: in    std_logic;
		joyp9_i				: in    std_logic;
		joysel_o			: out   std_logic;
		-- Buttons
		btn_reset_n_i		: in    std_logic;
		btn_drive_n_i		: in    std_logic;
		btn_nmi_n_i			: in    std_logic;
		-- Cassette
		ear_i				: in    std_logic;
		mic_o				: out   std_logic;
		-- Audio
		audio_l_o			: out   std_logic;							-- sigma-delta
		audio_r_o			: out   std_logic;
		audio_pcm_l_o		: out   std_logic_vector(15 downto 0);		-- signed, clock_pix_i domain
		audio_pcm_r_o		: out   std_logic_vector(15 downto 0);
		-- Video (clock_pix_i domain, 720x480p)
		video_r_o			: out   std_logic_vector(7 downto 0);
		video_g_o			: out   std_logic_vector(7 downto 0);
		video_b_o			: out   std_logic_vector(7 downto 0);
		video_hs_n_o		: out   std_logic;
		video_vs_n_o		: out   std_logic;
		video_blank_o		: out   std_logic;
		-- Back to the Next
		reboot_o			: out   std_logic;
		-- Debug
		D_slots_o			: out   std_logic_vector(7 downto 0);
		D_ipl_en_o			: out   std_logic
	);
end entity;

architecture rtl of msx2_board is

	-- Resets
	signal por_s				: std_logic;
	signal reset_s				: std_logic;
	signal soft_reset_k_s		: std_logic;
	signal soft_reset_s_s		: std_logic;
	signal soft_por_s			: std_logic;
	signal soft_rst_cnt_s		: unsigned(7 downto 0)	:= X"FF";
	signal reload_k_s			: std_logic;
	signal reload_s				: std_logic;

	-- Clocks
	signal pll_unlocked_s		: std_logic;
	signal clock_3m_en_s		: std_logic;
	signal clock_7m_en_s		: std_logic;
	signal clock_cpu_en_s		: std_logic;
	signal turbo_on_s			: std_logic;
	signal turbo_k_s			: std_logic;

	-- RAM
	signal ram_addr_s			: std_logic_vector(22 downto 0);
	signal ram_data_from_s		: std_logic_vector( 7 downto 0);
	signal ram_data_to_s		: std_logic_vector( 7 downto 0);
	signal ram_ce_n_s			: std_logic;
	signal ram_oe_n_s			: std_logic;
	signal ram_we_n_s			: std_logic;
	signal ram_a0_q				: std_logic := '0';
	signal ram_we_n_q			: std_logic := '1';
	-- SRAM control registers with explicit power-on values: until the first
	-- clock edge they drive the pins, and an INIT of 0 would write word 0
	signal ram_lb_n_r			: std_logic := '1';
	signal ram_ub_n_r			: std_logic := '1';
	signal ram_cs_n_r			: std_logic := '1';
	signal ram_oe_n_r			: std_logic := '1';
	signal ram_we_n_r			: std_logic := '1';
	signal ram_data_oe_r		: std_logic := '0';

	-- VRAM
	signal vram_addr_s			: std_logic_vector(16 downto 0);
	signal vram_di_s			: std_logic_vector(15 downto 0);
	signal vram_do_s			: std_logic_vector( 7 downto 0);
	signal vram_we_n_s			: std_logic;
	signal vdp_dhclk_s			: std_logic;
	signal vdp_dlclk_s			: std_logic;

	-- Video
	signal vdp_r_s				: std_logic_vector(5 downto 0);
	signal vdp_g_s				: std_logic_vector(5 downto 0);
	signal vdp_b_s				: std_logic_vector(5 downto 0);
	signal vdp_hs_n_s			: std_logic;
	signal vdp_vs_n_s			: std_logic;
	signal vdp_blank_s			: std_logic;
	signal scanlines_s			: std_logic := '0';
	signal scanlines_k_q		: std_logic := '0';

	-- Keyboard
	signal rows_s				: std_logic_vector( 3 downto 0);
	signal cols_s				: std_logic_vector( 7 downto 0);
	signal ps2_cols_s			: std_logic_vector( 7 downto 0);
	signal mem_cols_s			: std_logic_vector( 7 downto 0);
	signal caps_en_s			: std_logic;
	signal extra_keys_s			: std_logic_vector( 3 downto 0);
	signal keyb_valid_s			: std_logic;
	signal keyb_data_s			: std_logic_vector( 7 downto 0);
	signal keymap_addr_s		: std_logic_vector( 8 downto 0);
	signal keymap_data_s		: std_logic_vector( 7 downto 0);
	signal keymap_we_n_s		: std_logic;

	-- Joysticks
	signal joy_cnt_q			: unsigned(9 downto 0) := (others => '0');
	signal joy_sel_q			: std_logic := '0';
	signal joy_pins_q			: std_logic_vector(5 downto 0) := (others => '1');
	signal joy1_q				: std_logic_vector(5 downto 0) := (others => '1');	-- F2 F1 R L D U
	signal joy2_q				: std_logic_vector(5 downto 0) := (others => '1');

	-- Buttons
	type deb_t is array (0 to 2) of unsigned(debounce_bits_g-1 downto 0);
	signal btn_sync_q			: std_logic_vector(5 downto 0) := (others => '1');
	signal btn_cnt_q			: deb_t := (others => (others => '0'));
	signal btn_q				: std_logic_vector(2 downto 0) := (others => '0');	-- '1' = pressed (debounced)
	signal btn_prev_q			: std_logic_vector(2 downto 0) := (others => '0');

	-- Audio
	signal audio_scc_s			: signed(14 downto 0);
	signal audio_psg_s			: unsigned( 7 downto 0);
	signal beep_s				: std_logic;
	signal opll_mo_s			: signed(12 downto 0);
	signal opll_ro_s			: signed(12 downto 0);
	signal volumes_s			: volumes_t;
	signal audio_l_s			: unsigned(15 downto 0);
	signal audio_r_s			: unsigned(15 downto 0);
	signal dsm_l_q				: unsigned(16 downto 0) := (others => '0');
	signal dsm_r_q				: unsigned(16 downto 0) := (others => '0');
	signal pcm_l_q				: std_logic_vector(15 downto 0) := (others => '0');
	signal pcm_r_q				: std_logic_vector(15 downto 0) := (others => '0');
	signal pcm_l1_q, pcm_l2_q	: std_logic_vector(15 downto 0) := (others => '0');
	signal pcm_r1_q, pcm_r2_q	: std_logic_vector(15 downto 0) := (others => '0');
	signal k7_audio_s			: std_logic;
	signal ear_q				: std_logic_vector(1 downto 0) := (others => '0');

	-- SPI
	signal spi_cs_n_s			: std_logic;
	signal spi2_cs_n_s			: std_logic;

begin

	---------------------------------------------------------------------------
	-- Clock enables
	---------------------------------------------------------------------------
	clks: entity work.clocks
	port map (
		clock_master_i		=> clock_master_i,
		por_i				=> pll_unlocked_s,
		clock_3m_en_o		=> clock_3m_en_s,
		clock_5m_en_o		=> open,
		clock_7m_en_o		=> clock_7m_en_s,
		clock_10m_en_o		=> open
	);

	pll_unlocked_s	<= not pll_locked_i;
	clock_3m_en_o	<= clock_3m_en_s;
	clock_cpu_en_s	<= clock_3m_en_s	when turbo_on_s = '0' else clock_7m_en_s;

	---------------------------------------------------------------------------
	-- The MSX2
	---------------------------------------------------------------------------
	the_msx: entity work.msx2
	generic map (
		hw_id_g				=> hw_id_g,
		hw_txt_g			=> hw_txt_g,
		hw_version_g		=> actual_version,
		hw_hashwds_g		=> '0',
		opll_en_g			=> true,
		vdp_id_g			=> vdp_id_g,
		bios_keymap_patch_g	=> bios_keymap_patch_g,
		skip_ipl_g			=> skip_ipl_g
	)
	port map (
		por_i				=> por_s,
		softreset_o			=> soft_reset_s_s,
		reload_o			=> reload_s,
		reset_i				=> reset_s,
		clock_master_i		=> clock_master_i,
		clock_cpu_en_i		=> clock_cpu_en_s,
		clock_psg_en_i		=> clock_3m_en_s,
		turbo_on_k_i		=> turbo_k_s,
		turbo_on_o			=> turbo_on_s,
		opt_nextor_i		=> '1',
		opt_mr_type_i		=> "00",
		ram_addr_o			=> ram_addr_s,
		ram_data_i			=> ram_data_from_s,
		ram_data_o			=> ram_data_to_s,
		ram_ce_n_o			=> ram_ce_n_s,
		ram_oe_n_o			=> ram_oe_n_s,
		ram_we_n_o			=> ram_we_n_s,
		vram_addr_o			=> vram_addr_s,
		vram_data_i			=> vram_di_s,
		vram_data_o			=> vram_do_s,
		vram_oe_n_o			=> open,
		vram_we_n_o			=> vram_we_n_s,
		vdp_dhclk_o			=> vdp_dhclk_s,
		vdp_dlclk_o			=> vdp_dlclk_s,
		rows_o				=> rows_s,
		cols_i				=> cols_s,
		caps_en_o			=> caps_en_s,
		keyb_valid_i		=> keyb_valid_s,
		keyb_data_i			=> keyb_data_s,
		keymap_addr_o		=> keymap_addr_s,
		keymap_data_o		=> keymap_data_s,
		keymap_we_n_o		=> keymap_we_n_s,
		audio_scc_o			=> audio_scc_s,
		audio_psg_o			=> audio_psg_s,
		beep_o				=> beep_s,
		opll_mo_o			=> opll_mo_s,
		opll_ro_o			=> opll_ro_s,
		volumes_o			=> volumes_s,
		k7_motor_o			=> open,
		k7_audio_o			=> k7_audio_s,
		k7_audio_i			=> ear_q(1),
		joy1_up_i			=> joy1_q(0),
		joy1_down_i			=> joy1_q(1),
		joy1_left_i			=> joy1_q(2),
		joy1_right_i		=> joy1_q(3),
		joy1_btn1_i			=> joy1_q(4),
		joy1_btn2_i			=> joy1_q(5),
		joy1_out_o			=> open,
		joy2_up_i			=> joy2_q(0),
		joy2_down_i			=> joy2_q(1),
		joy2_left_i			=> joy2_q(2),
		joy2_right_i		=> joy2_q(3),
		joy2_btn1_i			=> joy2_q(4),
		joy2_btn2_i			=> joy2_q(5),
		joy2_out_o			=> open,
		rgb_r_o				=> vdp_r_s,
		rgb_g_o				=> vdp_g_s,
		rgb_b_o				=> vdp_b_s,
		hsync_n_o			=> vdp_hs_n_s,
		vsync_n_o			=> vdp_vs_n_s,
		blank_o				=> vdp_blank_s,
		flspi_cs_n_o		=> open,				-- never touch the Next's config flash
		spi2_cs_n_o			=> spi2_cs_n_s,
		spi_cs_n_o			=> spi_cs_n_s,
		spi_sclk_o			=> sd_sclk_o,
		spi_mosi_o			=> sd_mosi_o,
		spi_miso_i			=> sd_miso_i,
		sd_pres_n_i			=> '0',
		sd_wp_i				=> '0',
		D_slots_o			=> D_slots_o,
		D_ipl_en_o			=> D_ipl_en_o
	);

	sd_cs0_n_o	<= spi_cs_n_s;
	sd_cs1_n_o	<= spi2_cs_n_s;
	mic_o		<= k7_audio_s;

	---------------------------------------------------------------------------
	-- SRAM (IS61WV204816, 10 ns): registered control, byte lanes by address bit 0
	---------------------------------------------------------------------------
	process (clock_master_i)
	begin
		if rising_edge(clock_master_i) then
			ram_addr_o		<= ram_addr_s(21 downto 1);
			ram_lb_n_r		<= ram_addr_s(0);
			ram_ub_n_r		<= not ram_addr_s(0);
			ram_cs_n_r		<= ram_ce_n_s;
			ram_oe_n_r		<= ram_oe_n_s or ram_ce_n_s or not ram_we_n_s;
			ram_we_n_r		<= ram_we_n_s;
			ram_we_n_q		<= ram_we_n_s;
			ram_data_o		<= ram_data_to_s & ram_data_to_s;
			ram_data_oe_r	<= not ram_we_n_s or not ram_we_n_q;		-- hold data one clock after WE
			ram_a0_q		<= ram_addr_s(0);
		end if;
	end process;

	ram_lb_n_o		<= ram_lb_n_r;
	ram_ub_n_o		<= ram_ub_n_r;
	ram_cs_n_o		<= ram_cs_n_r;
	ram_oe_n_o		<= ram_oe_n_r;
	ram_we_n_o		<= ram_we_n_r;
	ram_data_oe_o	<= ram_data_oe_r;

	ram_data_from_s	<= ram_data_i( 7 downto 0) when ram_a0_q = '0' else ram_data_i(15 downto 8);

	---------------------------------------------------------------------------
	-- VRAM 128K in block RAM
	---------------------------------------------------------------------------
	vram: entity work.vram_bram
	port map (
		clock_i		=> clock_master_i,
		dhclk_i		=> vdp_dhclk_s,
		dlclk_i		=> vdp_dlclk_s,
		addr_i		=> vram_addr_s,
		we_n_i		=> vram_we_n_s,
		data_i		=> vram_do_s,
		data_o		=> vram_di_s
	);

	---------------------------------------------------------------------------
	-- Video: VDP 31 KHz -> 720x480p
	---------------------------------------------------------------------------
	vout: entity work.video_out
	port map (
		clock_vdp_i		=> clock_master_i,
		vdp_r_i			=> vdp_r_s,
		vdp_g_i			=> vdp_g_s,
		vdp_b_i			=> vdp_b_s,
		vdp_hs_n_i		=> vdp_hs_n_s,
		vdp_vs_n_i		=> vdp_vs_n_s,
		vdp_blank_i		=> vdp_blank_s,
		clock_pix_i		=> clock_pix_i,
		scanlines_i		=> scanlines_s,
		r_o				=> video_r_o,
		g_o				=> video_g_o,
		b_o				=> video_b_o,
		hs_n_o			=> video_hs_n_o,
		vs_n_o			=> video_vs_n_o,
		blank_o			=> video_blank_o
	);

	---------------------------------------------------------------------------
	-- Keyboards: PS/2 (MSX1FPGA) and Next membrane, ANDed
	---------------------------------------------------------------------------
	ps2kb: entity work.keyboard
	generic map (ps2_signals_separated_g => true)
	port map (
		clock_i			=> clock_kb_i,
		reset_i			=> reset_s,
		rows_coded_i	=> rows_s,
		cols_o			=> ps2_cols_s,
		keymap_addr_i	=> keymap_addr_s,
		keymap_data_i	=> keymap_data_s,
		keymap_we_n_i	=> keymap_we_n_s,
		led_caps_i		=> caps_en_s,
		ps2_clk_i		=> ps2_clk_i,
		ps2_clk_o		=> ps2_clk_o,
		ps2_data_i		=> ps2_data_i,
		ps2_data_o		=> ps2_data_o,
		keyb_valid_o	=> keyb_valid_s,
		keyb_data_o		=> keyb_data_s,
		reset_o			=> soft_reset_k_s,
		por_o			=> soft_por_s,
		reload_core_o	=> reload_k_s,
		extra_keys_o	=> extra_keys_s			-- F11, Print Screen, Scroll Lock, Pause/Break
	);

	memkb: entity work.next_keyboard
	port map (
		clock_i				=> clock_master_i,
		reset_i				=> por_s,
		membrane_rows_n_o	=> keyb_row_n_o,
		membrane_cols_i		=> keyb_col_i,
		msx_row_i			=> rows_s,
		msx_cols_o			=> mem_cols_s
	);

	cols_s	<= ps2_cols_s and mem_cols_s;

	---------------------------------------------------------------------------
	-- Joysticks: the two ports share the pins through joysel
	---------------------------------------------------------------------------
	process (clock_master_i)
	begin
		if rising_edge(clock_master_i) then
			joy_pins_q	<= joyp9_i & joyp6_i & joyp4_i & joyp3_i & joyp2_i & joyp1_i;
			joy_cnt_q	<= joy_cnt_q + 1;
			if joy_cnt_q = 1000 then									-- ~46 us after select
				if joy_sel_q = '0' then
					joy1_q	<= joy_pins_q;
				else
					joy2_q	<= joy_pins_q;
				end if;
			elsif joy_cnt_q = 1023 then
				joy_sel_q	<= not joy_sel_q;
			end if;
		end if;
	end process;

	joysel_o	<= joy_sel_q;

	---------------------------------------------------------------------------
	-- Buttons: RESET = MSX reset, NMI = turbo toggle, DRIVE = back to the Next
	---------------------------------------------------------------------------
	process (clock_master_i)
	begin
		if rising_edge(clock_master_i) then
			btn_sync_q(5 downto 3) <= btn_sync_q(2 downto 0);
			btn_sync_q(2 downto 0) <= btn_nmi_n_i & btn_drive_n_i & btn_reset_n_i;
			for i in 0 to 2 loop
				if btn_sync_q(3 + i) = btn_q(i) then					-- raw (active low) differs from state
					btn_cnt_q(i) <= btn_cnt_q(i) + 1;
					if btn_cnt_q(i) = 2**debounce_bits_g - 1 then
						btn_q(i) <= not btn_q(i);
					end if;
				else
					btn_cnt_q(i) <= (others => '0');
				end if;
			end loop;
			btn_prev_q	<= btn_q;
		end if;
	end process;

	turbo_k_s	<= extra_keys_s(3) or btn_q(2);						-- F11 or NMI button
	reboot_o	<= btn_q(1) or reload_k_s;								-- DRIVE button or Ctrl+Alt+Backspace on PS/2

	-- Scroll Lock toggles scanlines
	process (clock_master_i)
	begin
		if rising_edge(clock_master_i) then
			scanlines_k_q <= extra_keys_s(1);
			if scanlines_k_q = '0' and extra_keys_s(1) = '1' then
				scanlines_s <= not scanlines_s;
			end if;
		end if;
	end process;

	---------------------------------------------------------------------------
	-- Resets
	---------------------------------------------------------------------------
	-- Next port: the RESET button is a power-on reset, so the IPL game menu runs again
	por_s		<= '1'	when pll_locked_i = '0' or soft_por_s = '1' or btn_q(0) = '1'	else '0';
	-- Next port: in MSX1FPGA reset_s was '1' only while the counter was 01 and it
	-- cleared the counter asynchronously, a pulse of a few ns that only asynchronous
	-- resets catch. The PIO, slot expander and switched I/O now reset synchronously
	-- (openXC7 builds asynchronous loads wrongly), so the reset is held during the
	-- power-on reset and for the last 15 clocks of the count, all synchronous.
	reset_s		<= '1'	when por_s = '1' or btn_q(0) = '1' or
							 (soft_rst_cnt_s /= X"00" and soft_rst_cnt_s < X"10")	else '0';

	process(clock_master_i)
	begin
		if rising_edge(clock_master_i) then
			if (soft_reset_k_s = '1' or soft_reset_s_s = '1' or por_s = '1') and soft_rst_cnt_s = X"00" then
				soft_rst_cnt_s	<= X"FF";
			elsif soft_rst_cnt_s /= X"00" then
				soft_rst_cnt_s <= soft_rst_cnt_s - 1;
			end if;
		end if;
	end process;

	---------------------------------------------------------------------------
	-- Audio
	---------------------------------------------------------------------------
	process (clock_master_i)
	begin
		if rising_edge(clock_master_i) then
			ear_q <= ear_q(0) & ear_i;
		end if;
	end process;

	mixer: entity work.mixeru
	port map (
		clock_audio_i	=> clock_master_i,
		volumes_i		=> volumes_s,
		beep_i			=> beep_s,
		ear_i			=> ear_q(1),
		audio_scc_i		=> audio_scc_s,
		audio_psg_i		=> audio_psg_s,
		opll_mo_i		=> opll_mo_s,
		opll_ro_i		=> opll_ro_s,
		audio_mix_l_o	=> audio_l_s,
		audio_mix_r_o	=> audio_r_s
	);

	-- first order sigma-delta DACs at 21.5 MHz
	process (clock_master_i)
	begin
		if rising_edge(clock_master_i) then
			dsm_l_q	<= ('0' & dsm_l_q(15 downto 0)) + ('0' & audio_l_s);
			dsm_r_q	<= ('0' & dsm_r_q(15 downto 0)) + ('0' & audio_r_s);
			pcm_l_q	<= (not audio_l_s(15)) & std_logic_vector(audio_l_s(14 downto 0));	-- to signed
			pcm_r_q	<= (not audio_r_s(15)) & std_logic_vector(audio_r_s(14 downto 0));
		end if;
	end process;

	audio_l_o	<= dsm_l_q(16);
	audio_r_o	<= dsm_r_q(16);

	-- PCM to the pixel clock domain: take a value only when stable for two clocks
	process (clock_pix_i)
	begin
		if rising_edge(clock_pix_i) then
			pcm_l1_q <= pcm_l_q;
			pcm_l2_q <= pcm_l1_q;
			pcm_r1_q <= pcm_r_q;
			pcm_r2_q <= pcm_r1_q;
			if pcm_l1_q = pcm_l2_q then audio_pcm_l_o <= pcm_l2_q; end if;
			if pcm_r1_q = pcm_r2_q then audio_pcm_r_o <= pcm_r2_q; end if;
		end if;
	end process;

end architecture;
