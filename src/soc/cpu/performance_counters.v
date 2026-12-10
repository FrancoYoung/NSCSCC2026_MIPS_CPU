`timescale 1ns / 1ps

module performance_counters #(
    parameter FULL_COUNTERS = 1'b1
)(
    input         clk,
    input         reset,
    input         retire0,
    input         retire1,
    input         issue0,
    input         issue1,
    input         frontend_starve,
    input         load_stall,
    input         divide_busy,
    input         branch_taken,
    input         icache_access,
    input         icache_miss,
    output reg [63:0] cycle_count,
    output reg [63:0] retired_inst_count,
    output reg [63:0] single_issue_count,
    output reg [63:0] dual_issue_count,
    output reg [63:0] frontend_starve_count,
    output reg [63:0] load_stall_count,
    output reg [63:0] divide_busy_count,
    output reg [63:0] branch_taken_count,
    output reg [63:0] icache_access_count,
    output reg [63:0] icache_miss_count
);

wire [1:0] retire_increment;
assign retire_increment = {1'b0, retire0} + {1'b0, retire1};

always @(posedge clk) begin
    if (reset) begin
        cycle_count           <= 64'b0;
        retired_inst_count    <= 64'b0;
        single_issue_count    <= 64'b0;
        dual_issue_count      <= 64'b0;
        frontend_starve_count <= 64'b0;
        load_stall_count      <= 64'b0;
        divide_busy_count     <= 64'b0;
        branch_taken_count    <= 64'b0;
        icache_access_count   <= 64'b0;
        icache_miss_count     <= 64'b0;
    end
    else begin
        cycle_count <= cycle_count + 64'd1;
        if (retire_increment != 2'b00)
            retired_inst_count <= retired_inst_count + retire_increment;
        if (issue0 && issue1)
            dual_issue_count <= dual_issue_count + 64'd1;
        if (FULL_COUNTERS) begin
            if (issue0 && !issue1)
                single_issue_count <= single_issue_count + 64'd1;
            if (frontend_starve)
                frontend_starve_count <= frontend_starve_count + 64'd1;
            if (load_stall)
                load_stall_count <= load_stall_count + 64'd1;
            if (divide_busy)
                divide_busy_count <= divide_busy_count + 64'd1;
            if (branch_taken)
                branch_taken_count <= branch_taken_count + 64'd1;
            if (icache_access)
                icache_access_count <= icache_access_count + 64'd1;
            if (icache_miss)
                icache_miss_count <= icache_miss_count + 64'd1;
        end
    end
end

endmodule
