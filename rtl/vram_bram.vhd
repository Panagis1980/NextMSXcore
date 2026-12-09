-------------------------------------------------------------------------------
--
-- 128K VRAM for the ESE/OCM V9958 in FPGA block RAM (64K x 16, byte writes)
--
-- The OCM VDP was designed for an SDRAM controller that gives the VDP one
-- access slot per dot (4 clocks of 21.48 MHz):
--
--   DOTSTATE  : 00  01  11  10  00 ...
--   DHCLK     :  1   0   1   0   1
--   DLCLK     :  1   1   0   0   1
--
--   * the VDP sets address / write data / WE at the end of DOTSTATE 10, so they
--     are stable during DOTSTATE 00 (DHCLK = DLCLK = 1)
--   * the OCM controller samples them in that state and latches the 16-bit read
--     word during DOTSTATE 01; it then stays stable until the next slot
--   * the VDP latches the read data at the end of DOTSTATE 01
--
-- Here the block RAM is enabled only in DOTSTATE 00: the clock edge that ends
-- it performs the write and loads the output register, which then holds the
-- word for the next 4 clocks. Same behaviour as the original SDRAM path.
--
-- Address bit 16 selects the byte lane for writes (0 = low, 1 = high), as in
-- the OCM SDRAM controller (Ldq/Udq); reads always return the full word.
--
-- Each lane is built from two 32K x 8 banks (address bit 15 selects one), so
-- every bit maps onto one RAMB36 (32K x 1) without BRAM cascading, which the
-- open-source place & route (nextpnr-xilinx) cannot always place.
--
-------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- 32K x 8 bank, read and written only when en_i = '1'
entity vram_bank is
	port (
		clock_i		: in  std_logic;
		en_i		: in  std_logic;
		we_i		: in  std_logic;
		addr_i		: in  std_logic_vector(14 downto 0);
		data_i		: in  std_logic_vector( 7 downto 0);
		data_o		: out std_logic_vector( 7 downto 0)
	);
end entity;

architecture rtl of vram_bank is

	type ram_t is array (0 to 32767) of std_logic_vector(7 downto 0);
	signal ram_s		: ram_t	:= (others => (others => '0'));
	attribute ram_style : string;
	attribute ram_style of ram_s : signal is "block";

	signal q_s			: std_logic_vector(7 downto 0)	:= (others => '0');

begin

	process (clock_i)
		variable a_v : integer range 0 to 32767;
	begin
		if rising_edge(clock_i) then
			if en_i = '1' then
				a_v := to_integer(unsigned(addr_i));
				if we_i = '1' then
					ram_s(a_v) <= data_i;
				end if;
				q_s <= ram_s(a_v);
			end if;
		end if;
	end process;

	data_o <= q_s;

end architecture;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity vram_bram is
	port (
		clock_i		: in  std_logic;						-- 21.48 MHz (VDP clock)
		dhclk_i		: in  std_logic;
		dlclk_i		: in  std_logic;
		addr_i		: in  std_logic_vector(16 downto 0);
		we_n_i		: in  std_logic;
		data_i		: in  std_logic_vector( 7 downto 0);
		data_o		: out std_logic_vector(15 downto 0)
	);
end entity;

architecture rtl of vram_bram is

	signal slot_s		: std_logic;
	signal we_s			: std_logic_vector(3 downto 0);		-- lo0, lo1, hi0, hi1
	type q_t is array (0 to 3) of std_logic_vector(7 downto 0);
	signal q_s			: q_t;
	signal a15_q		: std_logic := '0';

begin

	slot_s	<= dhclk_i and dlclk_i;

	we_s(0)	<= '1' when we_n_i = '0' and addr_i(16) = '0' and addr_i(15) = '0' else '0';
	we_s(1)	<= '1' when we_n_i = '0' and addr_i(16) = '0' and addr_i(15) = '1' else '0';
	we_s(2)	<= '1' when we_n_i = '0' and addr_i(16) = '1' and addr_i(15) = '0' else '0';
	we_s(3)	<= '1' when we_n_i = '0' and addr_i(16) = '1' and addr_i(15) = '1' else '0';

	banks: for i in 0 to 3 generate
		bank: entity work.vram_bank
		port map (
			clock_i	=> clock_i,
			en_i	=> slot_s,
			we_i	=> we_s(i),
			addr_i	=> addr_i(14 downto 0),
			data_i	=> data_i,
			data_o	=> q_s(i)
		);
	end generate;

	-- bank select, registered together with the bank outputs
	process (clock_i)
	begin
		if rising_edge(clock_i) then
			if slot_s = '1' then
				a15_q <= addr_i(15);
			end if;
		end if;
	end process;

	data_o(7 downto 0)	<= q_s(1) when a15_q = '1' else q_s(0);
	data_o(15 downto 8)	<= q_s(3) when a15_q = '1' else q_s(2);

end architecture;
