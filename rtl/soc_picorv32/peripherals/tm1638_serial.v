// TM1638 serial engine adapted from tm1638-verilog by alangarf.
// Changes for SoC integration:
// - Replaces the internal tri-state data[7:0] bus with explicit tx_data/rx_data.
// - Keeps the original LSB-first serial transfer and timing state machine.
// - rw = 1: transmit tx_data to TM1638; rw = 0: receive data from TM1638.
// - rst is active-high, matching the original source.

module tm1638_serial #(
    parameter integer CLK_DIV = 3
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       start,
    input  wire [7:0] tx_data,
    input  wire       rw,
    input  wire       dio_in,
    output reg  [7:0] rx_data,
    output wire       busy,
    output wire       sclk,
    output reg        dio_out
);

    // CLK_DIV selects the number of counter bits needed for a half-cycle.
    // With CLK_DIV=3 this is a 2-bit counter (0..3), and bit 1 is the
    // divided clock. The old declaration used [CLK_DIV1:0], making it
    // three bits wide while still reading bit 2; that bit never toggled.
    localparam integer CLK_DIV1 = CLK_DIV - 1;

    localparam [1:0]
        S_IDLE     = 2'h0,
        S_WAIT     = 2'h1,
        S_TRANSFER = 2'h2;

    reg [1:0] state_q, state_d;
    reg [CLK_DIV1-1:0] sclk_q, sclk_d;
    reg [7:0] shift_q, shift_d;
    reg [2:0] bit_count_q, bit_count_d;
    reg dio_out_d;
    reg [7:0] rx_data_d;

    assign busy = (state_q != S_IDLE);
    assign sclk = ~((~sclk_q[CLK_DIV1-1]) & (state_q == S_TRANSFER));

    always @* begin
        state_d    = state_q;
        sclk_d     = sclk_q;
        shift_d    = shift_q;
        bit_count_d = bit_count_q;
        dio_out_d  = dio_out;
        rx_data_d  = rx_data;

        case (state_q)
            S_IDLE: begin
                sclk_d = 0;
                if (start) begin
                    // In write mode, capture the byte to transmit.
                    // In read mode, clear the shift register before sampling.
                    shift_d = rw ? tx_data : 8'h00;
                    bit_count_d = 0;
                    state_d = S_WAIT;
                end
            end

            S_WAIT: begin
                sclk_d = sclk_q + 1'b1;
                if (sclk_q == {CLK_DIV1{1'b1}}) begin
                    sclk_d = 0;
                    state_d = S_TRANSFER;
                end
            end
            
S_TRANSFER: begin
    sclk_d = sclk_q + 1'b1;

    if (sclk_q == 0) begin
        // Output data LSB first
        dio_out_d = shift_q[0];
    end
    else if (sclk_q == {CLK_DIV1{1'b1}}) begin
        // Sample DIO and shift data
        shift_d = {dio_in, shift_q[7:1]};

        // Count completed bits
        bit_count_d = bit_count_q + 1'b1;

        // Finish after 8 bits
        if (&bit_count_q) begin
            state_d = S_IDLE;
            rx_data_d = {dio_in, shift_q[7:1]};
            dio_out_d = 1'b0;
        end
    end
end

            default: begin
                state_d = S_IDLE;
            end
        endcase
    end

    always @(posedge clk) begin
        if (rst) begin
            state_q     <= S_IDLE;
            sclk_q      <= 0;
            bit_count_q <= 0;
            dio_out     <= 1'b0;
            shift_q     <= 0;
            rx_data     <= 0;
        end else begin
            state_q     <= state_d;
            sclk_q      <= sclk_d;
            bit_count_q <= bit_count_d;
            dio_out     <= dio_out_d;
            shift_q     <= shift_d;
            rx_data     <= rx_data_d;
        end
    end

endmodule
