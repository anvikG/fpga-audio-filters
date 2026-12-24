# Real-time audio filtering on an FPGA

Plays an 8 kHz clip from block RAM, filters it live, and sends it to an audio jack and a small TFT waveform display. Two switches choose bypass, low-pass, high-pass or band-pass. Target: Xilinx Spartan-7 (XC7S15) at 100 MHz.

```
audio ROM -> low-pass / high-pass / band-pass FIR -> mode switch -> sigma-delta DAC -> audio jack
                                                                 -> ST7735 waveform display
```

## Design

- **31-tap FIR filters with one multiplier each.** At 8 kHz there are 12,500 clocks per sample and a filter needs only 31, so each one is time-shared on a single DSP slice.
- **16-bit fixed point (Q1.15)** with a 40-bit accumulator and saturation, so loud input clips instead of wrapping.
- **Sigma-delta DAC** turns one output pin into an analog signal, using the board's RC filter.
- **No frame buffer.** The display would need 40 KB, but the chip has about 45 KB of block RAM and the clip uses 32 KB. The design stores 160 seven-bit samples (140 bytes) and computes each pixel as it is sent.

## Results

| Filter | Pass-band tone | Stop-band tone |
|---|---|---|
| Low-pass (800 Hz) | 300 Hz: 0.0 dB | 2.5 kHz: -72.7 dB |
| High-pass (1500 Hz) | 2.5 kHz: 0.0 dB | 300 Hz: -54.3 dB |

- Low-pass and high-pass outputs match an integer NumPy model exactly over 800 samples.
- The system test decodes the display's SPI traffic and checks the start-up sequence and the waveform in all four modes.

Reproduce these with Icarus Verilog, Python 3, NumPy and SciPy:

```
make test      # all tests; the system test takes a few minutes
make fir       # filters only, a few seconds
make coeffs    # regenerate the filter coefficients
```

## Files

| Path | Contents |
|---|---|
| `rtl/audio_top.v` | Top level |
| `rtl/fir_serial.v` | Time-shared FIR filter |
| `rtl/audio_player.v` | Sample timer and audio ROM |
| `rtl/sd_dac.v` | Sigma-delta DAC |
| `rtl/st7735_wave.v` | Waveform display driver |
| `scripts/gen_fir.py` | Filter design and quantisation |
| `scripts/check_fir.py` | NumPy comparison |

The demo clip holds two tones, 300 Hz and 2.5 kHz, so switching filters makes one of them disappear. For hardware, add a constraints file for your board.
