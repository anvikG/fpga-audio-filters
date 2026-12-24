# Needs Icarus Verilog, Python 3, NumPy and SciPy.
test: fir top

coeffs:
	python3 scripts/gen_fir.py

fir:
	iverilog -g2005-sv -o build_fir tb/tb_fir.v rtl/fir_serial.v
	vvp build_fir
	python3 scripts/check_fir.py

top:
	iverilog -g2005-sv -o build_top tb/tb_audio_top.v rtl/*.v
	vvp build_top

clean:
	rm -f build_* tb/fir_out.txt

.PHONY: test coeffs fir top clean
