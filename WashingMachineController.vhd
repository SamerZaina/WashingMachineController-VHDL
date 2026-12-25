library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity WashingMachineController is
    generic (
        UNIT_CYCLES  : positive  := 50_000_000;  -- clock cycles per time unit (1 s)
        SCAN_CYCLES  : positive  := 50_000;      -- clock cycles per digit (1 ms)
        DIGIT_ACTIVE : std_logic := '0'          -- level that enables a digit (board dependent)
    );
    port (
        clk           : in  std_logic;
        reset         : in  std_logic;                     -- synchronous, active high
        start         : in  std_logic;                     -- 1 = run, 0 = pause
        userProg      : in  std_logic_vector(4 downto 0);  -- one-hot
        sevseg_data   : out std_logic_vector(6 downto 0);
        sevseg_driver : out std_logic_vector(7 downto 0);
        state         : out std_logic_vector(1 downto 0)   -- 00 wash, 01 spin, 10 rinse, 11 idle/done
    );
end entity WashingMachineController;

architecture rtl of WashingMachineController is
    -- Character codes understood by seven_seg_decoder (only the letters used here)
    function letter_code(c : character) return natural is
    begin
        case c is
            when 'A' => return 10;
            when 'C' => return 12;
            when 'D' => return 13;
            when 'E' => return 14;
            when 'H' => return 17;
            when 'I' => return 18;
            when 'L' => return 21;
            when 'N' => return 23;
            when 'O' => return 24;
            when 'P' => return 25;
            when 'R' => return 27;
            when 'S' => return 28;
            when 'T' => return 29;
            when 'W' => return 32;
            when others => return 0;
        end case;
    end function;

    type state_t is (S_IDLE, S_WASH, S_RINSE, S_SPIN, S_DONE);
    signal current_state, next_state : state_t := S_IDLE;

    type program_t is record
        wash, rinse, spin : natural range 0 to 15;
    end record;
    type program_table_t is array (0 to 4) of program_t;
    -- index = bit number in userProg: white, drain, slow, rapid, cotton
    constant PROGRAMS : program_table_t := (
        (wash => 3, rinse => 1, spin => 4),
        (wash => 0, rinse => 2, spin => 2),
        (wash => 1, rinse => 1, spin => 2),
        (wash => 2, rinse => 1, spin => 3),
        (wash => 4, rinse => 2, spin => 5));

    signal start_meta, start_sync : std_logic := '0';
    signal prog_meta, prog_sync   : std_logic_vector(4 downto 0) := (others => '0');

    signal selected   : natural range 0 to 4 := 0;
    signal prog_valid : std_logic;
    signal program    : natural range 0 to 4 := 0;     -- latched when a cycle starts

    signal unit_count : natural range 0 to UNIT_CYCLES - 1 := 0;
    signal unit_tick  : std_logic;
    signal elapsed    : natural range 0 to 15 := 0;
    signal duration   : natural range 0 to 15;
    signal phase_done : std_logic;

    signal scan_count : natural range 0 to SCAN_CYCLES - 1 := 0;
    signal digit      : natural range 0 to 7 := 0;
    signal char_code  : std_logic_vector(7 downto 0);
    signal digit_used : std_logic;
begin

    -- 1) Bring the asynchronous switches into the clock domain
    sync_inputs : process (clk)
    begin
        if rising_edge(clk) then
            start_meta <= start;
            start_sync <= start_meta;
            prog_meta  <= userProg;
            prog_sync  <= prog_meta;
        end if;
    end process;

    -- 2) Accept exactly one program switch
    decode_program : process (prog_sync)
    begin
        prog_valid <= '1';
        case prog_sync is
            when "00001" => selected <= 0;
            when "00010" => selected <= 1;
            when "00100" => selected <= 2;
            when "01000" => selected <= 3;
            when "10000" => selected <= 4;
            when others  => selected <= 0; prog_valid <= '0';
        end case;
    end process;

    -- 3) Time base: a one-cycle enable pulse instead of a divided clock
    time_base : process (clk)
    begin
        if rising_edge(clk) then
            if reset = '1' or current_state = S_IDLE or current_state = S_DONE then
                unit_count <= 0;
            elsif start_sync = '1' then
                if unit_count = UNIT_CYCLES - 1 then
                    unit_count <= 0;
                else
                    unit_count <= unit_count + 1;
                end if;
            end if;
        end if;
    end process;

    unit_tick  <= '1' when start_sync = '1' and unit_count = UNIT_CYCLES - 1 else '0';
    phase_done <= '1' when unit_tick = '1' and elapsed + 1 >= duration else '0';

    -- 4) Time spent in the current phase
    phase_timer : process (clk)
    begin
        if rising_edge(clk) then
            if reset = '1' or current_state /= next_state then
                elapsed <= 0;
            elsif unit_tick = '1' and elapsed < 15 then
                elapsed <= elapsed + 1;
            end if;
        end if;
    end process;

    phase_length : process (current_state, program)
    begin
        case current_state is
            when S_WASH  => duration <= PROGRAMS(program).wash;
            when S_RINSE => duration <= PROGRAMS(program).rinse;
            when S_SPIN  => duration <= PROGRAMS(program).spin;
            when others  => duration <= 0;
        end case;
    end process;

    -- 5) FSM: state register
    state_register : process (clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                current_state <= S_IDLE;
            else
                current_state <= next_state;
                if current_state = S_IDLE then
                    program <= selected;
                end if;
            end if;
        end if;
    end process;

    -- 6) FSM: next-state logic
    next_state_logic : process (current_state, start_sync, prog_valid, selected, phase_done)
    begin
        next_state <= current_state;
        case current_state is
            when S_IDLE =>
                if start_sync = '1' and prog_valid = '1' then
                    if PROGRAMS(selected).wash > 0 then
                        next_state <= S_WASH;
                    else
                        next_state <= S_RINSE;
                    end if;
                end if;
            when S_WASH  => if phase_done = '1' then next_state <= S_RINSE; end if;
            when S_RINSE => if phase_done = '1' then next_state <= S_SPIN; end if;
            when S_SPIN  => if phase_done = '1' then next_state <= S_DONE; end if;
            when S_DONE  => if start_sync = '0' then next_state <= S_IDLE; end if;
        end case;
    end process;

    -- 7) FSM: Moore outputs
    state_output : process (current_state)
    begin
        case current_state is
            when S_WASH         => state <= "00";
            when S_SPIN         => state <= "01";
            when S_RINSE        => state <= "10";
            when S_IDLE | S_DONE => state <= "11";
        end case;
    end process;

    -- 8) Display: show one digit at a time, fast enough to look steady
    scan : process (clk)
    begin
        if rising_edge(clk) then
            if scan_count = SCAN_CYCLES - 1 then
                scan_count <= 0;
                if digit = 7 then digit <= 0; else digit <= digit + 1; end if;
            else
                scan_count <= scan_count + 1;
            end if;
        end if;
    end process;

    -- 9) Word selection: program name while waiting, phase name while running
    select_char : process (current_state, prog_valid, selected, digit)
        variable word : string(1 to 8);
    begin
        case current_state is
            when S_WASH  => word := "WASH    ";
            when S_RINSE => word := "RINSE   ";
            when S_SPIN  => word := "SPIN    ";
            when S_DONE  => word := "DONE    ";
            when S_IDLE  =>
                if prog_valid = '0' then
                    word := "IDLE    ";
                else
                    case selected is
                        when 0 => word := "WHITE   ";
                        when 1 => word := "DRAIN   ";
                        when 2 => word := "SLOW    ";
                        when 3 => word := "RAPID   ";
                        when 4 => word := "COTTON  ";
                    end case;
                end if;
        end case;

        if word(digit + 1) = ' ' then
            char_code  <= (others => '0');
            digit_used <= '0';
        else
            char_code  <= std_logic_vector(to_unsigned(letter_code(word(digit + 1)), 8));
            digit_used <= '1';
        end if;
    end process;

    -- digit 7 is the leftmost one
    drive_digits : process (digit, digit_used)
    begin
        sevseg_driver <= (others => not DIGIT_ACTIVE);
        if digit_used = '1' then
            sevseg_driver(7 - digit) <= DIGIT_ACTIVE;
        end if;
    end process;

    decoder : entity work.seven_seg_decoder
        port map (binary_in => char_code, seg_out => sevseg_data);

end architecture rtl;
