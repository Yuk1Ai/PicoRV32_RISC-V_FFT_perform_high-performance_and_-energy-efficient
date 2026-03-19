# ET4351-Group3-Project
## Speed Accelerator
### Changelogs
#### FFT Accelerator (`accelerator_fft.v`)
- Replaced **iterative twiddle generation** with **pre-stored twiddle values (ROM lookup)**.
- Removed twiddle-related FSM states:
  - `READ_W_M_RE`
  - `READ_W_M_IM`
- Removed runtime twiddle registers and logic:
  - `w_re`, `w_im`
  - `w_m_re`, `w_m_im`
  - `w_re_comb`, `w_im_comb`
- Twiddle factors are now selected directly using `(stage, k)` and applied in `BUTTERFLY_COMPUTE`.
- Simplified memory usage:
  - FFT data starts at address `0`
  - No twiddle storage in accelerator SRAM
- Reduced FSM complexity → fewer cycles per butterfly (per chunk 732 → 722 cycles)
- 61us to 60.1us (What a waste of time working on this ong 🥀)

---

#### Software Changes (`accel_audio.c`)
- Removed **twiddle writes to accelerator SRAM**
- Flash layout unchanged, but:
  - still skips `2 * bits` twiddle entries in flash
- Updated SRAM addressing:
  - input data now written starting at offset `0`
  - output data read starting at offset `0`
- Cleaner data flow (no separation between twiddles and data in SRAM)

---

### To-Do
## To-Do
- [x] Add twiddle ROM
- [x] Remove twiddle memory access
- [ ] Optimize pipeline
- [ ] Increase clock frequency
