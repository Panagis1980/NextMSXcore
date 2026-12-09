--
-- 256 x 8 RAM for the V9958 (graphic 4-7 FIFO, sprite line buffers).
-- Replaces ext/fblabs/V9958/ram.vhd for the open-source flow.
--
-- The original reads through a registered address (dbi <= blkram(iadr)).
-- Yosys maps that to RAM256X1S LUT RAM plus its own read-port logic, and the
-- result did not match the RTL: in gate-level simulation and on the Next only
-- about one byte in four of the bitmap FIFO came out, giving black vertical
-- stripes in SCREEN 5-8, and sprites were garbled. This is the same behaviour
-- written as a plain synchronous write-first RAM: after a clock with we = '1'
-- dbi shows the byte just written, otherwise the byte at the clocked address.
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity ram is
	port (
		adr		: in  std_logic_vector(7 downto 0);
		clk		: in  std_logic;
		we		: in  std_logic;
		dbo		: in  std_logic_vector(7 downto 0);
		dbi		: out std_logic_vector(7 downto 0)
	);
end ram;

architecture rtl of ram is
	type typram is array (0 to 255) of std_logic_vector(7 downto 0);
	signal blkram	: typram := (others => (others => '0'));
	signal q		: std_logic_vector(7 downto 0) := (others => '0');
begin
	process (clk)
	begin
		if rising_edge(clk) then
			if we = '1' then
				blkram(to_integer(unsigned(adr))) <= dbo;
				q <= dbo;
			else
				q <= blkram(to_integer(unsigned(adr)));
			end if;
		end if;
	end process;
	dbi <= q;
end rtl;
