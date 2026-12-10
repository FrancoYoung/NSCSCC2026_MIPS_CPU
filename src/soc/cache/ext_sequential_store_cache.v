`default_nettype none

// Generic 64 KiB write-through cache for sequential full-word ExtRAM stores.
//
// Each 512-byte row records a physical tag and the length of its contiguous
// valid prefix. A stream beginning at column zero can therefore become cached
// without a valid bit for every word. Loads may hit any previously written
// prefix; byte/half-word stores invalidate the affected row. The policy uses
// only observed addresses and strobes and is independent of software layout.
module ext_sequential_store_cache #(
    parameter WORD_INDEX_BITS = 14,
    parameter LINE_WORD_BITS  = 7
) (
    input  wire        clk,
    input  wire        reset,

    input  wire [31:0] lookup_addr,
    output wire        lookup_hit,
    input  wire        lookup_read_enable,
    output reg  [31:0] lookup_data,
    input  wire        early_lookup_valid,
    input  wire [31:0] early_lookup_addr,
    output wire        early_lookup_hit,

    input  wire        fill_valid,
    input  wire [31:0] fill_addr,
    input  wire [31:0] fill_data,

    input  wire        store_valid,
    input  wire [31:0] store_addr,
    input  wire [31:0] store_data,
    input  wire [ 3:0] store_wstrb_n
);
    localparam WORDS = 1 << WORD_INDEX_BITS;
    localparam ROW_INDEX_BITS = WORD_INDEX_BITS - LINE_WORD_BITS;
    localparam ROWS = 1 << ROW_INDEX_BITS;
    localparam TAG_BITS = 22 - WORD_INDEX_BITS - 2;

    wire lookup_eligible;
    wire early_lookup_eligible;
    wire store_eligible;
    wire [WORD_INDEX_BITS-1:0] lookup_index;
    wire [WORD_INDEX_BITS-1:0] early_lookup_index;
    wire [WORD_INDEX_BITS-1:0] store_index;
    wire [ROW_INDEX_BITS-1:0] lookup_row;
    wire [ROW_INDEX_BITS-1:0] early_lookup_row;
    wire [ROW_INDEX_BITS-1:0] store_row;
    wire [LINE_WORD_BITS-1:0] lookup_column;
    wire [LINE_WORD_BITS-1:0] early_lookup_column;
    wire [LINE_WORD_BITS-1:0] store_column;
    wire [LINE_WORD_BITS:0] lookup_column_ext;
    wire [LINE_WORD_BITS:0] early_lookup_column_ext;
    wire [LINE_WORD_BITS:0] store_column_ext;
    wire [TAG_BITS-1:0] lookup_tag;
    wire [TAG_BITS-1:0] early_lookup_tag;
    wire [TAG_BITS-1:0] store_tag;
    wire store_full_word;
    wire store_row_match;
    wire store_is_contiguous;
    wire store_starts_row;
    wire store_cacheable;
    wire store_invalidates_row;

    (* ram_style = "block" *)
    reg [31:0] data_array [0:WORDS-1];
    reg [ROWS-1:0] row_valid;
    reg [TAG_BITS-1:0] row_tag [0:ROWS-1];
    reg [LINE_WORD_BITS:0] row_prefix [0:ROWS-1];
    reg previous_store_valid;
    reg [19:0] previous_store_word;
    reg data_write_pending;
    reg [WORD_INDEX_BITS-1:0] pending_write_index;
    reg [31:0] pending_write_data;
    reg row_update_pending;
    reg [ROW_INDEX_BITS-1:0] pending_store_row;
    reg [LINE_WORD_BITS-1:0] pending_store_column;
    reg [TAG_BITS-1:0] pending_store_tag;
    reg pending_store_full_word;
    reg pending_store_starts_row;

    assign lookup_eligible = lookup_addr[31:22] == 10'h201;
    assign early_lookup_eligible = early_lookup_addr[31:22] == 10'h201;
    assign store_eligible = store_addr[31:22] == 10'h201;
    assign lookup_index = lookup_addr[WORD_INDEX_BITS+1:2];
    assign early_lookup_index = early_lookup_addr[WORD_INDEX_BITS+1:2];
    assign store_index = store_addr[WORD_INDEX_BITS+1:2];
    assign lookup_column = lookup_index[LINE_WORD_BITS-1:0];
    assign early_lookup_column = early_lookup_index[LINE_WORD_BITS-1:0];
    assign store_column = store_index[LINE_WORD_BITS-1:0];
    assign lookup_row = lookup_index[WORD_INDEX_BITS-1:LINE_WORD_BITS];
    assign early_lookup_row =
        early_lookup_index[WORD_INDEX_BITS-1:LINE_WORD_BITS];
    assign store_row = store_index[WORD_INDEX_BITS-1:LINE_WORD_BITS];
    assign lookup_column_ext = {1'b0, lookup_column};
    assign early_lookup_column_ext = {1'b0, early_lookup_column};
    assign store_column_ext = {1'b0, store_column};
    assign lookup_tag = lookup_addr[21:WORD_INDEX_BITS+2];
    assign early_lookup_tag = early_lookup_addr[21:WORD_INDEX_BITS+2];
    assign store_tag = store_addr[21:WORD_INDEX_BITS+2];
    assign store_full_word = store_wstrb_n == 4'b0000;
    assign store_row_match = (row_valid[store_row] &&
                              (row_tag[store_row] == store_tag)) ||
                             (row_update_pending &&
                              pending_store_starts_row &&
                              (pending_store_row == store_row) &&
                              (pending_store_tag == store_tag));
    assign store_is_contiguous = previous_store_valid &&
                                 (store_addr[21:2] ==
                                  previous_store_word + 20'd1);
    // Empty rows are admitted immediately. Replacing a live row requires
    // seeing a naturally aligned continuation of a store stream; isolated
    // random stores therefore cannot evict an entire useful row.
    assign store_starts_row = !store_row_match &&
                              store_column == {LINE_WORD_BITS{1'b0}} &&
                              (!row_valid[store_row] ||
                               store_is_contiguous);
    assign store_cacheable = store_full_word &&
                             (store_row_match || store_starts_row);
    assign store_invalidates_row = !store_full_word && store_row_match;


    wire lookup_metadata_hit;
    wire early_lookup_metadata_hit;
    assign lookup_metadata_hit = row_valid[lookup_row] &&
                                 (row_tag[lookup_row] == lookup_tag) &&
                                 (lookup_column_ext < row_prefix[lookup_row]);
    assign early_lookup_metadata_hit = row_valid[early_lookup_row] &&
                                 (row_tag[early_lookup_row] == early_lookup_tag) &&
                                 (early_lookup_column_ext <
                                  row_prefix[early_lookup_row]);
    assign lookup_hit = !row_update_pending && lookup_eligible &&
                        lookup_metadata_hit;
    assign early_lookup_hit = !row_update_pending &&
                              early_lookup_eligible &&
                              early_lookup_metadata_hit;

    // One synchronous read port and one synchronous write port infer a simple
    // dual-port RAMB structure. The pending response bit in the top level is
    // the authority for consuming lookup_data.
    always @(posedge clk) begin
        lookup_data <= data_array[early_lookup_valid
                                ? early_lookup_index : lookup_index];
    end

    always @(posedge clk) begin
        if (data_write_pending)
            data_array[pending_write_index] <= pending_write_data;
    end

    // Register the store before it reaches the wide BRAM write port. Physical
    // read fills are handled by the small generic cache; this structure learns
    // only from observed sequential writes.
    always @(posedge clk) begin
        if (reset) begin
            data_write_pending <= 1'b0;
            row_update_pending <= 1'b0;
            previous_store_valid <= 1'b0;
        end
        else begin
            data_write_pending <= store_valid && store_eligible &&
                                  store_cacheable;
            row_update_pending <= store_valid && store_eligible &&
                                  (store_cacheable ||
                                   store_invalidates_row);
            if (store_valid) begin
                previous_store_valid <= store_eligible && store_full_word;
                previous_store_word <= store_addr[21:2];
            end
        end
        pending_write_index <= store_index;
        pending_write_data <= store_data;
        pending_store_row <= store_row;
        pending_store_column <= store_column;
        pending_store_tag <= store_tag;
        pending_store_full_word <= store_full_word;
        pending_store_starts_row <= store_starts_row;
    end

    always @(posedge clk) begin
        if (reset) begin
            row_valid <= {ROWS{1'b0}};
        end
        else if (row_update_pending) begin
            if (!pending_store_full_word) begin
                if (row_valid[pending_store_row] &&
                    (row_tag[pending_store_row] == pending_store_tag))
                    row_valid[pending_store_row] <= 1'b0;
            end
            else if (pending_store_starts_row) begin
                row_valid[pending_store_row] <= 1'b1;
                row_tag[pending_store_row] <= pending_store_tag;
                row_prefix[pending_store_row] <=
                    {{LINE_WORD_BITS{1'b0}}, 1'b1};
            end
            else if ({1'b0, pending_store_column} ==
                     row_prefix[pending_store_row]) begin
                row_prefix[pending_store_row] <=
                    row_prefix[pending_store_row] +
                    {{LINE_WORD_BITS{1'b0}}, 1'b1};
            end
        end
    end

endmodule

`default_nettype wire
