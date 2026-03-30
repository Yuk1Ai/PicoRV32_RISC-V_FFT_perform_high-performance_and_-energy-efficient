module accelerator_fft_p2 #(
    parameter integer LOG_MAX_N   = 32,                // Number of bits to represent the maximum number of input samples
    parameter integer MEM_WIDTH = 32,  // Width of memory data
    parameter integer ADDR_WIDTH = 32,  // Width of memory address
    localparam LOG_MAX_FFT_STAGES = $clog2(LOG_MAX_N)  // Maximum number of stage in the FFT
) (
    input clk,
    input rst,

    // Data input
    input wire [LOG_MAX_N-1:0] number_data,  // number_data is N in the algorithm
    input  wire [LOG_MAX_FFT_STAGES-1:0] fft_stages,          // Number of FFT stages required for the number of data provided
    
    output reg  [3:0]  mem_wstrb_b,
    output reg  [ADDR_WIDTH-1:0] mem_addr_b,
    output reg  [31:0] mem_wdata_b,

    input wire signed [MEM_WIDTH-1:0] t_re_p2,
    input wire signed [MEM_WIDTH-1:0] t_im_p2,
    input wire signed [MEM_WIDTH-1:0] u_re_p2,
    input wire signed [MEM_WIDTH-1:0] u_im_p2,

    // Loop variables from P1 for address computation
    input wire [LOG_MAX_N-2:0] p1_half_in,
    input wire [LOG_MAX_N-1:0] p1_base_in,
    input wire [LOG_MAX_N-2:0] p1_k_in,

    input wire p1_data_ready,  // Flag from P1 indicating data is ready
    input wire p1_all_butterflies_sent,  // P1 has sent all butterflies
    input wire [3:0] p1_state,  // P1 state for synchronization
    output reg [3:0] p2_state,  // P2 state exposed for P1 synchronization

    // Control signals
    input wire reset_accel,
    input wire enable_accel,
    output reg fft_finished
);

/*----------------------------------------------------------------------------------------
    Define FSM states
----------------------------------------------------------------------------------------*/
localparam P2_IDLE        = 4'd0;
localparam P2_COMPUTE     = 4'd1;
localparam P2_WRITE_1_RE  = 4'd2;
localparam P2_WRITE_1_IM  = 4'd3;
localparam P2_WRITE_2_RE  = 4'd4;
localparam P2_WRITE_2_IM  = 4'd5;
localparam P2_DONE        = 4'd6;

// P1 state constants for synchronization
localparam P1_HANDOFF     = 4'd6;
localparam P1_FINISH      = 4'd15;

/*----------------------------------------------------------------------------------------
    Define registers and wires
----------------------------------------------------------------------------------------*/
reg signed [MEM_WIDTH-1:0] p2_e_re;  // Real part of e = u + t
reg signed [MEM_WIDTH-1:0] p2_e_im;  // Imaginary part of e = u + t
reg signed [MEM_WIDTH-1:0] p2_o_re;  // Real part of o = u - t
reg signed [MEM_WIDTH-1:0] p2_o_im;  // Imaginary part of o = u - t

// Latched data from P1
reg signed [MEM_WIDTH-1:0] p2_u_re, p2_u_im;
reg signed [MEM_WIDTH-1:0] p2_t_re, p2_t_im;

// Latched loop variables from P1 (for address computation)
reg [LOG_MAX_N-2:0] p2_half;
reg [LOG_MAX_N-1:0] p2_base;
reg [LOG_MAX_N-2:0] p2_k;

wire [ADDR_WIDTH-1:0] p2_addr_base_k;
wire [ADDR_WIDTH-1:0] p2_addr_base_k_half;

// Define next_state wire
reg [3:0] p2_next_state;

// Address calculations
assign p2_addr_base_k = (p2_base + p2_k) << 1;
assign p2_addr_base_k_half = (p2_base + p2_k + p2_half) << 1;

/*----------------------------------------------------------------------------------------
FSM State Transition Logic
----------------------------------------------------------------------------------------*/
always @(posedge clk) begin
    if (reset_accel) p2_state <= P2_IDLE;
    else p2_state <= p2_next_state;
end

/*----------------------------------------------------------------------------------------
FSM Next State Logic
----------------------------------------------------------------------------------------*/
always @(*) begin
    p2_next_state = p2_state;
    case (p2_state)
        P2_IDLE: begin
            if (p1_data_ready && p1_state == P1_HANDOFF)
                p2_next_state = P2_COMPUTE;
            else if (p1_state == P1_FINISH && p1_all_butterflies_sent)
                p2_next_state = P2_DONE;
        end
        P2_COMPUTE: p2_next_state = P2_WRITE_1_RE;
        P2_WRITE_1_RE: p2_next_state = P2_WRITE_1_IM;
        P2_WRITE_1_IM: p2_next_state = P2_WRITE_2_RE;
        P2_WRITE_2_RE: p2_next_state = P2_WRITE_2_IM;
        P2_WRITE_2_IM: begin
            // Check for more data from P1
            if (p1_data_ready && p1_state == P1_HANDOFF)
                p2_next_state = P2_COMPUTE;
            else if (p1_state == P1_FINISH || p1_all_butterflies_sent)
                p2_next_state = P2_DONE;
            else
                p2_next_state = P2_IDLE;
        end
        P2_DONE: begin
            if (!enable_accel)
                p2_next_state = P2_IDLE;
        end
        default: p2_next_state = P2_IDLE;
    endcase
end

/*----------------------------------------------------------------------------------------
    Sequential logic based on the current state of the FSM 
----------------------------------------------------------------------------------------*/
always @(posedge clk) begin
    if (reset_accel) begin  // Reset registers
        // Latched data registers
        p2_u_re <= 0; p2_u_im <= 0;
        p2_t_re <= 0; p2_t_im <= 0;
        p2_half <= 1;
        p2_base <= 0;
        p2_k <= 0;
        // Computed results
        p2_e_re <= 0; p2_e_im <= 0;
        p2_o_re <= 0; p2_o_im <= 0;
        // FSM accelerator flag
        fft_finished <= 0;
    end else begin
        case (p2_state)
            P2_IDLE: begin
                fft_finished <= 0;
                // Latch data from P1
                if (p1_data_ready && p1_state == P1_HANDOFF) begin
                    p2_u_re <= u_re_p2;
                    p2_u_im <= u_im_p2;
                    p2_t_re <= t_re_p2;
                    p2_t_im <= t_im_p2;
                    p2_half <= p1_half_in;
                    p2_base <= p1_base_in;
                    p2_k <= p1_k_in;
                end
            end
            P2_COMPUTE: begin
                p2_e_re <= p2_u_re + p2_t_re;
                p2_e_im <= p2_u_im + p2_t_im;
                p2_o_re <= p2_u_re - p2_t_re;
                p2_o_im <= p2_u_im - p2_t_im;
            end
            P2_WRITE_1_RE: ;
            P2_WRITE_1_IM: ;
            P2_WRITE_2_RE: ;
            P2_WRITE_2_IM: begin
                // Latch next data if available
                if (p1_data_ready && p1_state == P1_HANDOFF) begin
                    p2_u_re <= u_re_p2;
                    p2_u_im <= u_im_p2;
                    p2_t_re <= t_re_p2;
                    p2_t_im <= t_im_p2;
                    p2_half <= p1_half_in;
                    p2_base <= p1_base_in;
                    p2_k <= p1_k_in;
                end
            end
            P2_DONE: begin
                fft_finished <= 1;
            end
        endcase
    end
end

/*----------------------------------------------------------------------------------------
FSM Output Logic (Combinational)
----------------------------------------------------------------------------------------*/
always @(*) begin
    mem_wstrb_b = 4'b0000;
    mem_addr_b = 0;
    mem_wdata_b = 0;
    case (p2_state)
        P2_WRITE_1_RE: begin
            mem_wstrb_b = 4'b1111;
            mem_addr_b = p2_addr_base_k;
            mem_wdata_b = p2_e_re;
        end
        P2_WRITE_1_IM: begin
            mem_wstrb_b = 4'b1111;
            mem_addr_b = p2_addr_base_k + 1;
            mem_wdata_b = p2_e_im;
        end
        P2_WRITE_2_RE: begin
            mem_wstrb_b = 4'b1111;
            mem_addr_b = p2_addr_base_k_half;
            mem_wdata_b = p2_o_re;
        end
        P2_WRITE_2_IM: begin
            mem_wstrb_b = 4'b1111;
            mem_addr_b = p2_addr_base_k_half + 1;
            mem_wdata_b = p2_o_im;
        end
        default: ;
    endcase
end

endmodule
