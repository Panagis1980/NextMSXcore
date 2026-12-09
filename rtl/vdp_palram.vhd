--
-- vdp_palram.vhd
--   V9958 palette memory with the MSX2 default palette as power-on contents.
--   Same interface as the ESE "ram" entity (ram.vhd, Copyright (c) 2006
--   Kazuhiro Tsujikawa, ESE Artists' factory, ESE license) that it replaces
--   in vdp_register.vhd.
--
--   On the OCM the IPL ROM writes the palette; here the ROMs are started
--   directly, and C-BIOS does not set the palette (it relies on the VDP's
--   reset palette, as openMSX emulates it). A real MSX2 BIOS rewrites it.
--
--   Palette byte format of the VDP: RB = 0RRR0BBB, G = 00000GGG.
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity vdp_palram is
	generic (
		green_g	: boolean := false		-- false: R/B memory, true: G memory
	);
	port (
		adr		: in  std_logic_vector(7 downto 0);
		clk		: in  std_logic;
		we		: in  std_logic;
		dbo		: in  std_logic_vector(7 downto 0);
		dbi		: out std_logic_vector(7 downto 0)
	);
end entity;

architecture rtl of vdp_palram is

	type ram_t is array (0 to 255) of std_logic_vector(7 downto 0);
	type rgb_t is array (0 to 15, 0 to 2) of integer range 0 to 7;

	-- MSX2 default palette: R, G, B (0-7)
	constant pal_c : rgb_t := (
		(0, 0, 0), (0, 0, 0), (1, 6, 1), (3, 7, 3),
		(1, 1, 7), (2, 3, 7), (5, 1, 1), (2, 6, 7),
		(7, 1, 1), (7, 3, 3), (6, 6, 1), (6, 6, 3),
		(1, 4, 1), (6, 2, 5), (5, 5, 5), (7, 7, 7)
	);

	function init_f return ram_t is
		variable r : ram_t := (others => (others => '0'));
	begin
		for i in 0 to 15 loop
			if green_g then
				r(i) := std_logic_vector(to_unsigned(pal_c(i, 1), 8));
			else
				r(i) := std_logic_vector(to_unsigned(pal_c(i, 0) * 16 + pal_c(i, 2), 8));
			end if;
		end loop;
		return r;
	end function;

	signal blkram	: ram_t := init_f;
	signal iadr		: std_logic_vector(7 downto 0) := (others => '0');

begin

	process (clk)
	begin
		if rising_edge(clk) then
			if we = '1' then
				blkram(to_integer(unsigned(adr))) <= dbo;
			end if;
			iadr <= adr;
		end if;
	end process;

	dbi <= blkram(to_integer(unsigned(iadr)));

end architecture;
