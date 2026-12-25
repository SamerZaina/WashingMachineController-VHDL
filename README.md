# 🧺 Washing Machine Controller (VHDL)

![Original block diagram](Images/FullView.png)

*The diagram above shows the first version of the design.*

A washing machine controller written as an explicit finite state machine, with a multiplexed seven segment display.

## States

`S_IDLE` → `S_WASH` → `S_RINSE` → `S_SPIN` → `S_DONE` → `S_IDLE`

* `start = 1` runs the selected program, `start = 0` pauses it.
* After a program ends, lower `start` to return to idle.
* `reset = 1` returns to idle from any state.
* A program with no wash phase (drain) starts at rinse.

## Programs

Durations are in time units (1 second by default).

| Program | `userProg` | Wash | Rinse | Spin |
| --- | --- | --- | --- | --- |
| cotton | `10000` | 4 | 2 | 5 |
| rapid | `01000` | 2 | 1 | 3 |
| slow | `00100` | 1 | 1 | 2 |
| drain | `00010` | 0 | 2 | 2 |
| white | `00001` | 3 | 1 | 4 |

## Outputs

* `state`: `00` wash, `10` rinse, `01` spin, `11` idle or done
* `sevseg_data`: segments of the current character
* `sevseg_driver`: enables one digit at a time

## Settings

| Generic | Default | Meaning |
| --- | --- | --- |
| `UNIT_CYCLES` | 50000000 | clock cycles per time unit (1 s at 50 MHz) |
| `SCAN_CYCLES` | 50000 | clock cycles per digit (1 ms at 50 MHz) |
| `DIGIT_ACTIVE` | `'0'` | level that enables a digit, depends on the board |

## Files

* `WashingMachineController.vhd`: controller, one process per task
* `seven_seg_decoder.vhd`: character code to segments
* `WashingMachineController_tb.vhd`, `seven_seg_decoder_tb.vhd`: testbenches

## Simulate with GHDL

```bash
ghdl -a --std=08 seven_seg_decoder.vhd WashingMachineController.vhd WashingMachineController_tb.vhd
ghdl -e --std=08 WashingMachineController_tb
ghdl -r --std=08 WashingMachineController_tb
```

## Status

Tested in simulation only. It has not been compiled with Quartus or run on a board, and no pins are assigned yet.

## Author

**Eng. Samer Alaa Abu Zaina**
