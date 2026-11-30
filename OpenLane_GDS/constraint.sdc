create_clock -name clk -period 20.0
set all_inputs [all_inputs]
set_input_delay 4.0 -clock clk $all_inputs
set_output_delay 4.0 -clock clk [all_outputs]
