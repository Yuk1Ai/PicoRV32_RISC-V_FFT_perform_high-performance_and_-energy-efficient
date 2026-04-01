
/*##########################################################################
###
### Dummy accelerator module
###    
###     This is an accelerator module that implement the iterative (in-place) Cooley-Tukey FFT algorithm using a Moore FSM.
###
###     TU Delft ET4351
###     April 2023, C.Gao, C. Frenkel: 
###                - Baseline project for count from zero to the value of the input data.
###                - It is used to demonstrate the use of the accelerator interface.
###     April 2024, N.Chauvaux: 
###                - Sorting accelerator + memory interface
###     December 2024, Ang Li, Yizhuo Wu: 
###                - Pathfinding accelerator
###     January 2026, N.Chauvaux and Douwe den Blanken:
###                - FFT accelerator
###
##########################################################################*/

/* Accelerator Memory Map
    // CONFIGURATION FILE
	iomem_accel[0] | 0x0300_0000: 32-bit Config & Status Register (CSR)
        --Bit [31:3] <xxxxxx>  : Undefined. You can use these bits for your own purposes.
        --Bit 2      <Status>  : Done Flag (FFT finished)           | 0 = Not finished, 1 = Finished
        --Bit 1      <Config>  : Enable Accelerator (Active High)   | 0 = Disable, 1 = Enable
        --Bit 0      <Config>  : Reset Accelerator  (Active High)   | 0 = Assert,  1 = Release
    iomem_accel[1] | 0x300_0004: 32-bit Number data
    iomem_accel[2] | 0x300_0008: 32-bit General Purpose Input/Output (GPIO)
    iomem_accel[3] | 0x300_000C: 32-bit General Purpose Input/Output (GPIO)

    // MEMORY FILE
    MEM[0] | 0x0300_0010: 32-bit word
    MEM[1] | 0x0300_0014: 32-bit word
    ...
    ...
    ...
    ...
    MEM[31] | 0x0300_08C: 32-bit word
*/

module accelerator (
    input  wire        clk,
    input  wire        resetn,
    input  wire        iomem_valid,
    output wire        iomem_ready,
    input  wire [ 3:0] iomem_wstrb,
    input  wire [31:0] iomem_addr,
    input  wire [31:0] iomem_wdata,
    output wire [31:0] iomem_rdata
);
    /*----------------------------------------------------------------------------------------
            SIGNALS DECLARATION
        ----------------------------------------------------------------------------------------*/
    /*
        * Declare Local Parameters
        */
    // Accelerator configuration registers
    localparam NUM_REGS = 4;
    localparam MEM_DEPTH = 64; 
    localparam ADDR_WIDTH = $clog2(MEM_DEPTH);
    localparam NUM_REGS_WIDTH = $clog2(NUM_REGS);

    reg [31:0] iomem_accel [NUM_REGS-1:0];
    reg        iomem_conf_ready;
    reg        iomem_mem_ready;
    reg [31:0] iomem_conf_rdata;
    integer i;

    wire finished_accel;

    // Accelerator Internal Interface Signals
    wire [7:0]  accel_mem_wen_a, accel_mem_wen_b;
    wire [ADDR_WIDTH-1:0] accel_mem_addr_a, accel_mem_addr_b;
    wire [63:0] accel_mem_wdata_a, accel_mem_wdata_b, mem_rdata_a, mem_rdata_b;
    
    /*--- Interface & Addressing Logic ---*/
    assign iomem_access_accelerator = iomem_valid && (iomem_addr[31:24] == 8'h03);
    assign iomem_access_conf = iomem_access_accelerator && (iomem_addr[23:0] >> 2) < NUM_REGS;
    assign iomem_access_mem  = iomem_access_accelerator && (iomem_addr[23:0] >> 2) >= NUM_REGS;

    // Map CPU 32-bit address to 64-bit memory address
    // We divide by 8 (shift 3) because each 64-bit row contains two 32-bit CPU words.
    wire [ADDR_WIDTH-1:0] cpu_mem_addr = (iomem_addr[23:0] >> 3) - (NUM_REGS >> 1);
    
    // Use addr[2] to steer CPU write strobe to the upper or lower 32 bits
    wire [7:0] cpu_wen_a = iomem_addr[2] ? {iomem_wstrb, 4'b0} : {4'b0, iomem_wstrb};

    wire [NUM_REGS_WIDTH-1:0] iomem_accel_addr;
    assign iomem_accel_addr = iomem_addr[NUM_REGS_WIDTH+1:2];
    assign iomem_ready = iomem_access_conf ? iomem_conf_ready : (iomem_access_mem ? iomem_mem_ready : 1'b0);
    
    
    // Multiplex CPU read: Select Low (Real) or High (Imag) 32-bits
    assign iomem_rdata = iomem_access_conf ? iomem_conf_rdata : 
                         (iomem_addr[2] ? mem_rdata_a[63:32] : mem_rdata_a[31:0]);

    /*--- Module Instantiations ---*/
    accelerator_mem #(.MEM_DEPTH(MEM_DEPTH)) mem (
        .clk(clk),
        .wen_a   (iomem_access_mem ? cpu_wen_a : accel_mem_wen_a),
        .addr_a  (iomem_access_mem ? cpu_mem_addr : accel_mem_addr_a),
        .wdata_a (iomem_access_mem ? {iomem_wdata, iomem_wdata} : accel_mem_wdata_a),
        .rdata_a (mem_rdata_a),
        .wen_b   (iomem_access_mem ? 8'h00 : accel_mem_wen_b),
        .addr_b  (iomem_access_mem ? {ADDR_WIDTH{1'b0}} : accel_mem_addr_b),
        .wdata_b (accel_mem_wdata_b),
        .rdata_b (mem_rdata_b)
    );

    accelerator_fft #(.ADDR_WIDTH(ADDR_WIDTH)) fft (
        .clk(clk), .resetn(resetn),
        .reset_accel(iomem_accel[0][0]), .enable_accel(iomem_accel[0][1]),
        .number_data(iomem_accel[1]), .fft_stages(iomem_accel[2][4:0]),
        .accel_mem_wen_a(accel_mem_wen_a), .accel_mem_wen_b(accel_mem_wen_b),
        .accel_mem_addr_a(accel_mem_addr_a), .accel_mem_addr_b(accel_mem_addr_b),
        .accel_mem_wdata_a(accel_mem_wdata_a), .accel_mem_wdata_b(accel_mem_wdata_b),
        .accel_mem_rdata_a(mem_rdata_a), .accel_mem_rdata_b(mem_rdata_b),
        .fft_finished(finished_accel)
    );

    /*--- Control Logic ---*/
    always @(posedge clk) begin
        if (!resetn) begin
            for (i = 0; i < NUM_REGS; i = i + 1) iomem_accel[i] <= 0;
            iomem_conf_ready <= 0;
            iomem_mem_ready  <= 0;
            iomem_conf_rdata <= 0;
        end else begin
            iomem_accel[0][2] <= finished_accel;

            // Config Reg Access
            if (iomem_access_conf && !iomem_conf_ready) begin
                iomem_conf_ready <= 1;
                iomem_conf_rdata <= iomem_accel[iomem_accel_addr];
                if (iomem_wstrb[0]) iomem_accel[iomem_accel_addr][7:0]   <= iomem_wdata[7:0];
                if (iomem_wstrb[1]) iomem_accel[iomem_accel_addr][15:8]  <= iomem_wdata[15:8];
                if (iomem_wstrb[2]) iomem_accel[iomem_accel_addr][23:16] <= iomem_wdata[23:16];
                if (iomem_wstrb[3]) iomem_accel[iomem_accel_addr][31:24] <= iomem_wdata[31:24];
            end else begin
                iomem_conf_ready <= 0;
            end

            // Memory Access Handshake
            if (iomem_access_mem && !iomem_mem_ready) begin
                iomem_mem_ready <= 1'b1;
            end else begin
                iomem_mem_ready <= 1'b0;
            end
        end
    end
endmodule