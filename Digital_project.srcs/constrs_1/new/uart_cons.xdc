set_property -dict {PACKAGE_PIN H16 IOSTANDARD LVCMOS33} [get_ports sysclk]
set_property -dict {PACKAGE_PIN D19 IOSTANDARD LVCMOS33} [get_ports {btn[0]}]
set_property -dict {PACKAGE_PIN D20 IOSTANDARD LVCMOS33} [get_ports {btn[1]}]
set_property -dict {PACKAGE_PIN L20 IOSTANDARD LVCMOS33} [get_ports {btn[2]}]
set_property -dict {PACKAGE_PIN L19 IOSTANDARD LVCMOS33} [get_ports {btn[3]}]
set_property -dict {PACKAGE_PIN M20 IOSTANDARD LVCMOS33} [get_ports {sw[0]}]
set_property -dict {PACKAGE_PIN M19 IOSTANDARD LVCMOS33} [get_ports {sw[1]}]
set_property -dict {PACKAGE_PIN R14 IOSTANDARD LVCMOS33} [get_ports {led[0]}]
set_property -dict {PACKAGE_PIN P14 IOSTANDARD LVCMOS33} [get_ports {led[1]}]
set_property -dict {PACKAGE_PIN N16 IOSTANDARD LVCMOS33} [get_ports {led[2]}]
set_property -dict {PACKAGE_PIN M14 IOSTANDARD LVCMOS33} [get_ports {led[3]}]
set_property -dict {PACKAGE_PIN Y18 IOSTANDARD LVCMOS33} [get_ports uart_rx]
set_property -dict {PACKAGE_PIN Y19 IOSTANDARD LVCMOS33} [get_ports uart_tx]
##==============================================================================
## PYNQ-Z2 constraints for top_uart_hamming_alu  (RTL top, real board I/O)
##
## Pin numbers checked against the PYNQ-Z2 base.xdc.
##
## UART goes through a 3.3 V USB-TTL adapter on PMOD JA (the on-board USB-UART
## is wired to the PS, not the PL):
##     JA pin 1  (Y18)  uart_rx   <-  adapter TX
##     JA pin 2  (Y19)  uart_tx   ->  adapter RX
##     JA pin 5 / 11    GND       --  adapter GND
## Do NOT use a 5 V adapter and do NOT connect the adapter's VCC.
##==============================================================================

## 125 MHz system clock
create_clock -period 8.000 -name sys_clk_pin -waveform {0.000 4.000} -add [get_ports sysclk]

## Push buttons   btn0 = reset, btn1 = resync, btn2 = clear sticky flags
## btn[3] is unused by the logic but still a port, so it is pinned too

## Slide switches  sw[1:0] select what the LEDs show

## LEDs

## UART on PMOD JA
## keep RX idling high when no adapter is plugged in
set_property PULLTYPE PULLUP [get_ports uart_rx]

## All of these are slow / asynchronous and go through 2-FF synchronisers.
## The I/O delays only keep check_timing clean (no_input_delay / no_output_delay);
## the false paths below make the actual values irrelevant. min != max avoids XDCH-2.
set_input_delay -clock sys_clk_pin -max 1.000 [get_ports {{btn[*]} {sw[*]} uart_rx}]
set_input_delay -clock sys_clk_pin -min 0.000 [get_ports {{btn[*]} {sw[*]} uart_rx}]
set_output_delay -clock sys_clk_pin -max 1.000 [get_ports {{led[*]} uart_tx}]
set_output_delay -clock sys_clk_pin -min 0.000 [get_ports {{led[*]} uart_tx}]
set_false_path -from [get_ports {{btn[*]} {sw[*]} uart_rx}]
set_false_path -to [get_ports {{led[*]} uart_tx}]


##==============================================================================
## Block-design version (PROJECT_wrapper with VIO driving btn/sw/led).
## To use it instead: set PROJECT_wrapper as top, comment out everything
## above and uncomment the lines below.
##==============================================================================
#set_property -dict { PACKAGE_PIN H16 IOSTANDARD LVCMOS33 } [get_ports { sys_clock }]
#create_clock -add -name sys_clk_pin -period 8.00 -waveform {0 4} [get_ports { sys_clock }]
#set_property -dict { PACKAGE_PIN Y18 IOSTANDARD LVCMOS33 } [get_ports { uart_rx_0 }]
#set_property -dict { PACKAGE_PIN Y19 IOSTANDARD LVCMOS33 } [get_ports { uart_tx_0 }]
#set_property PULLUP true [get_ports { uart_rx_0 }]
#set_false_path -from [get_ports { uart_rx_0 }]
#set_false_path -to   [get_ports { uart_tx_0 }]

set_load 5.000 [all_outputs]
set_property LOAD 5 [get_ports {led[0]}]
set_property LOAD 5 [get_ports {led[1]}]
set_property LOAD 5 [get_ports {led[2]}]
set_property LOAD 5 [get_ports {led[3]}]
set_property LOAD 5 [get_ports uart_tx]
