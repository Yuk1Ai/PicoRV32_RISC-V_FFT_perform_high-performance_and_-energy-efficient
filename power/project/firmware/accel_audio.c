#include "uart.h"
#include "flash.h"
#include "fft.h"

// Define accelerator registers
#define REG_CONFIG_AND_STATUS  (*(volatile uint32_t*)0x03000000)
#define REG_NUMBER_OF_ENTRIES  (*(volatile uint32_t*)0x03000004)
#define REG_NUMBER_OF_BITS     (*(volatile uint32_t*)0x03000008)
#define ACCEL_SRAM_START_ADDR                        0x03000010

// Define accelerator control/status (CSR) bits
#define MASK_CSR_RESET 1 << 0
#define MASK_CSR_ENABLE 1 << 1
#define MASK_CSR_DONE  1 << 2


static int read_dec_entry_from_accelerator_sram(int index) {
	// i * 4 because each entry (signed 32-bit integer) is 4 bytes
	uint32_t sram_address = ACCEL_SRAM_START_ADDR + index*4;

	return (*(volatile int*)(sram_address));
}

static void preload_twiddles(int bits, int sram_word_offset) {
    // Due to the number of values stored at index 0 and the number
    // of chunks stored at index 1, the twiddles start at index 2.
    int flash_offset = 2;

    for (int i = 0; i < 2 * bits; i++) {
        uint32_t sram_address = ACCEL_SRAM_START_ADDR + (sram_word_offset + i) * 4;
        (*(volatile int*)(sram_address)) = read_dec_entry_from_flash(flash_offset + i);
    }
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
    // Initialize accelerator
    REG_CONFIG_AND_STATUS = 0;
    REG_NUMBER_OF_ENTRIES = 0;

    // Reset accelerator (this additional reset is necessary when processing multiple chunks)
    REG_CONFIG_AND_STATUS = REG_CONFIG_AND_STATUS | MASK_CSR_RESET;  // Set reset bit
    REG_CONFIG_AND_STATUS &= ~MASK_CSR_RESET; // Clear reset bit

    int entries_per_chunk = n / chunks;

    // Set number of entries
    REG_NUMBER_OF_ENTRIES = entries_per_chunk;

    // Set number of bits
    REG_NUMBER_OF_BITS = bits;

    int flash_offset = 2 + 2 * bits;
    int twiddle_sram_offset = 2 * entries_per_chunk;

    // Preload twiddles into accelerator SRAM once before the FFT starts.
    // The per-chunk reset only re-arms the FFT FSM and does not require reloading SRAM contents.
    preload_twiddles(bits, twiddle_sram_offset);

    for (int chunk = 0; chunk < chunks; chunk++) {
        // Re-arm the accelerator state machine and clear stale DONE before each chunk.
        // Twiddles were preloaded before the FFT starts and are expected to remain in SRAM.
        REG_CONFIG_AND_STATUS |= MASK_CSR_RESET;
        REG_CONFIG_AND_STATUS &= ~MASK_CSR_RESET;

        // Align the input/output buffer with the current RTL, which reads FFT samples from MEM[0].
        preload_input_chunk(entries_per_chunk, bits, flash_offset);

        // Start accelerator after all data is in place.
        REG_CONFIG_AND_STATUS |= MASK_CSR_ENABLE;

        // Wait for accelerator to finish. During this waiting period, we avoid flash/SRAM bus transfers.
        while (!(REG_CONFIG_AND_STATUS & MASK_CSR_DONE));

        // Disable accelerator once the operation is complete.
        REG_CONFIG_AND_STATUS &= ~MASK_CSR_ENABLE;

        flash_offset += entries_per_chunk;

        int sram_offset = 0;

        for (int i = 0; i < entries_per_chunk; i++) {
            int real = read_dec_entry_from_accelerator_sram(sram_offset + 2 * i);
            int imag = read_dec_entry_from_accelerator_sram(sram_offset + 2 * i + 1);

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

