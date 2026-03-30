module accelerator_fft_p1 #(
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

    input [31:0] mem_rdata_a,
    output reg [ADDR_WIDTH-1:0] mem_addr_a,
    
    output reg signed [MEM_WIDTH-1:0] t_re_p1,
    output reg signed [MEM_WIDTH-1:0] t_im_p1,
    output reg signed [MEM_WIDTH-1:0] u_re_p1,
    output reg signed [MEM_WIDTH-1:0] u_im_p1,

    // Loop variables to pass to P2 for address computation
    output reg [LOG_MAX_N-2:0] p1_half_out,
    output reg [LOG_MAX_N-1:0] p1_base_out,
    output reg [LOG_MAX_N-2:0] p1_k_out,

    output reg p1_data_ready,  // Flag: P1 has data ready for P2
    output reg p1_all_butterflies_sent,  // P1 has sent all butterflies to P2
    output wire [3:0] p1_state_out,  // P1 state exposed for P2 synchronization
    input wire [3:0] p2_state,  // P2 state for synchronization

    // Control signals
    input wire reset_accel,
    input wire enable_accel
);

/*----------------------------------------------------------------------------------------
    Define FSM states
----------------------------------------------------------------------------------------*/
localparam INIT           = 4'd0;
localparam P1_READ_1_RE   = 4'd1;
localparam P1_READ_1_IM   = 4'd2;
localparam P1_READ_2_RE   = 4'd3;
localparam P1_READ_2_IM   = 4'd4;
localparam P1_MULTIPLY    = 4'd5;
localparam P1_HANDOFF     = 4'd6;  // Transfer data to P2
localparam FINISH         = 4'd15;

// P2 state constants for synchronization
localparam P2_IDLE        = 4'd0;
localparam P2_WRITE_2_IM  = 4'd5;

localparam SCALE = 12;

/*----------------------------------------------------------------------------------------
    Define registers and wires
----------------------------------------------------------------------------------------*/
reg  signed [31:0]  tw_re, tw_im;  // Combinational outputs of the twiddle ROM case statement
reg  signed [2*MEM_WIDTH-1:0]  p1_mul_vre_twre, p1_mul_vim_twim;
reg  signed [2*MEM_WIDTH-1:0]  p1_mul_vre_twim, p1_mul_vim_twre;
reg signed [MEM_WIDTH-1:0] p1_v_re;  // Real part of v = X[base + k + half]
reg signed [MEM_WIDTH-1:0] p1_v_im;  // Imaginary part of v = X[base + k + half]

reg [LOG_MAX_FFT_STAGES-1:0] p1_stage;
reg [LOG_MAX_N-1:0] p1_m;
reg [LOG_MAX_N-2:0] p1_half;
reg [LOG_MAX_N-1:0] p1_base;
reg [LOG_MAX_N-2:0] p1_k;

reg [1:0] p1_mul_stage;

wire p1_butterfly_done, p1_base_done, p1_fft_stage_done, p1_all_done;

// Wire declarations for loop variable updates
wire [LOG_MAX_FFT_STAGES-1:0] p1_next_fft_stage;
wire [LOG_MAX_N-1:0] p1_next_base;
wire [LOG_MAX_N-2:0] p1_next_k;
wire [ADDR_WIDTH-1:0] p1_addr_base_k;
wire [ADDR_WIDTH-1:0] p1_addr_base_k_half;

// Define state registers and next_state wires
reg [3:0] p1_state;
reg [3:0] p1_next_state;

// Expose p1_state to P2 for synchronization
assign p1_state_out = p1_state;


/*----------------------------------------------------------------------------------------
   Twiddle factor ROM: Combinational logic
----------------------------------------------------------------------------------------*/

always @(*) begin
case (p1_stage)

    // ================= Stage 1 =================
    5'd1: begin
    case (p1_k)
        0: begin tw_re = 32'h00001000; tw_im = 32'h00000000; end
        default: begin tw_re = 32'h00001000; tw_im = 32'h00000000; end
    endcase
    end

    // ================= Stage 2 =================
    5'd2: begin
    case (p1_k)
        0: begin tw_re = 32'h00001000; tw_im = 32'h00000000; end
        1: begin tw_re = 32'h00000000; tw_im = 32'hFFFFF000; end
        default: begin tw_re = 32'h00001000; tw_im = 32'h00000000; end
    endcase
    end

    // ================= Stage 3 =================
    5'd3: begin
    case (p1_k)
        0: begin tw_re = 32'h00001000; tw_im = 32'h00000000; end
        1: begin tw_re = 32'h00000B50; tw_im = 32'hFFFFF4B0; end
        2: begin tw_re = 32'h00000000; tw_im = 32'hFFFFF000; end
        3: begin tw_re = 32'hFFFFF4B0; tw_im = 32'hFFFFF4B0; end
        default: begin tw_re = 32'h00001000; tw_im = 32'h00000000; end
    endcase
    end

    // ================= Stage 4 =================
    5'd4: begin
    case (p1_k)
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
    case (p1_k)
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
    Loop control logic
----------------------------------------------------------------------------------------*/
assign p1_next_k = p1_k + 1;
assign p1_next_base = p1_base + p1_m;
assign p1_next_fft_stage = p1_stage + 1;
assign p1_butterfly_done = p1_next_k == p1_half;
assign p1_base_done = p1_next_base == number_data;
assign p1_fft_stage_done = p1_stage == fft_stages;
assign p1_all_done = p1_butterfly_done && p1_base_done && p1_fft_stage_done;

// Address calculations
assign p1_addr_base_k = (p1_base + p1_k) << 1;
assign p1_addr_base_k_half = (p1_base + p1_k + p1_half) << 1;

/*----------------------------------------------------------------------------------------
FSM State Transition Logic
----------------------------------------------------------------------------------------*/
always @(posedge clk) begin
    if (reset_accel) p1_state <= INIT;
    else p1_state <= p1_next_state;
end

/*----------------------------------------------------------------------------------------
FSM Next State Logic
----------------------------------------------------------------------------------------*/
always @(*) begin
    p1_next_state = p1_state;
    case (p1_state)
        INIT: begin
            if (enable_accel) begin
                if (number_data[LOG_MAX_N-1:1] == 0)
                    p1_next_state = FINISH;
                else
                    p1_next_state = P1_READ_1_RE;
            end
        end
        P1_READ_1_RE: p1_next_state = P1_READ_1_IM;
        P1_READ_1_IM: p1_next_state = P1_READ_2_RE;
        P1_READ_2_RE: p1_next_state = P1_READ_2_IM;
        P1_READ_2_IM: p1_next_state = P1_MULTIPLY;
        P1_MULTIPLY: begin
            if (p1_mul_stage == 2'd2)
                p1_next_state = P1_HANDOFF;
        end
        P1_HANDOFF: begin
            // Wait for P2 to accept data (P2 is idle or just finishing write)
            if (p2_state == P2_IDLE || p2_state == P2_WRITE_2_IM) begin
                if (p1_all_done)
                    p1_next_state = FINISH;
                else
                    p1_next_state = P1_READ_1_RE;  // Continue to next butterfly
            end
        end
        FINISH: begin
            if (!enable_accel)
                p1_next_state = INIT;
        end
        default: p1_next_state = INIT;
    endcase
end

/*----------------------------------------------------------------------------------------
    Sequential logic based on the current state of the FSM (Synchronous with clock)
----------------------------------------------------------------------------------------*/
always @(posedge clk) begin
    if (reset_accel) begin  // Reset registers
        // Stage loop -- pre-initialization of loop variables corresponding to the first iteration of the loop
        p1_stage <= 1;
        p1_m <= 2;
        p1_half <= 1;
        // Base loop -- pre-initialization of loop variables corresponding to the first iteration of the loop
        p1_base <= '0;
        // Butterfly loop -- pre-initialization of loop variables corresponding to the first iteration of the loop
        p1_k <= '0;
        // Reset input/output FSM registers
        u_re_p1 <= '0; u_im_p1 <= '0;
        p1_v_re <= '0; p1_v_im <= '0;
        p1_mul_stage <= '0;
        p1_mul_vre_twre <= '0; p1_mul_vim_twim <= '0;
        p1_mul_vre_twim <= '0; p1_mul_vim_twre <= '0;
        t_re_p1 <= '0; t_im_p1 <= '0;
        p1_data_ready <= '0;
        p1_all_butterflies_sent <= '0;
    end else begin
        case (p1_state)
            INIT: begin
                p1_stage <= 1;
                p1_m <= 2;
                p1_half <= 1;
                p1_base <= 0;
                p1_k <= 0;
                p1_mul_stage <= 0;
                p1_data_ready <= 0;
                p1_all_butterflies_sent <= 0;
            end
            P1_READ_1_RE: begin
                u_re_p1 <= mem_rdata_a;
                p1_mul_stage <= 0;
                p1_data_ready <= 0;
            end
            P1_READ_1_IM: u_im_p1 <= mem_rdata_a;
            P1_READ_2_RE: p1_v_re <= mem_rdata_a;
            P1_READ_2_IM: p1_v_im <= mem_rdata_a;
            P1_MULTIPLY: begin
                case (p1_mul_stage)
                    2'd0: begin
                        p1_mul_vre_twre <= p1_v_re * tw_re;
                        p1_mul_vim_twim <= p1_v_im * tw_im;
                        p1_mul_vre_twim <= p1_v_re * tw_im;
                        p1_mul_vim_twre <= p1_v_im * tw_re;
                        p1_mul_stage <= 2'd1;
                    end
                    2'd1: begin
                        t_re_p1 <= (p1_mul_vre_twre - p1_mul_vim_twim) >>> SCALE;
                        t_im_p1 <= (p1_mul_vre_twim + p1_mul_vim_twre) >>> SCALE;
                        p1_mul_stage <= 2'd2;
                    end
                    2'd2: begin
                        p1_data_ready <= 1;
                    end
                endcase
            end
            P1_HANDOFF: begin
                // When P2 accepts, latch loop variables and advance
                if (p2_state == P2_IDLE || p2_state == P2_WRITE_2_IM) begin
                    p1_data_ready <= 0;
                    if (p1_all_done) begin
                        p1_all_butterflies_sent <= 1;
                    end else begin
                        // Advance to next butterfly
                        if (p1_butterfly_done && p1_base_done) begin
                            p1_stage <= p1_next_fft_stage;
                            p1_m <= 1 << p1_next_fft_stage;
                            p1_half <= 1 << p1_stage;
                            p1_base <= 0;
                            p1_k <= 0;
                        end else if (p1_butterfly_done) begin
                            p1_base <= p1_next_base;
                            p1_k <= 0;
                        end else begin
                            p1_k <= p1_next_k;
                        end
                        p1_mul_stage <= 0;
                    end
                end
            end
            FINISH: begin
                p1_data_ready <= 0;
            end
        endcase
    end
end

/*----------------------------------------------------------------------------------------
FSM Output Logic (Combinational)
----------------------------------------------------------------------------------------*/
always @(*) begin
    mem_addr_a = '0;
    p1_half_out = '0;
    p1_base_out = '0;
    p1_k_out = '0;
    
    case (p1_state)
        P1_READ_1_RE: mem_addr_a = p1_addr_base_k;
        P1_READ_1_IM: mem_addr_a = p1_addr_base_k + 1;
        P1_READ_2_RE: mem_addr_a = p1_addr_base_k_half;
        P1_READ_2_IM: mem_addr_a = p1_addr_base_k_half + 1;
        P1_HANDOFF: begin
             if (p2_state == P2_IDLE || p2_state == P2_WRITE_2_IM) begin
                // Latch loop variables for P2 to use BEFORE advancing
                p1_half_out = p1_half;
                p1_base_out = p1_base;
                p1_k_out = p1_k;      
             end
        end
        default: ;
    endcase
end

endmodule