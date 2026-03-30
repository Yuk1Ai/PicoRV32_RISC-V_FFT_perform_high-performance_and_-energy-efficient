module accelerator_fft #(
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
    output reg [7:0] accel_mem_wen_a, accel_mem_wen_b,
    output reg [ADDR_WIDTH-1:0] accel_mem_addr_a, accel_mem_addr_b,
    output reg [63:0] accel_mem_wdata_a, accel_mem_wdata_b,
    input  wire [63:0] accel_mem_rdata_a, accel_mem_rdata_b,

    // Data output
    output reg fft_finished
);
  /*----------------------------------------------------------------------------------------
        Define FSM states and inner variables
    ----------------------------------------------------------------------------------------*/
  parameter INIT              = 3'd0;
  parameter BUTTERFLY_READ    = 3'd1; // Reads both U and V in one cycle
  parameter BUTTERFLY_COMPUTE = 3'd2;
  parameter BUTTERFLY_WRITE   = 3'd3; // Writes both E and O in one cycle
  parameter FINISH            = 3'd4;

  // Define state registers and next_state wires
  reg [2:0] state_reg;
  reg [2:0] next_state;  // THIS IS A WIRE. REG BECAUSE USED INSIDE AN ALWAYS BLOCK.

  // Define FFT variables
  // Registers
  reg [LOG_MAX_N-1:0] m;  // Support for a sequence of N=2**(LOG_MAX_N) input samples
  reg [LOG_MAX_FFT_STAGES-1:0] stage;  // Maximum number of stage in the FFT
  reg [LOG_MAX_N-1:0] base;  // Max is N = 2**(LOG_MAX_N)
  reg [LOG_MAX_N-2:0] k;  // Max is N/2 = 2**(LOG_MAX_N-1)
  reg [LOG_MAX_N-2:0] half;  // Max is N/2 = 2**(LOG_MAX_N-1)
  reg signed [MEM_WIDTH-1:0] u_re;  // Real part of u = X[base + k]
  reg signed [MEM_WIDTH-1:0] u_im;  // Imaginary part of u = X[base + k]
  reg signed [MEM_WIDTH-1:0] v_re;  // Real part of v = X[base + k + half]
  reg signed [MEM_WIDTH-1:0] v_im;  // Imaginary part of v = X[base + k + half]
  reg signed [MEM_WIDTH-1:0] e_re;  // Real part of e = u + t
  reg signed [MEM_WIDTH-1:0] e_im;  // Imaginary part of e = u + t
  reg signed [MEM_WIDTH-1:0] o_re;  // Real part of o = u - t
  reg signed [MEM_WIDTH-1:0] o_im;  // Imaginary part of o = u - t

  reg signed [63:0] t_re_full, t_im_full;

  // Wires
  wire [LOG_MAX_FFT_STAGES-1:0] next_stage;
  wire [LOG_MAX_N-1:0] next_base;
  wire [LOG_MAX_N-2:0] next_k;
  wire [ADDR_WIDTH-1:0] start_input_address;
  wire [ADDR_WIDTH-1:0] mem_addr_base_k;
  wire [ADDR_WIDTH-1:0] mem_addr_base_k_plus_half;
  reg signed [MEM_WIDTH-1:0] t_re;  // Real part of t = w * X[base + k + half]
  reg signed [MEM_WIDTH-1:0] t_im;  // Imaginary part of t = w * X[base + k + half]

  // Constants
  localparam SCALE = 12;  // Number of bits to right shift the multiplication results
  localparam LOG_N  = 5;  // log2(32) for fixed N=32 twiddle ROM

  // Twiddle ROM: W_32^k = cos(-2*pi*k/32) + j*sin(-2*pi*k/32)
  reg  signed [31:0]  tw_re, tw_im;  // Combinational outputs of the twiddle ROM case statement


  always @(*) begin
  case (stage)

    // ================= Stage 1 =================
    5'd1: begin
      case (k)
        0: begin tw_re = 32'h00001000; tw_im = 32'h00000000; end
        default: begin tw_re = 32'h00001000; tw_im = 32'h00000000; end
      endcase
    end

    // ================= Stage 2 =================
    5'd2: begin
      case (k)
        0: begin tw_re = 32'h00001000; tw_im = 32'h00000000; end
        1: begin tw_re = 32'h00000000; tw_im = 32'hFFFFF000; end
        default: begin tw_re = 32'h00001000; tw_im = 32'h00000000; end
      endcase
    end

    // ================= Stage 3 =================
    5'd3: begin
      case (k)
        0: begin tw_re = 32'h00001000; tw_im = 32'h00000000; end
        1: begin tw_re = 32'h00000B50; tw_im = 32'hFFFFF4B0; end
        2: begin tw_re = 32'h00000000; tw_im = 32'hFFFFF000; end
        3: begin tw_re = 32'hFFFFF4B0; tw_im = 32'hFFFFF4B0; end
        default: begin tw_re = 32'h00001000; tw_im = 32'h00000000; end
      endcase
    end

    // ================= Stage 4 =================
    5'd4: begin
      case (k)
        0: begin tw_re = 32'h00001000; tw_im = 32'h00000000; end
        1: begin tw_re = 32'h00000EC8; tw_im = 32'hFFFFF9E1; end
        2: begin tw_re = 32'h00000B50; tw_im = 32'hFFFFF4B0; end
        3: begin tw_re = 32'h0000061F; tw_im = 32'hFFFFF138; end
        4: begin tw_re = 32'h00000000; tw_im = 32'hFFFFF000; end
        5: begin tw_re = 32'hFFFFF9E1; tw_im = 32'hFFFFF138; end
        6: begin tw_re = 32'hFFFFF4B0; tw_im = 32'hFFFFF4AF; end
        7: begin tw_re = 32'hFFFFF138; tw_im = 32'hFFFFF9DF; end
        default: begin tw_re = 32'h00001000; tw_im = 32'h00000000; end
      endcase
    end

    // ================= Stage 5 =================
    5'd5: begin
      case (k)
        0:  begin tw_re = 32'h00001000; tw_im = 32'h00000000; end
        1:  begin tw_re = 32'h00000FB1; tw_im = 32'hFFFFFCE1; end
        2:  begin tw_re = 32'h00000EC7; tw_im = 32'hFFFFF9E0; end
        3:  begin tw_re = 32'h00000D4C; tw_im = 32'hFFFFF71C; end
        4:  begin tw_re = 32'h00000B4E; tw_im = 32'hFFFFF4AF; end
        5:  begin tw_re = 32'h000008E1; tw_im = 32'hFFFFF2B2; end
        6:  begin tw_re = 32'h0000061C; tw_im = 32'hFFFFF138; end
        7:  begin tw_re = 32'h0000031B; tw_im = 32'hFFFFF04F; end
        8:  begin tw_re = 32'hFFFFFFFC; tw_im = 32'hFFFFF001; end
        9:  begin tw_re = 32'hFFFFFCDD; tw_im = 32'hFFFFF050; end
        10: begin tw_re = 32'hFFFFF9DD; tw_im = 32'hFFFFF13A; end
        11: begin tw_re = 32'hFFFFF719; tw_im = 32'hFFFFF2B5; end
        12: begin tw_re = 32'hFFFFF4AD; tw_im = 32'hFFFFF4B3; end
        13: begin tw_re = 32'hFFFFF2B0; tw_im = 32'hFFFFF720; end
        14: begin tw_re = 32'hFFFFF136; tw_im = 32'hFFFFF9E4; end
        15: begin tw_re = 32'hFFFFF04D; tw_im = 32'hFFFFFCE4; end
        default: begin tw_re = 32'h00001000; tw_im = 32'h00000000; end
      endcase
    end

    // ================= Default =================
    default: begin
      tw_re = 32'h00001000;
      tw_im = 32'h00000000;
    end

  endcase
end

  /*----------------------------------------------------------------------------------------
        Iterative (in-place) Cooley-Tukey FFT algorithm - MOORE FSM
    ----------------------------------------------------------------------------------------*/

  // Sequential logic for state transition 
  always @(posedge clk) begin
    if (reset_accel) state_reg <= INIT;
    else state_reg <= next_state;
  end

  // Combinational logic for next state computation
  assign butterfly_loop_finished = next_k == half;
  assign base_loop_finished = next_base >= number_data;  // Only if N is a power of 2 number
  assign stage_loop_finished = stage == fft_stages;
  assign next_k = k + 1;
  assign next_base = base + m;
  assign next_stage = stage + 1;

  always @(*) begin
    case (state_reg)
      INIT:
      if (enable_accel)
        if (number_data[LOG_MAX_N-1:1] == 0)
          next_state = FINISH;  // If number_data < 2, finish FFT as the input does not change
        else next_state = BUTTERFLY_READ;
      else next_state = INIT;
      BUTTERFLY_READ:
      next_state = BUTTERFLY_COMPUTE;      // Initiate a memory read for the imaginary part X[base+k+half]
      BUTTERFLY_COMPUTE: next_state = BUTTERFLY_WRITE;  // Compute the butterfly
      BUTTERFLY_WRITE: begin
      if (butterfly_loop_finished && base_loop_finished && stage_loop_finished) next_state = FINISH;
      else if (butterfly_loop_finished && base_loop_finished) next_state = BUTTERFLY_READ;
      else next_state = BUTTERFLY_READ;
      end
      FINISH:
      if (!enable_accel)  // Disable the accelerator to start a new FFT
        next_state = INIT;
      else next_state = FINISH;  // End of FFT process
      default: next_state = INIT;
    endcase
  end

  // Sequential logic based on the current state
  always @(posedge clk) begin
    if (reset_accel || (state_reg == INIT)) begin
            stage <= 1; m <= 2; half <= 1; base <= 0; k <= 0;
            fft_finished <= 0;
    end else begin
      case (state_reg)
        BUTTERFLY_READ: begin
            u_re <= accel_mem_rdata_a[31:0];
            u_im <= accel_mem_rdata_a[63:32];
            v_re <= accel_mem_rdata_b[31:0];
            v_im <= accel_mem_rdata_b[63:32];
        end
        BUTTERFLY_COMPUTE: begin
          t_re_full = (v_re * tw_re - v_im * tw_im);
          t_im_full = (v_re * tw_im + v_im * tw_re);
          // e = u + t, o = u - t (12-bit shift)
          e_re <= u_re + (t_re_full >>> 12);
          e_im <= u_im + (t_im_full >>> 12);
          o_re <= u_re - (t_re_full >>> 12);
          o_im <= u_im - (t_im_full >>> 12);
        end
        BUTTERFLY_WRITE: begin
          if (butterfly_loop_finished && base_loop_finished) begin
            // Increment state loop
            stage <= next_stage;
            m <= 1 << next_stage;
            half <= 1 << stage;
            // Reset base loop
            base <= '0;
            // Reset butterfly loop
            k <= '0;
          end else if (butterfly_loop_finished) begin
            // Do nothing for state loop
            // Increment base loop
            base <= next_base;
            // Reset butterfly loop
            k <= '0;
          end else begin
            // Do nothing for state loop
            // Do nothing for base loop
            // Increment butterfly loop
            k <= next_k;
          end
        end
        FINISH: begin
          fft_finished <= 1'b1;  // End of fft process
        end
        default: ;  // Do nothing
      endcase
    end
  end

  always @(*) begin
        accel_mem_addr_a = base + k;
        accel_mem_addr_b = base + k + half;
        accel_mem_wen_a  = (state_reg == BUTTERFLY_WRITE) ? 8'hFF : 8'h00;
        accel_mem_wen_b  = (state_reg == BUTTERFLY_WRITE) ? 8'hFF : 8'h00;
        accel_mem_wdata_a = {e_im, e_re};
        accel_mem_wdata_b = {o_im, o_re};
    end
endmodule