# LiDAR, Arty FPGA, and Arduino Mega wiring

## Power

| # | From | To | Purpose |
| --- | --- | --- | --- |
| 1 | 12 V supply (2.1 mm, center-positive) | Arty J13 barrel jack | Powers the Arty and LiDAR |
| 2 | LiDAR red wire (VCC) | Arty J7 power header, `5V0` | LiDAR 5 V supply |
| 3 | LiDAR black wire (GND) | Arty J7 power header, `GND` | LiDAR ground |

## LiDAR ↔ FPGA UART

| # | Signal | LiDAR wire | Arty FPGA pin |
| --- | --- | --- | --- |
| 4 | Scan data to FPGA | Yellow (LiDAR TX) | JA pin 2 (`B11`) |
| 5 | Commands to LiDAR, including scan start | Green (LiDAR RX) | JA pin 1 (`G13`) |

## Level shifter power and ground

| # | Board pin | Level shifter pin | Purpose |
| --- | --- | --- | --- |
| 6 | Arty JA pin 6 (3.3 V) | `LV` | Low-side voltage reference |
| 7 | Arty JA pin 5 (GND) | Low-side `GND` | Arty ground |
| 8 | Arduino Mega `5V` | `HV` | High-side voltage reference |
| 9 | Arduino Mega `GND` | High-side `GND` | Common ground for the Mega, Arty, and LiDAR |

## FPGA → Arduino Mega UART

| # | From | To | Purpose |
| --- | --- | --- | --- |
| 10 | Arty JA pin 3 (`A11`) | Level shifter low-side channel 1 (Adafruit `A1`) | FPGA TX at 3.3 V |
| 11 | Level shifter `HV1` (Adafruit `B1`) | Arduino Mega pin 19 (`RX1`) | Data into the Mega's `Serial1` |
