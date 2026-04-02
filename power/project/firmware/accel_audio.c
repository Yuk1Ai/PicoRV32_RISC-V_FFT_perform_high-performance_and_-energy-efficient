#include "uart.h"
#include "flash.h"
#include "fft.h"

// Define accelerator registers
#define REG_CONFIG_AND_STATUS  (*(volatile uint32_t*)0x03000000)
#define REG_NUMBER_OF_ENTRIES  (*(volatile uint32_t*)0x03000004)
#define REG_FFT_STAGES         (*(volatile uint32_t*)0x03000008)
#define ACCEL_SRAM_START_ADDR  0x03000010

// Flash layout:
//   index 0 = total sample count (N = MAX_N_PER_FFT * chunks)
//   index 1 = number of chunks
//   index 2..11 = precomputed twiddle values written by the host
//   index 12..   = input samples
#define FLASH_TWIDDLE_WORDS    10
#define FLASH_DATA_START_INDEX (2 + FLASH_TWIDDLE_WORDS)

// Define accelerator control/status (CSR) bits
#define MASK_CSR_RESET 1 << 0
#define MASK_CSR_ENABLE 1 << 1
#define MASK_CSR_DONE  1 << 2


static int read_dec_entry_from_accelerator_sram(int index) {
	// i * 4 because each entry (signed 32-bit integer) is 4 bytes
	uint32_t sram_address = ACCEL_SRAM_START_ADDR + index*4;

	return (*(volatile int*)(sram_address));
}

static void preload_input_chunk(int entries_per_chunk, int bits, int flash_offset) {
    for (int i = 0; i < entries_per_chunk; i++) {
        uint32_t sram_address = ACCEL_SRAM_START_ADDR + (2 * i) * 4;

        int bit_reverse_i = bit_reverse(i, bits);
        (*(volatile int*)(sram_address)) = read_dec_entry_from_flash(flash_offset + bit_reverse_i);

        sram_address += 4;
        (*(volatile int*)(sram_address)) = 0;
    }
}

static void accelerated_fft(int n, int chunks, int bits) {
    // Initialize accelerator registers
    REG_CONFIG_AND_STATUS = 0;
    REG_NUMBER_OF_ENTRIES = 0;
    REG_FFT_STAGES = 0;

    // Reset accelerator before use
    REG_CONFIG_AND_STATUS |= MASK_CSR_RESET;
    REG_CONFIG_AND_STATUS &= ~MASK_CSR_RESET;

    int entries_per_chunk = n / chunks;

    // Set number of entries and FFT stages for the chunk
    REG_NUMBER_OF_ENTRIES = entries_per_chunk;
    REG_FFT_STAGES = bits;

    // Skip the precomputed twiddle block in flash: hardware uses ROM twiddles.
    int flash_offset = FLASH_DATA_START_INDEX;

    for (int chunk = 0; chunk < chunks; chunk++) {
        // Re-arm the accelerator state machine for each chunk.
        REG_CONFIG_AND_STATUS |= MASK_CSR_RESET;
        REG_CONFIG_AND_STATUS &= ~MASK_CSR_RESET;

        preload_input_chunk(entries_per_chunk, bits, flash_offset);

        // Start accelerator
        REG_CONFIG_AND_STATUS |= MASK_CSR_ENABLE;

        // Wait for accelerator to finish
        while (!(REG_CONFIG_AND_STATUS & MASK_CSR_DONE));

        // Disable accelerator
        REG_CONFIG_AND_STATUS &= ~MASK_CSR_ENABLE;

        flash_offset += entries_per_chunk;

        for (int i = 0; i < entries_per_chunk; i++) {
            int real = read_dec_entry_from_accelerator_sram(2 * i);
            int imag = read_dec_entry_from_accelerator_sram(2 * i + 1);

            print_str("  ");
            print_dec(real);
            print_str(" + ");
            print_dec(imag);
            print_str("j,\n");
        }
    }
}

static void init_picosoc() {
	#define SRAM_ADDR_HEAD 0x00000000
	#define SRAM_ADDR_END  0x000003FF

    // Initialize SRAM (Otherwise the post-synthesis/layout simulation will fail, finished within 17192 cycles)
    volatile uint32_t* sram_addr = 0x00000000;
    for (sram_addr = 0; sram_addr <= (volatile uint32_t*) SRAM_ADDR_END; sram_addr += 4) {
        *sram_addr = 0;
    }

    // Initialize UART
    init_uart();
}

void main(void)
{
	// Initialize PicoSoC
	init_picosoc();

    int n = read_dec_entry_from_flash(0);
	int chunks = read_dec_entry_from_flash(1);
    int bits = flog2(n / chunks);

	print_str("\nFrequency domain output: \n[\n");

	// We do not need to pass the array and its size to the accelerated_fft function
	// as this information is read from the flash memory by the function itself
	accelerated_fft(n, chunks, bits);

	print_str("]\n");

    // End of Program
    print_char(-1);
}

/*
 * Define the entry point of the program.
 */
__attribute__((section(".text.start")))
void _start(void)
{
	main();
}