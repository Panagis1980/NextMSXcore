-------------------------------------------------------------------------------
--
-- VDP (31 KHz) -> 720x480p 60Hz converter for HDMI and VGA
--
-- The ESE/OCM VDP in 31 KHz mode outputs lines of 684 clocks (21.48 MHz) with a
-- 576 clock active window. The pixel clock here is exactly 5/4 of the VDP clock
-- (both from the same MMCM), so one output line of 855 pixel clocks lasts as
-- long as one VDP line, and 576 * 5/4 = 720 active pixels.
--
-- * Each VDP line is written into one half of a 2-line buffer (VDP clock domain)
-- * The output timing generator is re-aligned on every VDP hsync and vsync, and
--   reads the previous (complete) line, stretching it 5:4 (i0 i0 i1 i2 i3 ...)
-- * Pixels the VDP did not send (lines it blanks around its vsync, the end of
--   the window after x_skip_g, the x_shift_g pixels on the left) are shown in
--   the border colour, taken from the first pixel of the last VDP line.
-- * Output timing (CEA-861 720x480p, but 855 clocks per line, ~59.9 Hz):
--     H: active 720, front 16, sync 62, back 57 (total 855)
--     V: active 480, front 9,  sync 6,  back ~29 (total = VDP frame, 524 lines)
--   Syncs are active low.
--
-------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity video_out is
	generic (
		h_lock_g	: integer := 736;		-- output hcnt value loaded at each VDP hsync
		v_lock_g	: integer := 11;		-- output vcnt of the line after each VDP vsync:
											-- centres the 192 line picture (lines 48-431)
		x_skip_g	: integer := 4;			-- VDP clocks at the start of its active window
											-- that carry no picture yet (pipeline delay)
		x_shift_g	: integer := 7			-- VDP clocks the picture is moved right (centring)
	);
	port (
		-- VDP side (21.48 MHz)
		clock_vdp_i		: in  std_logic;
		vdp_r_i			: in  std_logic_vector(5 downto 0);
		vdp_g_i			: in  std_logic_vector(5 downto 0);
		vdp_b_i			: in  std_logic_vector(5 downto 0);
		vdp_hs_n_i		: in  std_logic;
		vdp_vs_n_i		: in  std_logic;
		vdp_blank_i		: in  std_logic;
		-- Output side (pixel clock = 5/4 VDP clock)
		clock_pix_i		: in  std_logic;
		scanlines_i		: in  std_logic		:= '0';
		r_o				: out std_logic_vector(7 downto 0);
		g_o				: out std_logic_vector(7 downto 0);
		b_o				: out std_logic_vector(7 downto 0);
		hs_n_o			: out std_logic;
		vs_n_o			: out std_logic;
		blank_o			: out std_logic
	);
end entity;

architecture rtl of video_out is

	constant H_ACTIVE	: integer := 720;
	constant H_SYNC_B	: integer := 736;
	constant H_SYNC_E	: integer := 798;
	constant H_LAST		: integer := 854;
	constant V_ACTIVE	: integer := 480;
	constant V_SYNC_B	: integer := 489;
	constant V_SYNC_E	: integer := 495;
	constant V_LAST		: integer := 523;		-- 524 lines = one VDP field (NTSC, non-interlaced)

	type linebuf_t is array (0 to 2047) of std_logic_vector(17 downto 0);
	signal linebuf_s	: linebuf_t;
	attribute ram_style : string;
	attribute ram_style of linebuf_s : signal is "block";

	-- VDP side
	signal hs_n_q		: std_logic := '1';
	signal vs_n_q		: std_logic := '1';
	signal wpar_q		: std_logic := '0';
	signal frame_q		: std_logic := '0';
	signal x_w_q		: unsigned(9 downto 0) := (others => '0');
	signal skip_q		: integer range 0 to 15 := 0;
	signal len0_q		: unsigned(9 downto 0) := (others => '0');	-- pixels written per half
	signal len1_q		: unsigned(9 downto 0) := (others => '0');
	signal border_q		: std_logic_vector(17 downto 0) := (others => '0');

	-- Output side
	signal wpar_sync_q	: std_logic_vector(2 downto 0) := (others => '0');
	signal frame_sync_q	: std_logic_vector(2 downto 0) := (others => '0');
	signal rpar_q		: std_logic := '0';
	signal hcnt_q		: integer range 0 to 1023 := 0;
	signal vcnt_q		: integer range 0 to 1023 := 0;
	signal vlock_q		: std_logic := '0';		-- VDP vsync seen: reload vcnt at the next line
	signal x_r_q		: unsigned(9 downto 0) := (others => '0');
	signal ph_q			: integer range 0 to 4 := 0;
	signal rdata_q		: std_logic_vector(17 downto 0);
	signal inside1_q	: std_logic := '0';
	signal active1_q	: std_logic := '0';
	signal hs1_q		: std_logic := '1';
	signal vs1_q		: std_logic := '1';
	signal dark1_q		: std_logic := '0';

begin

	---------------------------------------------------------------------------
	-- Write side
	---------------------------------------------------------------------------
	process (clock_vdp_i)
	begin
		if rising_edge(clock_vdp_i) then
			hs_n_q	<= vdp_hs_n_i;
			vs_n_q	<= vdp_vs_n_i;

			if hs_n_q = '1' and vdp_hs_n_i = '0' then			-- new line
				if wpar_q = '0' then len0_q <= x_w_q; else len1_q <= x_w_q; end if;
				x_w_q	<= (others => '0');
				skip_q	<= x_skip_g;
				wpar_q	<= not wpar_q;
			elsif vdp_blank_i = '0' and skip_q /= 0 then
				skip_q	<= skip_q - 1;
			elsif vdp_blank_i = '0' then
				linebuf_s(to_integer(wpar_q & x_w_q)) <= vdp_r_i & vdp_g_i & vdp_b_i;
				if x_w_q = 0 then
					border_q <= vdp_r_i & vdp_g_i & vdp_b_i;
				end if;
				if x_w_q /= "1111111111" then
					x_w_q <= x_w_q + 1;
				end if;
			end if;

			if vs_n_q = '1' and vdp_vs_n_i = '0' then			-- new frame
				frame_q	<= not frame_q;
			end if;
		end if;
	end process;

	---------------------------------------------------------------------------
	-- Read side / output timing
	---------------------------------------------------------------------------
	process (clock_pix_i)
		variable active_v : boolean;
		variable pix_v    : std_logic_vector(17 downto 0);
	begin
		if rising_edge(clock_pix_i) then
			wpar_sync_q		<= wpar_sync_q(1 downto 0) & wpar_q;
			frame_sync_q	<= frame_sync_q(1 downto 0) & frame_q;

			-- horizontal
			if wpar_sync_q(2) /= wpar_sync_q(1) then
				hcnt_q	<= h_lock_g;
				rpar_q	<= not wpar_sync_q(1);					-- the line just completed
			elsif hcnt_q = H_LAST then
				hcnt_q	<= 0;
			else
				hcnt_q	<= hcnt_q + 1;
			end if;

			-- vertical
			-- (applied at a line boundary; with V_LAST = one VDP field the reload
			-- does not change anything once locked)
			if hcnt_q = H_LAST then
				vlock_q	<= '0';
				if vlock_q = '1' then
					vcnt_q <= v_lock_g;
				elsif vcnt_q = V_LAST then
					vcnt_q <= 0;
				else
					vcnt_q <= vcnt_q + 1;
				end if;
			end if;
			if frame_sync_q(2) /= frame_sync_q(1) then
				vlock_q	<= '1';
			end if;

			-- 5:4 horizontal stretch: input index for the pixel being fetched
			if hcnt_q = H_LAST or wpar_sync_q(2) /= wpar_sync_q(1) then
				x_r_q	<= to_unsigned(1024 - x_shift_g, 10);	-- "negative" = border
				ph_q	<= 0;
			elsif hcnt_q < H_ACTIVE then
				if ph_q = 4 then
					ph_q	<= 0;
				else
					ph_q	<= ph_q + 1;
				end if;
				if ph_q /= 0 then
					x_r_q	<= x_r_q + 1;
				end if;
			end if;

			-- stage 1: RAM read + timing signals aligned with it
			rdata_q		<= linebuf_s(to_integer(rpar_q & x_r_q));
			-- len0/len1/border_q come from the VDP domain; the half being read was
			-- completed a line ago, so they are stable here
			if (rpar_q = '0' and x_r_q < len0_q) or (rpar_q = '1' and x_r_q < len1_q) then
				inside1_q <= '1';
			else
				inside1_q <= '0';
			end if;
			active_v	:= hcnt_q < H_ACTIVE and vcnt_q < V_ACTIVE;
			if active_v then active1_q <= '1'; else active1_q <= '0'; end if;
			if hcnt_q >= H_SYNC_B and hcnt_q < H_SYNC_E then hs1_q <= '0'; else hs1_q <= '1'; end if;
			if vcnt_q >= V_SYNC_B and vcnt_q < V_SYNC_E then vs1_q <= '0'; else vs1_q <= '1'; end if;
			if scanlines_i = '1' and (vcnt_q mod 2) = 1 then dark1_q <= '1'; else dark1_q <= '0'; end if;

			-- stage 2: outputs
			hs_n_o	<= hs1_q;
			vs_n_o	<= vs1_q;
			blank_o	<= not active1_q;
			if inside1_q = '1' then
				pix_v := rdata_q;
			else
				pix_v := border_q;
			end if;
			if active1_q = '1' then
				if dark1_q = '1' then
					r_o <= '0' & pix_v(17 downto 12) & '0';
					g_o <= '0' & pix_v(11 downto  6) & '0';
					b_o <= '0' & pix_v( 5 downto  0) & '0';
				else
					r_o <= pix_v(17 downto 12) & pix_v(17 downto 16);
					g_o <= pix_v(11 downto  6) & pix_v(11 downto 10);
					b_o <= pix_v( 5 downto  0) & pix_v( 5 downto  4);
				end if;
			else
				r_o <= (others => '0');
				g_o <= (others => '0');
				b_o <= (others => '0');
			end if;
		end if;
	end process;

end architecture;
