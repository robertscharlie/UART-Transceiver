RTL = rtl/baud_gen.v rtl/uart_tx.v rtl/uart_rx.v
TB  = tb/uart_tb.v
OUT = sim/uart_tb.vvp
VCD = uart_tb.vcd

.PHONY: sim run wave clean

sim: $(OUT)

$(OUT): $(RTL) $(TB)
	mkdir -p sim
	iverilog -g2005 -Wall -o $(OUT) $(RTL) $(TB)

run: sim
	vvp $(OUT)

wave: run
	gtkwave $(VCD) &

clean:
	rm -f $(OUT) $(VCD)
