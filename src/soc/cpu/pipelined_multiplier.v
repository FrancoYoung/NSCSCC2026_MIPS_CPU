`timescale 1ns / 1ps

module pipelined_multiplier #(
    // The EXE stage already registers both source operands.  In the fast mode
    // the DSP product is therefore captured directly into the result register,
    // removing a redundant operand-register cycle.  Set this parameter to 0
    // to recover the original two-cycle implementation for A/B verification.
    parameter FAST_ONE_STAGE = 1'b1
)(
    input         clk,
    input         reset,
    input         start,
    input         signed_mode,
    input  [31:0] multiplicand,
    input  [31:0] multiplier,
    input         result_accept,
    output        busy,
    output        result_valid,
    output [63:0] result
);

generate
if (FAST_ONE_STAGE) begin : gen_fast_one_stage
    wire signed [32:0] operand_a_comb;
    wire signed [32:0] operand_b_comb;
    (* use_dsp = "yes" *) wire signed [65:0] product_comb;
    reg         result_valid_r;
    reg  [63:0] result_r;

    assign operand_a_comb = signed_mode ? {multiplicand[31], multiplicand}
                                        : {1'b0, multiplicand};
    assign operand_b_comb = signed_mode ? {multiplier[31], multiplier}
                                        : {1'b0, multiplier};
    assign product_comb = operand_a_comb * operand_b_comb;

    // A request is accepted on this edge and its registered result is visible
    // in the following cycle.  result_valid/result keep the existing
    // back-pressure contract until result_accept is asserted.
    always @(posedge clk) begin
        if (reset) begin
            result_valid_r <= 1'b0;
            result_r       <= 64'b0;
        end
        else begin
            if (result_valid_r && result_accept)
                result_valid_r <= 1'b0;

            if (start && !result_valid_r) begin
                result_r       <= product_comb[63:0];
                result_valid_r <= 1'b1;
            end
        end
    end

    // The fast implementation finishes at the same edge on which it accepts
    // start, so there is no separate busy-only state.
    assign busy         = 1'b0;
    assign result_valid = result_valid_r;
    assign result       = result_r;
end
else begin : gen_legacy_two_stage
    reg signed [32:0] operand_a;
    reg signed [32:0] operand_b;
    (* use_dsp = "yes" *) wire signed [65:0] product_comb;
    reg         busy_r;
    reg         result_valid_r;
    reg  [63:0] result_r;

    assign product_comb = operand_a * operand_b;

    always @(posedge clk) begin
        if (reset) begin
            operand_a     <= 33'sb0;
            operand_b     <= 33'sb0;
            busy_r        <= 1'b0;
            result_valid_r <= 1'b0;
            result_r      <= 64'b0;
        end
        else begin
            if (result_valid_r && result_accept)
                result_valid_r <= 1'b0;

            if (start && !busy_r && !result_valid_r) begin
                operand_a <= signed_mode ? {multiplicand[31], multiplicand}
                                         : {1'b0, multiplicand};
                operand_b <= signed_mode ? {multiplier[31], multiplier}
                                         : {1'b0, multiplier};
                busy_r <= 1'b1;
            end
            else if (busy_r) begin
                result_r       <= product_comb[63:0];
                busy_r         <= 1'b0;
                result_valid_r <= 1'b1;
            end
        end
    end

    assign busy         = busy_r;
    assign result_valid = result_valid_r;
    assign result       = result_r;
end
endgenerate

endmodule
