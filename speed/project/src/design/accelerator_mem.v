// Dual-port register file for pipelined FFT accelerator
// Port A: Read port (for FFT stage 1 - reading butterfly inputs)
// Port B: Read/Write port (for FFT stage 2 writes + CPU access)

module accelerator_mem_dp #(
    parameter  MEM_DEPTH = 128,
    localparam ADDR_MEM_WIDTH = $clog2(MEM_DEPTH)
) (
    input wire clk,
    
    // Port A - Read only (P1 reads)
    input  wire [ADDR_MEM_WIDTH-1:0] addr_a,
    output wire [31:0] rdata_a,
    
    // Port B - Read/Write (P2 writes + CPU access)
    input  wire [3:0] wen_b,
    input  wire [ADDR_MEM_WIDTH-1:0] addr_b,
    input  wire [31:0] wdata_b,
    output wire [31:0] rdata_b
);

    reg [31:0] mem [0:MEM_DEPTH-1];

    // Port A: Combinational read
    assign rdata_a = mem[addr_a];

    // Port B: Combinational read
    assign rdata_b = mem[addr_b];

    // Port B: Synchronous write
    always @(posedge clk) begin
        if (wen_b[0]) mem[addr_b][ 7: 0] <= wdata_b[ 7: 0];
        if (wen_b[1]) mem[addr_b][15: 8] <= wdata_b[15: 8];
        if (wen_b[2]) mem[addr_b][23:16] <= wdata_b[23:16];
        if (wen_b[3]) mem[addr_b][31:24] <= wdata_b[31:24];
    end

endmodule
