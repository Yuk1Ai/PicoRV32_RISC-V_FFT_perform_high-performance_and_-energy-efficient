// Register file for the accelerator

module accelerator_mem #(
    parameter  MEM_DEPTH = 16,
    localparam ADDR_WIDTH = $clog2(MEM_DEPTH)
) (
    input wire clk,
    
    // Port A (Used for U: X[base + k])
    input wire [7:0] wen_a,
    input wire [ADDR_WIDTH-1:0] addr_a,
    input wire [63:0] wdata_a,
    output wire [63:0] rdata_a,

    // Port B (Used for V: X[base + k + half])
    input wire [7:0] wen_b,
    input wire [ADDR_WIDTH-1:0] addr_b,
    input wire [63:0] wdata_b,
    output wire [63:0] rdata_b
);
    reg [63:0] mem [0:MEM_DEPTH-1];

    // Dual-Port Read (Asynchronous/Combinational)
    assign rdata_a = mem[addr_a];
    assign rdata_b = mem[addr_b];

    // Dual-Port Write (Synchronous)
    always @(posedge clk) begin
        // Port A Write
        if (wen_a[0]) mem[addr_a][ 7: 0] <= wdata_a[ 7: 0];
        if (wen_a[1]) mem[addr_a][15: 8] <= wdata_a[15: 8];
        if (wen_a[2]) mem[addr_a][23:16] <= wdata_a[23:16];
        if (wen_a[3]) mem[addr_a][31:24] <= wdata_a[31:24];
        if (wen_a[4]) mem[addr_a][39:32] <= wdata_a[39:32];
        if (wen_a[5]) mem[addr_a][47:40] <= wdata_a[47:40];
        if (wen_a[6]) mem[addr_a][55:48] <= wdata_a[55:48];
        if (wen_a[7]) mem[addr_a][63:56] <= wdata_a[63:56];

        // Port B Write
        if (wen_b[0]) mem[addr_b][ 7: 0] <= wdata_b[ 7: 0];
        if (wen_b[1]) mem[addr_b][15: 8] <= wdata_b[15: 8];
        if (wen_b[2]) mem[addr_b][23:16] <= wdata_b[23:16];
        if (wen_b[3]) mem[addr_b][31:24] <= wdata_b[31:24];
        if (wen_b[4]) mem[addr_b][39:32] <= wdata_b[39:32];
        if (wen_b[5]) mem[addr_b][47:40] <= wdata_b[47:40];
        if (wen_b[6]) mem[addr_b][55:48] <= wdata_b[55:48];
        if (wen_b[7]) mem[addr_b][63:56] <= wdata_b[63:56];
    end
endmodule