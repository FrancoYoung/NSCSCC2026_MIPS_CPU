`default_nettype none

// Small generic write-through read cache for the complete 4 MiB ExtRAM.
//
// Two ways allow two independent streams with identical low address bits to
// coexist. Physical read completions allocate a word. Any store invalidates
// the matching cached word, so byte writes and full-word writes are equally
// safe without putting store data on the cache write path. No program address,
// register number, loop bound, or data layout is part of the policy.
module ext_word_cache #(
    parameter INDEX_BITS = 7
) (
    input  wire        clk,
    input  wire        reset,

    input  wire [31:0] lookup_addr,
    output wire        lookup_hit,
    output wire [31:0] lookup_data,

    input  wire        fill_valid,
    input  wire [31:0] fill_addr,
    input  wire [31:0] fill_data,

    input  wire        invalidate_valid,
    input  wire [31:0] invalidate_addr
);
    localparam SETS = 1 << INDEX_BITS;
    localparam TAG_BITS = 22 - INDEX_BITS - 2;

    wire lookup_eligible;
    wire fill_eligible;
    wire invalidate_eligible;
    wire [INDEX_BITS-1:0] lookup_index;
    wire [INDEX_BITS-1:0] fill_index;
    wire [INDEX_BITS-1:0] invalidate_index;
    wire [TAG_BITS-1:0] lookup_tag;
    wire [TAG_BITS-1:0] fill_tag;
    wire [TAG_BITS-1:0] invalidate_tag;

    assign lookup_eligible = lookup_addr[31:22] == 10'h201;
    assign fill_eligible = fill_addr[31:22] == 10'h201;
    assign invalidate_eligible = invalidate_addr[31:22] == 10'h201;
    assign lookup_index = lookup_addr[INDEX_BITS+1:2];
    assign fill_index = fill_addr[INDEX_BITS+1:2];
    assign invalidate_index = invalidate_addr[INDEX_BITS+1:2];
    assign lookup_tag = lookup_addr[21:INDEX_BITS+2];
    assign fill_tag = fill_addr[21:INDEX_BITS+2];
    assign invalidate_tag = invalidate_addr[21:INDEX_BITS+2];

    (* ram_style = "distributed" *)
    reg [31:0] data_way0 [0:SETS-1];
    (* ram_style = "distributed" *)
    reg [31:0] data_way1 [0:SETS-1];
    (* ram_style = "distributed" *)
    reg [TAG_BITS-1:0] tag_way0 [0:SETS-1];
    (* ram_style = "distributed" *)
    reg [TAG_BITS-1:0] tag_way1 [0:SETS-1];
    reg [SETS-1:0] valid_way0;
    reg [SETS-1:0] valid_way1;
    reg [SETS-1:0] replace_way;

    wire lookup_hit0;
    wire lookup_hit1;
    wire invalidate_hit0;
    wire invalidate_hit1;
    wire fill_select_way1;

    assign lookup_hit0 = lookup_eligible && valid_way0[lookup_index] &&
                         (tag_way0[lookup_index] == lookup_tag);
    assign lookup_hit1 = lookup_eligible && valid_way1[lookup_index] &&
                         (tag_way1[lookup_index] == lookup_tag);
    assign lookup_hit = lookup_hit0 || lookup_hit1;
    assign lookup_data = lookup_hit0 ? data_way0[lookup_index]
                                     : data_way1[lookup_index];

    assign invalidate_hit0 = valid_way0[invalidate_index] &&
                             (tag_way0[invalidate_index] == invalidate_tag);
    assign invalidate_hit1 = valid_way1[invalidate_index] &&
                             (tag_way1[invalidate_index] == invalidate_tag);
    // Only one data read may be outstanding, and a cache hit never launches
    // a physical fill.  Therefore an arriving fill is necessarily a miss;
    // re-reading both distributed tag ways to rediscover that fact only adds
    // a long asynchronous tag-compare path to every data-bank write enable.
    // Prefer an invalid way, otherwise use the ordinary round-robin bit.
    assign fill_select_way1 = valid_way0[fill_index] &&
                              (!valid_way1[fill_index] ||
                               replace_way[fill_index]);

    always @(posedge clk) begin
        if (reset) begin
            valid_way0 <= {SETS{1'b0}};
            valid_way1 <= {SETS{1'b0}};
            replace_way <= {SETS{1'b0}};
        end
        else if (invalidate_valid && invalidate_eligible) begin
            if (invalidate_hit0)
                valid_way0[invalidate_index] <= 1'b0;
            if (invalidate_hit1)
                valid_way1[invalidate_index] <= 1'b0;
        end
        else if (fill_valid && fill_eligible) begin
            if (fill_select_way1) begin
                data_way1[fill_index] <= fill_data;
                tag_way1[fill_index] <= fill_tag;
                valid_way1[fill_index] <= 1'b1;
                replace_way[fill_index] <= 1'b0;
            end
            else begin
                data_way0[fill_index] <= fill_data;
                tag_way0[fill_index] <= fill_tag;
                valid_way0[fill_index] <= 1'b1;
                replace_way[fill_index] <= 1'b1;
            end
        end
    end

endmodule

`default_nettype wire
