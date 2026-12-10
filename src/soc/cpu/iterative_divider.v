`timescale 1ns / 1ps

module iterative_divider(
    input         clk,
    input         reset,
    input         start,
    input         signed_mode,
    input  [31:0] dividend,
    input  [31:0] divisor,
    input         result_accept,
    output reg    busy,
    output reg    result_valid,
    output reg [31:0] quotient,
    output reg [31:0] remainder
);

reg [31:0] divisor_work;
reg [31:0] quotient_work;
reg [32:0] remainder_work;
reg [ 5:0] iteration_count;
reg        quotient_negative;
reg        remainder_negative;

wire [31:0] dividend_magnitude;
wire [31:0] divisor_magnitude;
wire [32:0] shifted_remainder;
wire        quotient_bit;
wire [32:0] next_remainder;
wire [31:0] next_quotient;

assign dividend_magnitude = signed_mode && dividend[31]
                          ? (~dividend + 32'd1) : dividend;
assign divisor_magnitude  = signed_mode && divisor[31]
                          ? (~divisor + 32'd1) : divisor;

assign shifted_remainder = {remainder_work[31:0], quotient_work[31]};
assign quotient_bit = shifted_remainder >= {1'b0, divisor_work};
assign next_remainder = quotient_bit
                      ? shifted_remainder - {1'b0, divisor_work}
                      : shifted_remainder;
assign next_quotient = {quotient_work[30:0], quotient_bit};

always @(posedge clk) begin
    if (reset) begin
        busy               <= 1'b0;
        result_valid       <= 1'b0;
        quotient           <= 32'b0;
        remainder          <= 32'b0;
        divisor_work       <= 32'b0;
        quotient_work      <= 32'b0;
        remainder_work     <= 33'b0;
        iteration_count    <= 6'b0;
        quotient_negative  <= 1'b0;
        remainder_negative <= 1'b0;
    end
    else begin
        if (result_valid && result_accept)
            result_valid <= 1'b0;

        if (start && !busy && !result_valid) begin
            if (divisor == 32'b0) begin
                // Preserve the behavior of the previous combinational divider.
                quotient     <= 32'b0;
                remainder    <= 32'b0;
                result_valid <= 1'b1;
                busy         <= 1'b0;
            end
            else begin
                divisor_work       <= divisor_magnitude;
                quotient_work      <= dividend_magnitude;
                remainder_work     <= 33'b0;
                iteration_count    <= 6'd0;
                quotient_negative  <= signed_mode &&
                                      (dividend[31] ^ divisor[31]);
                remainder_negative <= signed_mode && dividend[31];
                busy               <= 1'b1;
            end
        end
        else if (busy) begin
            quotient_work  <= next_quotient;
            remainder_work <= next_remainder;
            if (iteration_count == 6'd31) begin
                quotient <= quotient_negative
                          ? (~next_quotient + 32'd1) : next_quotient;
                remainder <= remainder_negative
                           ? (~next_remainder[31:0] + 32'd1)
                           : next_remainder[31:0];
                busy         <= 1'b0;
                result_valid <= 1'b1;
            end
            else begin
                iteration_count <= iteration_count + 6'd1;
            end
        end
    end
end

endmodule
