-------------------------------------------------------------------------------
--
-- Testbench: msx2_board with an SRAM model preloaded with MSXROMS.ROM
-- (IPL skipped), dumping the 720x480 output frames as PPM images.
--
-- generics: rom_file_g  - 64K MSXROMS.ROM (MAIN 32K + EXT 16K + SUB 16K)
--           frames_g    - number of frames to dump before stopping
--           out_dir_g   - directory for frame_NNN.ppm
--
-------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_msx2 is
	generic (
		rom_file_g	: string	:= "MSXROMS.ROM";
		frames_g	: integer	:= 60;
		out_dir_g	: string	:= ".";
		ipl_g		: boolean	:= false		-- true: run the IPL (cartridge menu) at power-on
	);
end entity;

architecture sim of tb_msx2 is

	-- 215 MHz tick (4.651163 ns): master toggles every 5 ticks (21.5 MHz),
	-- pixel every 4 ticks (26.875 MHz)
	constant base_half_c	: time := 4651163 fs;		-- one 215 MHz tick

	signal clk_master		: std_logic := '0';
	signal clk_pix			: std_logic := '0';
	signal clk_kb			: std_logic := '0';
	signal kb_ce_q			: std_logic := '0';
	signal clock_3m_en		: std_logic;
	signal locked			: std_logic := '0';

	signal ram_addr			: std_logic_vector(20 downto 0);
	signal ram_data_to_fpga	: std_logic_vector(15 downto 0);
	signal ram_data_fpga	: std_logic_vector(15 downto 0);
	signal ram_data_oe		: std_logic;
	signal ram_lb_n			: std_logic;
	signal ram_ub_n			: std_logic;
	signal ram_oe_n			: std_logic;
	signal ram_we_n			: std_logic;
	signal ram_cs_n			: std_logic;

	signal ps2_clk			: std_logic := 'H';
	signal ps2_data			: std_logic := 'H';
	signal keyb_row_n		: std_logic_vector(7 downto 0);
	signal keyb_col			: std_logic_vector(6 downto 0) := (others => '1');

	signal vr, vg, vb		: std_logic_vector(7 downto 0);
	signal vhs, vvs, vblank	: std_logic;
	signal slots			: std_logic_vector(7 downto 0);

	type sram_t is array (0 to 2**21 - 1) of std_logic_vector(15 downto 0);

begin

	---------------------------------------------------------------------------
	-- Clocks
	---------------------------------------------------------------------------
	process
		variable n : integer := 0;
	begin
		wait for base_half_c;
		n := n + 1;
		if n mod 5 = 0 then clk_master <= not clk_master; end if;
		if n mod 4 = 0 then clk_pix <= not clk_pix; end if;
		if n = 20 * 2000 then locked <= '1'; end if;
		if n = 1000000000 then n := 0; end if;
	end process;

	-- BUFGCE model: CE latched while the clock is low
	process (clk_master, clock_3m_en)
	begin
		if clk_master = '0' then
			kb_ce_q <= clock_3m_en;
		end if;
	end process;
	clk_kb <= clk_master and kb_ce_q;

	---------------------------------------------------------------------------
	-- DUT
	---------------------------------------------------------------------------
	dut: entity work.msx2_board
	generic map (
		debounce_bits_g	=> 4,
		skip_ipl_g		=> not ipl_g
	)
	port map (
		clock_master_i	=> clk_master,
		clock_pix_i		=> clk_pix,
		clock_kb_i		=> clk_kb,
		clock_3m_en_o	=> clock_3m_en,
		pll_locked_i	=> locked,
		ram_addr_o		=> ram_addr,
		ram_data_i		=> ram_data_to_fpga,
		ram_data_o		=> ram_data_fpga,
		ram_data_oe_o	=> ram_data_oe,
		ram_lb_n_o		=> ram_lb_n,
		ram_ub_n_o		=> ram_ub_n,
		ram_oe_n_o		=> ram_oe_n,
		ram_we_n_o		=> ram_we_n,
		ram_cs_n_o		=> ram_cs_n,
		ps2_clk_i		=> '1',
		ps2_clk_o		=> open,
		ps2_data_i		=> '1',
		ps2_data_o		=> open,
		keyb_row_n_o	=> keyb_row_n,
		keyb_col_i		=> keyb_col,
		sd_cs0_n_o		=> open,
		sd_cs1_n_o		=> open,
		sd_sclk_o		=> open,
		sd_mosi_o		=> open,
		sd_miso_i		=> '1',
		joyp1_i			=> '1',
		joyp2_i			=> '1',
		joyp3_i			=> '1',
		joyp4_i			=> '1',
		joyp6_i			=> '1',
		joyp9_i			=> '1',
		joysel_o		=> open,
		btn_reset_n_i	=> '1',
		btn_drive_n_i	=> '1',
		btn_nmi_n_i		=> '1',
		ear_i			=> '0',
		mic_o			=> open,
		audio_l_o		=> open,
		audio_r_o		=> open,
		audio_pcm_l_o	=> open,
		audio_pcm_r_o	=> open,
		video_r_o		=> vr,
		video_g_o		=> vg,
		video_b_o		=> vb,
		video_hs_n_o	=> vhs,
		video_vs_n_o	=> vvs,
		video_blank_o	=> vblank,
		reboot_o		=> open,
		D_slots_o		=> slots,
		D_ipl_en_o		=> open
	);

	---------------------------------------------------------------------------
	-- SRAM model (asynchronous, 2M x 16), preloaded with the ROMs
	---------------------------------------------------------------------------
	sram: process
		type char_file_t is file of character;
		file f			: char_file_t;
		variable mem	: sram_t := (others => (others => '0'));
		variable c		: character;
		variable a		: integer;
		variable st		: file_open_status;
		variable w		: std_logic_vector(15 downto 0);
	begin
		file_open(st, f, rom_file_g, read_mode);
		assert st = open_ok report "cannot open " & rom_file_g severity failure;
		a := 0;
		while not endfile(f) and a < 65536 loop
			read(f, c);
			w := mem(a / 2);
			if a mod 2 = 0 then
				w(7 downto 0) := std_logic_vector(to_unsigned(character'pos(c), 8));
			else
				w(15 downto 8) := std_logic_vector(to_unsigned(character'pos(c), 8));
			end if;
			mem(a / 2) := w;
			a := a + 1;
		end loop;
		file_close(f);
		report "SRAM: loaded " & integer'image(a) & " bytes from " & rom_file_g;

		loop
			wait on ram_addr, ram_cs_n, ram_oe_n, ram_we_n, ram_lb_n, ram_ub_n, ram_data_fpga, ram_data_oe;
			if ram_cs_n = '0' and ram_we_n = '0' and ram_data_oe = '1' and not is_x(ram_addr) then
				w := mem(to_integer(unsigned(ram_addr)));
				if ram_lb_n = '0' then w( 7 downto 0) := ram_data_fpga( 7 downto 0); end if;
				if ram_ub_n = '0' then w(15 downto 8) := ram_data_fpga(15 downto 8); end if;
				mem(to_integer(unsigned(ram_addr))) := w;
			end if;
			if ram_cs_n = '0' and ram_oe_n = '0' and ram_we_n = '1' and not is_x(ram_addr) then
				ram_data_to_fpga <= mem(to_integer(unsigned(ram_addr))) after 10 ns;
			else
				ram_data_to_fpga <= (others => 'Z') after 3 ns;
			end if;
		end loop;
	end process;

	---------------------------------------------------------------------------
	-- Frame grabber: 720x480 -> PPM (P6)
	---------------------------------------------------------------------------
	grab: process (clk_pix)
		type char_file_t is file of character;
		type frame_t is array (0 to 720 * 480 * 3 - 1) of character;
		variable frame		: frame_t;
		variable x, y		: integer := 0;
		variable n			: integer := 0;
		variable prev_hs	: std_logic := '1';
		variable prev_vs	: std_logic := '1';
		variable had_pixel	: boolean := false;
		file f				: char_file_t;
		variable st			: file_open_status;
		variable hdr		: line;

		function num3(i : integer) return string is
			variable s : string(1 to 3);
		begin
			s(1) := character'val(48 + (i / 100) mod 10);
			s(2) := character'val(48 + (i / 10) mod 10);
			s(3) := character'val(48 + i mod 10);
			return s;
		end function;

		procedure put_str(s : string) is
		begin
			for i in s'range loop
				write(f, s(i));
			end loop;
		end procedure;

	begin
		if rising_edge(clk_pix) then
			if vblank = '0' then
				if x < 720 and y < 480 then
					frame((y * 720 + x) * 3 + 0) := character'val(to_integer(unsigned(vr)));
					frame((y * 720 + x) * 3 + 1) := character'val(to_integer(unsigned(vg)));
					frame((y * 720 + x) * 3 + 2) := character'val(to_integer(unsigned(vb)));
				end if;
				x := x + 1;
				had_pixel := true;
			end if;
			if prev_hs = '1' and vhs = '0' then
				if had_pixel then y := y + 1; end if;
				x := 0;
				had_pixel := false;
			end if;
			if prev_vs = '1' and vvs = '0' then
				if y > 0 then
					file_open(st, f, out_dir_g & "/frame_" & num3(n) & ".ppm", write_mode);
					put_str("P6" & LF & "720 480" & LF & "255" & LF);
					for i in frame'range loop
						write(f, frame(i));
					end loop;
					file_close(f);
					report "frame " & integer'image(n) & " written (" & integer'image(y) & " active lines), slots=" &
						integer'image(to_integer(unsigned(slots)));
					n := n + 1;
					if n >= frames_g then
						report "done" severity failure;
					end if;
				end if;
				y := 0;
			end if;
			prev_hs := vhs;
			prev_vs := vvs;
		end if;
	end process;

end architecture;
