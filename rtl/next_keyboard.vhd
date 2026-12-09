-------------------------------------------------------------------------------
--
-- ZX Spectrum Next membrane keyboard -> MSX keyboard matrix
--
-- Membrane: 8 rows (driven low one at a time, open drain), 7 columns (pull-ups)
--   row  col0  col1  col2  col3  col4  | col5        col6
--   0    CS    Z     X     C     V     | EXTEND      UP
--   1    A     S     D     F     G     | CAPS LOCK   GRAPH
--   2    Q     W     E     R     T     | TRUE VIDEO  INV VIDEO
--   3    1     2     3     4     5     | BREAK       EDIT
--   4    0     9     8     7     6     | ;           "
--   5    P     O     I     U     Y     | ,           .
--   6    ENTER L     K     J     H     | DELETE      RIGHT
--   7    SPACE SS    M     N     B     | LEFT        DOWN
--
-- MSX mapping (international layout):
--   letters, digits, ENTER, SPACE      : same keys
--   CAPS SHIFT                         : SHIFT
--   SYMBOL SHIFT + key                 : the symbol printed on the key
--   UP/DOWN/LEFT/RIGHT                 : cursor keys
--   DELETE / BREAK / EDIT              : BS / STOP / ESC
--   GRAPH / CAPS LOCK                  : GRAPH / CAPS
--   TRUE VIDEO / INV VIDEO             : CTRL / CODE
--   ; , . "                            : same symbols
--   EXTEND + 1..5                      : F1..F5
--   EXTEND + 6..0                      : F6..F10 (SHIFT + F1..F5)
--   EXTEND + T / S / H / I / D         : TAB / SELECT / HOME / INS / DEL
--   EXTEND + C / G / K                 : CTRL / GRAPH / CODE
--   EXTEND + ENTER / SPACE             : RETURN / SPACE
--
-------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity next_keyboard is
	generic (
		row_time_bits_g	: integer := 9				-- 2^9 clocks per row (~24 us at 21.5 MHz)
	);
	port (
		clock_i				: in  std_logic;
		reset_i				: in  std_logic;
		-- membrane
		membrane_rows_n_o	: out std_logic_vector(7 downto 0);		-- '0' = drive row low, '1' = high-Z
		membrane_cols_i		: in  std_logic_vector(6 downto 0);
		-- MSX
		msx_row_i			: in  std_logic_vector(3 downto 0);
		msx_cols_o			: out std_logic_vector(7 downto 0)		-- active low
	);
end entity;

architecture rtl of next_keyboard is

	type zx_matrix_t is array (0 to 7) of std_logic_vector(6 downto 0);
	type msx_matrix_t is array (0 to 15) of std_logic_vector(7 downto 0);

	signal row_q		: integer range 0 to 7 := 0;
	signal timer_q		: unsigned(row_time_bits_g-1 downto 0) := (others => '0');
	signal cols_s1_q	: std_logic_vector(6 downto 0) := (others => '1');
	signal cols_s2_q	: std_logic_vector(6 downto 0) := (others => '1');
	signal zx_q			: zx_matrix_t := (others => (others => '0'));	-- '1' = pressed
	signal msx_q		: msx_matrix_t := (others => (others => '0'));	-- '1' = pressed

begin

	-- Scan
	process (clock_i)
	begin
		if rising_edge(clock_i) then
			cols_s1_q	<= membrane_cols_i;
			cols_s2_q	<= cols_s1_q;
			if reset_i = '1' then
				row_q	<= 0;
				timer_q	<= (others => '0');
				zx_q	<= (others => (others => '0'));
			else
				timer_q <= timer_q + 1;
				if timer_q = 2**row_time_bits_g - 1 then
					zx_q(row_q) <= not cols_s2_q;				-- sample at the end of the row time
					if row_q = 7 then
						row_q <= 0;
					else
						row_q <= row_q + 1;
					end if;
				end if;
			end if;
		end if;
	end process;

	rows: for i in 0 to 7 generate
		membrane_rows_n_o(i) <= '0' when row_q = i else '1';
	end generate;

	-- Translation
	process (clock_i)
		variable m			: msx_matrix_t;
		variable cs, ss, ex	: boolean;
		variable need_sh	: boolean;		-- a symbol needs MSX SHIFT
		variable no_sh		: boolean;		-- a symbol needs MSX SHIFT released

		procedure key(variable mm : inout msx_matrix_t; r : integer; c : integer) is
		begin
			mm(r)(c) := '1';
		end procedure;

		procedure sym(variable mm : inout msx_matrix_t; variable nsh : inout boolean; variable xsh : inout boolean;
					  pressed : std_logic; r : integer; c : integer; sh : boolean) is
		begin
			if pressed = '1' then
				mm(r)(c) := '1';
				if sh then nsh := true; else xsh := true; end if;
			end if;
		end procedure;

	begin
		if rising_edge(clock_i) then
			m		:= (others => (others => '0'));
			need_sh	:= false;
			no_sh	:= false;
			cs		:= zx_q(0)(0) = '1';
			ss		:= zx_q(7)(1) = '1';
			ex		:= zx_q(0)(5) = '1';

			-- keys that work in every mode
			if zx_q(0)(6) = '1' then key(m, 8, 5); end if;				-- UP
			if zx_q(7)(6) = '1' then key(m, 8, 6); end if;				-- DOWN
			if zx_q(7)(5) = '1' then key(m, 8, 4); end if;				-- LEFT
			if zx_q(6)(6) = '1' then key(m, 8, 7); end if;				-- RIGHT
			if zx_q(6)(5) = '1' then key(m, 7, 5); end if;				-- DELETE   -> BS
			if zx_q(3)(5) = '1' then key(m, 7, 4); end if;				-- BREAK    -> STOP
			if zx_q(3)(6) = '1' then key(m, 7, 2); end if;				-- EDIT     -> ESC
			if zx_q(1)(6) = '1' then key(m, 6, 2); end if;				-- GRAPH
			if zx_q(1)(5) = '1' then key(m, 6, 3); end if;				-- CAPS LOCK
			if zx_q(2)(5) = '1' then key(m, 6, 1); end if;				-- TRUE VIDEO -> CTRL
			if zx_q(2)(6) = '1' then key(m, 6, 4); end if;				-- INV VIDEO  -> CODE
			if zx_q(6)(0) = '1' then key(m, 7, 7); end if;				-- ENTER
			if zx_q(7)(0) = '1' then key(m, 8, 0); end if;				-- SPACE
			sym(m, need_sh, no_sh, zx_q(4)(5), 1, 7, false);							-- ;
			sym(m, need_sh, no_sh, zx_q(4)(6), 2, 0, true);							-- "
			sym(m, need_sh, no_sh, zx_q(5)(5), 2, 2, false);							-- ,
			sym(m, need_sh, no_sh, zx_q(5)(6), 2, 3, false);							-- .

			if ex then
				-- EXTEND: function keys and editing keys
				if zx_q(3)(0) = '1' then key(m, 6, 5); end if;			-- 1 F1
				if zx_q(3)(1) = '1' then key(m, 6, 6); end if;			-- 2 F2
				if zx_q(3)(2) = '1' then key(m, 6, 7); end if;			-- 3 F3
				if zx_q(3)(3) = '1' then key(m, 7, 0); end if;			-- 4 F4
				if zx_q(3)(4) = '1' then key(m, 7, 1); end if;			-- 5 F5
				sym(m, need_sh, no_sh, zx_q(4)(4), 6, 5, true);						-- 6 F6
				sym(m, need_sh, no_sh, zx_q(4)(3), 6, 6, true);						-- 7 F7
				sym(m, need_sh, no_sh, zx_q(4)(2), 6, 7, true);						-- 8 F8
				sym(m, need_sh, no_sh, zx_q(4)(1), 7, 0, true);						-- 9 F9
				sym(m, need_sh, no_sh, zx_q(4)(0), 7, 1, true);						-- 0 F10
				if zx_q(2)(4) = '1' then key(m, 7, 3); end if;			-- T TAB
				if zx_q(1)(1) = '1' then key(m, 7, 6); end if;			-- S SELECT
				if zx_q(6)(4) = '1' then key(m, 8, 1); end if;			-- H HOME
				if zx_q(5)(2) = '1' then key(m, 8, 2); end if;			-- I INS
				if zx_q(1)(2) = '1' then key(m, 8, 3); end if;			-- D DEL
				if zx_q(0)(3) = '1' then key(m, 6, 1); end if;			-- C CTRL
				if zx_q(1)(4) = '1' then key(m, 6, 2); end if;			-- G GRAPH
				if zx_q(6)(2) = '1' then key(m, 6, 4); end if;			-- K CODE

			elsif ss then
				-- SYMBOL SHIFT: symbols as printed on the Next keyboard
				sym(m, need_sh, no_sh, zx_q(0)(1), 1, 7, true);						-- Z  :
				sym(m, need_sh, no_sh, zx_q(0)(3), 2, 4, true);						-- C  ?
				sym(m, need_sh, no_sh, zx_q(0)(4), 2, 4, false);						-- V  /
				sym(m, need_sh, no_sh, zx_q(1)(0), 2, 1, true);						-- A  ~
				sym(m, need_sh, no_sh, zx_q(1)(1), 1, 4, true);						-- S  |
				sym(m, need_sh, no_sh, zx_q(1)(2), 1, 4, false);						-- D  \
				sym(m, need_sh, no_sh, zx_q(1)(3), 1, 5, true);						-- F  {
				sym(m, need_sh, no_sh, zx_q(1)(4), 1, 6, true);						-- G  }
				sym(m, need_sh, no_sh, zx_q(2)(3), 2, 2, true);						-- R  <
				sym(m, need_sh, no_sh, zx_q(2)(4), 2, 3, true);						-- T  >
				sym(m, need_sh, no_sh, zx_q(3)(0), 0, 1, true);						-- 1  !
				sym(m, need_sh, no_sh, zx_q(3)(1), 0, 2, true);						-- 2  @
				sym(m, need_sh, no_sh, zx_q(3)(2), 0, 3, true);						-- 3  #
				sym(m, need_sh, no_sh, zx_q(3)(3), 0, 4, true);						-- 4  $
				sym(m, need_sh, no_sh, zx_q(3)(4), 0, 5, true);						-- 5  %
				sym(m, need_sh, no_sh, zx_q(4)(4), 0, 7, true);						-- 6  &
				sym(m, need_sh, no_sh, zx_q(4)(3), 2, 0, false);						-- 7  '
				sym(m, need_sh, no_sh, zx_q(4)(2), 1, 1, true);						-- 8  (
				sym(m, need_sh, no_sh, zx_q(4)(1), 0, 0, true);						-- 9  )
				sym(m, need_sh, no_sh, zx_q(4)(0), 1, 2, true);						-- 0  _
				sym(m, need_sh, no_sh, zx_q(5)(0), 2, 0, true);						-- P  "
				sym(m, need_sh, no_sh, zx_q(5)(1), 1, 7, false);						-- O  ;
				sym(m, need_sh, no_sh, zx_q(5)(3), 1, 6, false);						-- U  ]
				sym(m, need_sh, no_sh, zx_q(5)(4), 1, 5, false);						-- Y  [
				sym(m, need_sh, no_sh, zx_q(6)(1), 1, 3, false);						-- L  =
				sym(m, need_sh, no_sh, zx_q(6)(2), 1, 3, true);						-- K  +
				sym(m, need_sh, no_sh, zx_q(6)(3), 1, 2, false);						-- J  -
				sym(m, need_sh, no_sh, zx_q(6)(4), 0, 6, true);						-- H  ^
				sym(m, need_sh, no_sh, zx_q(7)(2), 2, 3, false);						-- M  .
				sym(m, need_sh, no_sh, zx_q(7)(3), 2, 2, false);						-- N  ,
				sym(m, need_sh, no_sh, zx_q(7)(4), 1, 0, true);						-- B  *

			else
				-- plain keys
				if zx_q(0)(1) = '1' then key(m, 5, 7); end if;			-- Z
				if zx_q(0)(2) = '1' then key(m, 5, 5); end if;			-- X
				if zx_q(0)(3) = '1' then key(m, 3, 0); end if;			-- C
				if zx_q(0)(4) = '1' then key(m, 5, 3); end if;			-- V
				if zx_q(1)(0) = '1' then key(m, 2, 6); end if;			-- A
				if zx_q(1)(1) = '1' then key(m, 5, 0); end if;			-- S
				if zx_q(1)(2) = '1' then key(m, 3, 1); end if;			-- D
				if zx_q(1)(3) = '1' then key(m, 3, 3); end if;			-- F
				if zx_q(1)(4) = '1' then key(m, 3, 4); end if;			-- G
				if zx_q(2)(0) = '1' then key(m, 4, 6); end if;			-- Q
				if zx_q(2)(1) = '1' then key(m, 5, 4); end if;			-- W
				if zx_q(2)(2) = '1' then key(m, 3, 2); end if;			-- E
				if zx_q(2)(3) = '1' then key(m, 4, 7); end if;			-- R
				if zx_q(2)(4) = '1' then key(m, 5, 1); end if;			-- T
				if zx_q(3)(0) = '1' then key(m, 0, 1); end if;			-- 1
				if zx_q(3)(1) = '1' then key(m, 0, 2); end if;			-- 2
				if zx_q(3)(2) = '1' then key(m, 0, 3); end if;			-- 3
				if zx_q(3)(3) = '1' then key(m, 0, 4); end if;			-- 4
				if zx_q(3)(4) = '1' then key(m, 0, 5); end if;			-- 5
				if zx_q(4)(0) = '1' then key(m, 0, 0); end if;			-- 0
				if zx_q(4)(1) = '1' then key(m, 1, 1); end if;			-- 9
				if zx_q(4)(2) = '1' then key(m, 1, 0); end if;			-- 8
				if zx_q(4)(3) = '1' then key(m, 0, 7); end if;			-- 7
				if zx_q(4)(4) = '1' then key(m, 0, 6); end if;			-- 6
				if zx_q(5)(0) = '1' then key(m, 4, 5); end if;			-- P
				if zx_q(5)(1) = '1' then key(m, 4, 4); end if;			-- O
				if zx_q(5)(2) = '1' then key(m, 3, 6); end if;			-- I
				if zx_q(5)(3) = '1' then key(m, 5, 2); end if;			-- U
				if zx_q(5)(4) = '1' then key(m, 5, 6); end if;			-- Y
				if zx_q(6)(1) = '1' then key(m, 4, 1); end if;			-- L
				if zx_q(6)(2) = '1' then key(m, 4, 0); end if;			-- K
				if zx_q(6)(3) = '1' then key(m, 3, 7); end if;			-- J
				if zx_q(6)(4) = '1' then key(m, 3, 5); end if;			-- H
				if zx_q(7)(2) = '1' then key(m, 4, 2); end if;			-- M
				if zx_q(7)(3) = '1' then key(m, 4, 3); end if;			-- N
				if zx_q(7)(4) = '1' then key(m, 2, 7); end if;			-- B
			end if;

			-- SHIFT
			if need_sh or (cs and not no_sh and not ss) then
				m(6)(0) := '1';
			end if;

			msx_q <= m;
		end if;
	end process;

	msx_cols_o <= not msx_q(to_integer(unsigned(msx_row_i)));

end architecture;
