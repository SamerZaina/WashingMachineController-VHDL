library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity WashingMachineController_tb is
end entity;

architecture sim of WashingMachineController_tb is
    constant PERIOD : time := 20 ns;
    constant UNIT   : positive := 100;
    signal clk      : std_logic := '0';
    signal reset    : std_logic := '1';
    signal start    : std_logic := '0';
    signal prog     : std_logic_vector(4 downto 0) := "00000";
    signal seg      : std_logic_vector(6 downto 0);
    signal drv      : std_logic_vector(7 downto 0);
    signal state    : std_logic_vector(1 downto 0);
    signal finished : boolean := false;
begin
    clk <= not clk after PERIOD / 2 when not finished;

    dut : entity work.WashingMachineController
        generic map (UNIT_CYCLES => UNIT, SCAN_CYCLES => 2)
        port map (clk, reset, start, prog, seg, drv, state);

    stimulus : process
        type seg_array is array (natural range <>) of std_logic_vector(6 downto 0);
        type units_t is array (0 to 4) of natural;

        procedure cycles(n : natural) is
        begin
            for i in 1 to n loop wait until rising_edge(clk); end loop;
            wait for 1 ns;
        end procedure;

        -- Expect a phase code to last exactly n time units
        procedure phase(code : std_logic_vector(1 downto 0); n : natural; name : string) is
            variable count : natural := 0;
        begin
            assert state = code report name & ": wrong phase " & to_string(state) severity failure;
            while state = code loop cycles(1); count := count + 1; end loop;
            assert count = n * UNIT report name & ": lasted " & integer'image(count) severity failure;
        end procedure;

        procedure run(p : std_logic_vector(4 downto 0); w, r, s : natural; name : string) is
        begin
            prog <= p; cycles(4);
            start <= '1'; cycles(3);
            if w > 0 then phase("00", w, name & " wash"); end if;
            if r > 0 then phase("10", r, name & " rinse"); end if;
            phase("01", s, name & " spin");
            assert state = "11" report name & ": not done" severity failure;
            cycles(3 * UNIT);
            assert state = "11" report name & ": restarted by itself" severity failure;
            start <= '0'; cycles(4);
        end procedure;

        -- Read the word off the multiplexed display (leftmost digit first)
        procedure display(expected : seg_array; name : string) is
        begin
            for i in expected'range loop
                for t in 0 to 40 loop
                    exit when drv(7 - i) = '0';
                    cycles(1);
                end loop;
                assert drv(7 - i) = '0' and seg = expected(i)
                    report name & ": wrong character " & integer'image(i) severity failure;
            end loop;
        end procedure;

        -- Expected segments, written independently of the decoder
        function glyph(c : character) return std_logic_vector is
        begin
            case c is
                when 'A' => return "1110111";
                when 'C' => return "1001110";
                when 'D' => return "0111101";
                when 'E' => return "1001111";
                when 'H' => return "0110111";
                when 'I' => return "0000110";
                when 'L' => return "0001110";
                when 'N' => return "1010101";
                when 'O' => return "0011101";
                when 'P' => return "1100111";
                when 'R' => return "0000101";
                when 'S' => return "1011011";
                when 'T' => return "0001111";
                when 'W' => return "0101010";
                when others => return "0000000";
            end case;
        end function;

        procedure shows(word : string) is
            variable expected : seg_array(0 to word'length - 1);
        begin
            for i in expected'range loop expected(i) := glyph(word(word'low + i)); end loop;
            display(expected, word);
        end procedure;
    begin
        cycles(3); reset <= '0'; cycles(3);
        assert state = "11" report "not idle after reset" severity failure;
        -- I D L E
        display((0 => "0000110", 1 => "0111101", 2 => "0001110", 3 => "1001111"), "IDLE");

        prog <= "10000"; cycles(5);
        -- C O T T O N
        display(("1001110", "0011101", "0001111", "0001111", "0011101", "1010101"), "COTTON");

        run("10000", 4, 2, 5, "cotton");
        run("01000", 2, 1, 3, "rapid");
        run("00100", 1, 1, 2, "slow");
        run("00010", 0, 2, 2, "drain");
        run("00001", 3, 1, 4, "white");
        run("10000", 4, 2, 5, "cotton again");

        -- reset in the middle of a cycle returns to idle
        prog <= "10000"; cycles(4); start <= '1'; cycles(150);
        reset <= '1'; cycles(2);
        assert state = "11" report "reset did not stop the cycle" severity failure;
        start <= '0'; cycles(3); reset <= '0'; cycles(3);

        -- pause freezes the timer
        start <= '1'; cycles(3 + 50);
        start <= '0'; cycles(1000);
        assert state = "00" report "pause lost the phase" severity failure;
        start <= '1'; cycles(4 * UNIT - 50 + 10);
        assert state = "10" report "resume timing is wrong" severity failure;

        -- two switches at once do not start a cycle
        reset <= '1'; start <= '0'; cycles(3); reset <= '0';
        prog <= "11000"; cycles(4); start <= '1'; cycles(10);
        assert state = "11" report "invalid program started" severity failure;

        -- every word on the display, checked while the cycle is paused
        start <= '0'; reset <= '1'; cycles(3); reset <= '0';
        prog <= "00001"; cycles(5); shows("WHITE");
        prog <= "00010"; cycles(5); shows("DRAIN");
        prog <= "00100"; cycles(5); shows("SLOW");
        prog <= "01000"; cycles(5); shows("RAPID");
        prog <= "10000"; cycles(5); shows("COTTON");
        start <= '1'; cycles(10); start <= '0'; cycles(4); shows("WASH");
        start <= '1'; while state = "00" loop cycles(1); end loop;
        start <= '0'; cycles(4); shows("RINSE");
        start <= '1'; while state = "10" loop cycles(1); end loop;
        start <= '0'; cycles(4); shows("SPIN");
        start <= '1'; while state = "01" loop cycles(1); end loop;
        shows("DONE");

        report "ALL TESTS PASSED";
        finished <= true;
        wait;
    end process;
end architecture;
