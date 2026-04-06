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

    // Port A - Read/Write
    output wire [7:0] accel_mem_wen_a,
    output wire [ADDR_WIDTH-1:0] accel_mem_addr_a,
    output wire [63:0] accel_mem_wdata_a,
    input  wire [63:0] accel_mem_rdata_a,
    
    // Port B - Read/Write
    output wire [7:0] accel_mem_wen_b,
    output wire [ADDR_WIDTH-1:0] accel_mem_addr_b,
    output wire [63:0] accel_mem_wdata_b,
    input  wire [63:0] accel_mem_rdata_b,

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

  // Separate address buses from P1 and P2
  wire [ADDR_WIDTH-1:0] p1_mem_addr_a, p1_mem_addr_b;
  wire [ADDR_WIDTH-1:0] p2_mem_addr_a, p2_mem_addr_b;

  // P2 state for write detection
  localparam P2_WRITE = 4'd2;

  // Multiplex addresses: P2 controls during write, P1 otherwise
  assign accel_mem_addr_a = (p2_state == P2_WRITE) ? p2_mem_addr_a : p1_mem_addr_a;
  assign accel_mem_addr_b = (p2_state == P2_WRITE) ? p2_mem_addr_b : p1_mem_addr_b;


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
    .p1_mem_addr_a(p1_mem_addr_a),
    .accel_mem_rdata_a(accel_mem_rdata_a),

    // Memory Port B - Read
    .p1_mem_addr_b(p1_mem_addr_b),
    .accel_mem_rdata_b(accel_mem_rdata_b),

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

    // Memory Port A - Write
    .accel_mem_wen_a(accel_mem_wen_a),
    .p2_mem_addr_a(p2_mem_addr_a),
    .accel_mem_wdata_a(accel_mem_wdata_a),
    
    // Memory Port B - Write
    .accel_mem_wen_b(accel_mem_wen_b),
    .p2_mem_addr_b(p2_mem_addr_b),
    .accel_mem_wdata_b(accel_mem_wdata_b),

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
