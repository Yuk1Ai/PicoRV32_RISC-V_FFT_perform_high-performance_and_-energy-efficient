module accelerator_fft_pipelined #(
    parameter integer LOG_MAX_N   = 32,                // Number of bits to represent the maximum number of input samples
    parameter integer MEM_WIDTH = 32,  // Width of memory data
    parameter integer ADDR_WIDTH = 32,  // Width of memory address
    localparam LOG_MAX_FFT_STAGES = $clog2(LOG_MAX_N)  // Maximum number of stage in the FFT
) (
    input wire clk,
    input wire resetn,

    // Control input
    input wire reset_accel,
    input wire enable_accel,

    // Data input
    input wire [LOG_MAX_N-1:0] number_data,  // number_data is N in the algorithm
    input  wire [LOG_MAX_FFT_STAGES-1:0] fft_stages,          // Number of FFT stages required for the number of data provided

    // Memory inputs/outputs

    // Port A - Read (P1 stage)
    output wire [ADDR_WIDTH-1:0] mem_addr_a,
    input  wire [31:0] mem_rdata_a,
    
    // Port B - Write (P2 stage)
    output wire [3:0]  mem_wstrb_b,
    output wire [ADDR_WIDTH-1:0] mem_addr_b,
    output wire [31:0] mem_wdata_b,

    // Data output
    output wire fft_finished
);

  // Data signals from P1 to P2
  wire signed [MEM_WIDTH-1:0] t_re_internal;
  wire signed [MEM_WIDTH-1:0] t_im_internal;
  wire signed [MEM_WIDTH-1:0] u_re_internal;
  wire signed [MEM_WIDTH-1:0] u_im_internal;
  
  // Loop variables from P1 to P2
  wire [LOG_MAX_N-2:0] p1_half_internal;
  wire [LOG_MAX_N-1:0] p1_base_internal;
  wire [LOG_MAX_N-2:0] p1_k_internal;
  
  // Synchronization signals
  wire p1_data_ready;
  wire p1_all_butterflies_sent;
  wire [3:0] p1_state;
  wire [3:0] p2_state;


accelerator_fft_p1 #(
    .LOG_MAX_N(LOG_MAX_N),
    .MEM_WIDTH(MEM_WIDTH),
    .ADDR_WIDTH(ADDR_WIDTH)
) p1 (
    .clk(clk),
    .rst(resetn),

    // Control signals
    .reset_accel(reset_accel),
    .enable_accel(enable_accel),

    // FFT variables
    .number_data(number_data),
    .fft_stages(fft_stages),

    // Memory Port A - Read
    .mem_addr_a(mem_addr_a),
    .mem_rdata_a(mem_rdata_a),

    // Outputs to P2 stage
    .t_re_p1(t_re_internal),
    .t_im_p1(t_im_internal),
    .u_re_p1(u_re_internal),
    .u_im_p1(u_im_internal),
    
    // Loop variables to P2 stage
    .p1_half_out(p1_half_internal),
    .p1_base_out(p1_base_internal),
    .p1_k_out(p1_k_internal),

    // Synchronization signals
    .p1_data_ready(p1_data_ready),
    .p1_all_butterflies_sent(p1_all_butterflies_sent),
    .p1_state_out(p1_state),
    .p2_state(p2_state)
    
);

accelerator_fft_p2 #(
    .LOG_MAX_N(LOG_MAX_N),
    .MEM_WIDTH(MEM_WIDTH),
    .ADDR_WIDTH(ADDR_WIDTH)
) p2 (
    .clk(clk),
    .rst(resetn),

    // Control signals
    .reset_accel(reset_accel),
    .enable_accel(enable_accel),

    // FFT variables
    .number_data(number_data),
    .fft_stages(fft_stages),

    // Memory Port B - Write
    .mem_wstrb_b(mem_wstrb_b),
    .mem_addr_b(mem_addr_b),
    .mem_wdata_b(mem_wdata_b),

    // Inputs from P1 stage
    .t_re_p2(t_re_internal),
    .t_im_p2(t_im_internal),
    .u_re_p2(u_re_internal),
    .u_im_p2(u_im_internal),
    
    // Loop variables from P1 stage
    .p1_half_in(p1_half_internal),
    .p1_base_in(p1_base_internal),
    .p1_k_in(p1_k_internal),

    // Synchronization signals
    .p1_data_ready(p1_data_ready),
    .p1_all_butterflies_sent(p1_all_butterflies_sent),
    .p1_state(p1_state),
    .p2_state(p2_state),
    
    // FFT finished
    .fft_finished(fft_finished)
);


endmodule
