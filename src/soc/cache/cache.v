

module cache #(
    parameter EXTERNAL_INVALIDATE = 1'b0
)(
    input          clk_g,
    input          resetn,

    // Optional coherent invalidation for instruction-cache users.  Existing
    // lab16 users keep this disabled through the default parameter.
    input          invalidate_valid,
    input  [31:0]  invalidate_addr,

    // CPU request
    input          valid,
    input          op,
    input  [ 7:0]  index,
    input  [19:0]  tag,
    input  [ 3:0]  offset,
    input  [ 3:0]  wstrb,
    input  [31:0]  wdata,

    // CPU response
    output        addr_ok,
    output        data_ok,
    output [31:0] rdata,
    output        rdata1_valid,
    output [31:0] rdata1,
    output        rdata2_valid,
    output [31:0] rdata2,
    output        rdata3_valid,
    output [31:0] rdata3,

    // Read request to lower memory
    output        rd_req,
    output [ 2:0] rd_type,
    output [31:0] rd_addr,
    input         rd_rdy,

    // Read response from lower memory
    input         ret_valid,
    input         ret_last,
    input  [31:0] ret_data,

    // Write request to lower memory
    output        wr_req,
    output [ 2:0] wr_type,
    output [31:0] wr_addr,
    output [ 3:0] wr_wstrb,
    output [127:0] wr_data,
    input         wr_rdy
);

    // Isolate this cache's wide metadata reset cone from the SoC-wide reset
    // net. Reset is held for multiple clocks by the top-level synchronizer,
    // so this local synchronous replica preserves reset behavior while giving
    // placement a nearby source for the valid and dirty banks.
    (* max_fanout = 64 *) reg cache_reset;
    always @(posedge clk_g) begin
        cache_reset <= !resetn;
    end

    // State machine
    localparam [2:0] IDLE       = 3'd0;
    localparam [2:0] LOOKUP     = 3'd1;
    localparam [2:0] WRITEBACK  = 3'd2;
    localparam [2:0] REFILL_REQ = 3'd3;
    localparam [2:0] REFILL     = 3'd4;
    localparam [2:0] RESP       = 3'd5;

    reg [2:0] state;

    // Tag arrays: 256 sets, two ways
    reg [19:0] tag_way0 [0:255];
    reg [19:0] tag_way1 [0:255];

    // One valid bit and one dirty bit per set per way
    reg [255:0] valid_way0;
    reg [255:0] valid_way1;
    reg [255:0] dirty_way0;
    reg [255:0] dirty_way1;

    // Saved CPU request
    reg         req_op_r;
    reg [ 7:0]  req_index_r;
    reg [19:0]  req_tag_r;
    reg [ 3:0]  req_offset_r;
    reg [ 3:0]  req_wstrb_r;
    reg [31:0]  req_wdata_r;

    reg [19:0] way0_tag_r;
    reg [19:0] way1_tag_r;

    wire [31:0] way0_bank0_r;
    wire [31:0] way0_bank1_r;
    wire [31:0] way0_bank2_r;
    wire [31:0] way0_bank3_r;

    wire [31:0] way1_bank0_r;
    wire [31:0] way1_bank1_r;
    wire [31:0] way1_bank2_r;
    wire [31:0] way1_bank3_r;

    reg way0_valid_r;
    reg way1_valid_r;
    reg way0_dirty_r;
    reg way1_dirty_r;

    // Refill state
    reg [1:0]  refill_cnt;
    reg [31:0] refill_line0_r;
    reg [31:0] refill_line1_r;
    reg [31:0] refill_line2_r;
    reg [31:0] refill_line3_r;

    // Pseudo-random replacement state
    reg [3:0] random_lfsr;

    // Saved victim information
    reg         replace_way_r;
    reg [19:0]  victim_tag_r;
    reg [127:0] victim_data_r;

    // Handshake events
    wire req_fire;
    wire wr_fire;
    wire rd_fire;

    // Lookup results
    wire way0_hit;
    wire way1_hit;
    wire cache_hit;
    wire cache_miss;

    // Hit data selection
    wire [31:0] way0_word;
    wire [31:0] way1_word;
    wire [31:0] hit_rdata;
    wire [31:0] way0_word1;
    wire [31:0] way1_word1;
    wire [31:0] hit_rdata1;
    wire [31:0] way0_word2;
    wire [31:0] way1_word2;
    wire [31:0] hit_rdata2;
    wire [31:0] way0_word3;
    wire [31:0] way1_word3;
    wire [31:0] hit_rdata3;
    wire [31:0] refill_rdata;
    wire [31:0] refill_rdata1;
    wire [31:0] refill_rdata2;
    wire [31:0] refill_rdata3;

    // Completed hit operations
    wire read_hit_done;
    wire write_hit_done;

    // Write-byte merge
    wire [31:0] write_mask;
    wire [31:0] merged_wdata;

    // Replacement selection
    wire         replace_way;
    wire         selected_victim_valid;
    wire         selected_victim_dirty;
    wire [19:0]  selected_victim_tag;
    wire [127:0] selected_victim_data;

    // Refill data selection
    wire        refill_target_word;
    wire [31:0] refill_data;
    wire [ 7:0] invalidate_index;
    wire [19:0] invalidate_tag;

    assign invalidate_index = invalidate_addr[11:4];
    assign invalidate_tag   = invalidate_addr[31:12];

    assign req_fire = valid && addr_ok;

    assign way0_hit = way0_valid_r &&
                      way0_tag_r == req_tag_r;

    assign way1_hit = way1_valid_r &&
                      way1_tag_r == req_tag_r;

    assign cache_hit = way0_hit || way1_hit;

    assign cache_miss =
        state == LOOKUP &&
        !cache_hit;

    assign way0_word =
        req_offset_r[3:2] == 2'b00 ? way0_bank0_r :
        req_offset_r[3:2] == 2'b01 ? way0_bank1_r :
        req_offset_r[3:2] == 2'b10 ? way0_bank2_r :
                                     way0_bank3_r;

    assign way1_word =
        req_offset_r[3:2] == 2'b00 ? way1_bank0_r :
        req_offset_r[3:2] == 2'b01 ? way1_bank1_r :
        req_offset_r[3:2] == 2'b10 ? way1_bank2_r :
                                     way1_bank3_r;

    assign hit_rdata = way0_hit ? way0_word
                                : way1_word;

    // All four words of the selected cache line are already available after
    // lookup. Expose the following word as a second instruction result.
    assign way0_word1 =
        req_offset_r[3:2] == 2'b00 ? way0_bank1_r :
        req_offset_r[3:2] == 2'b01 ? way0_bank2_r :
        req_offset_r[3:2] == 2'b10 ? way0_bank3_r :
                                     32'b0;

    assign way1_word1 =
        req_offset_r[3:2] == 2'b00 ? way1_bank1_r :
        req_offset_r[3:2] == 2'b01 ? way1_bank2_r :
        req_offset_r[3:2] == 2'b10 ? way1_bank3_r :
                                     32'b0;

    assign hit_rdata1 = way0_hit ? way0_word1
                                 : way1_word1;

    assign way0_word2 =
        req_offset_r[3:2] == 2'b00 ? way0_bank2_r :
        req_offset_r[3:2] == 2'b01 ? way0_bank3_r :
                                     32'b0;

    assign way1_word2 =
        req_offset_r[3:2] == 2'b00 ? way1_bank2_r :
        req_offset_r[3:2] == 2'b01 ? way1_bank3_r :
                                     32'b0;

    assign hit_rdata2 = way0_hit ? way0_word2
                                 : way1_word2;

    assign way0_word3 =
        req_offset_r[3:2] == 2'b00 ? way0_bank3_r :
                                     32'b0;

    assign way1_word3 =
        req_offset_r[3:2] == 2'b00 ? way1_bank3_r :
                                     32'b0;

    assign hit_rdata3 = way0_hit ? way0_word3
                                 : way1_word3;

    assign read_hit_done =
        state == LOOKUP &&
        !req_op_r &&
        cache_hit;

    assign write_hit_done =
        state == LOOKUP &&
        req_op_r &&
        cache_hit;

    assign write_mask = {
        {8{req_wstrb_r[3]}},
        {8{req_wstrb_r[2]}},
        {8{req_wstrb_r[1]}},
        {8{req_wstrb_r[0]}}
    };

    assign merged_wdata =
        (hit_rdata   & ~write_mask) |
        (req_wdata_r &  write_mask);

    // Keep each data bank as one explicit synchronous read port plus one
    // explicit write port. This matches the FPGA block-RAM hardware model and
    // avoids describing the same memory through several procedural writes.
    wire [3:0] way0_hit_bank_we;
    wire [3:0] way1_hit_bank_we;
    wire [3:0] way0_refill_bank_we;
    wire [3:0] way1_refill_bank_we;
    wire [3:0] way0_bank_we;
    wire [3:0] way1_bank_we;
    wire [31:0] bank_write_data;

    assign way0_hit_bank_we = write_hit_done && way0_hit
                            ? (4'b0001 << req_offset_r[3:2]) : 4'b0000;
    assign way1_hit_bank_we = write_hit_done && way1_hit
                            ? (4'b0001 << req_offset_r[3:2]) : 4'b0000;
    assign way0_refill_bank_we =
        (state == REFILL) && ret_valid && !replace_way_r
        ? (4'b0001 << refill_cnt) : 4'b0000;
    assign way1_refill_bank_we =
        (state == REFILL) && ret_valid && replace_way_r
        ? (4'b0001 << refill_cnt) : 4'b0000;
    assign way0_bank_we = way0_hit_bank_we | way0_refill_bank_we;
    assign way1_bank_we = way1_hit_bank_we | way1_refill_bank_we;
    assign bank_write_data = write_hit_done ? merged_wdata : refill_data;

    cache_data_bank u_data_way0_bank0 (
        .clk        (clk_g),
        .read_en    (req_fire),
        .read_addr  (index),
        .read_data  (way0_bank0_r),
        .write_en   (way0_bank_we[0]),
        .write_addr (req_index_r),
        .write_data (bank_write_data)
    );

    cache_data_bank u_data_way0_bank1 (
        .clk(clk_g), .read_en(req_fire), .read_addr(index),
        .read_data(way0_bank1_r), .write_en(way0_bank_we[1]),
        .write_addr(req_index_r), .write_data(bank_write_data)
    );
    cache_data_bank u_data_way0_bank2 (
        .clk(clk_g), .read_en(req_fire), .read_addr(index),
        .read_data(way0_bank2_r), .write_en(way0_bank_we[2]),
        .write_addr(req_index_r), .write_data(bank_write_data)
    );
    cache_data_bank u_data_way0_bank3 (
        .clk(clk_g), .read_en(req_fire), .read_addr(index),
        .read_data(way0_bank3_r), .write_en(way0_bank_we[3]),
        .write_addr(req_index_r), .write_data(bank_write_data)
    );
    cache_data_bank u_data_way1_bank0 (
        .clk(clk_g), .read_en(req_fire), .read_addr(index),
        .read_data(way1_bank0_r), .write_en(way1_bank_we[0]),
        .write_addr(req_index_r), .write_data(bank_write_data)
    );
    cache_data_bank u_data_way1_bank1 (
        .clk(clk_g), .read_en(req_fire), .read_addr(index),
        .read_data(way1_bank1_r), .write_en(way1_bank_we[1]),
        .write_addr(req_index_r), .write_data(bank_write_data)
    );
    cache_data_bank u_data_way1_bank2 (
        .clk(clk_g), .read_en(req_fire), .read_addr(index),
        .read_data(way1_bank2_r), .write_en(way1_bank_we[2]),
        .write_addr(req_index_r), .write_data(bank_write_data)
    );
    cache_data_bank u_data_way1_bank3 (
        .clk(clk_g), .read_en(req_fire), .read_addr(index),
        .read_data(way1_bank3_r), .write_en(way1_bank_we[3]),
        .write_addr(req_index_r), .write_data(bank_write_data)
    );


    always @(posedge clk_g) begin
        if (!resetn) begin
            state <= IDLE;
        end
        else begin
            case (state)
                IDLE: begin
                    if (req_fire)
                        state <= LOOKUP;
                end

                LOOKUP: begin
                    if (read_hit_done || write_hit_done) begin
                        state <= IDLE;
                    end
                    else if (cache_miss) begin
                        if (selected_victim_valid &&
                            selected_victim_dirty)
                            state <= WRITEBACK;
                        else
                            state <= REFILL_REQ;
                    end
                end
                WRITEBACK: begin
                    if (wr_fire)
                        state <= REFILL_REQ;
                end

                REFILL_REQ: begin
                    if (rd_fire)
                        state <= REFILL;
                end

                REFILL: begin
                    if (ret_valid && ret_last)
                        state <= RESP;
                end

                RESP: begin
                    state <= IDLE;
                end
                default: begin
                    state <= IDLE;
                end
            endcase
        end
    end

    always @(posedge clk_g) begin
        if (!resetn) begin
            refill_cnt <= 2'b00;
        end
        else if (rd_fire) begin
            refill_cnt <= 2'b00;
        end
        else if (state == REFILL && ret_valid) begin
            refill_cnt <= refill_cnt + 2'b01;
        end
    end

    always @(posedge clk_g) begin
        if (!resetn) begin
            random_lfsr <= 4'b0001;
        end
        else if (cache_miss) begin
            random_lfsr <= {
                random_lfsr[2:0],
                random_lfsr[3] ^ random_lfsr[2]
            };
        end
    end

    assign replace_way =
        !way0_valid_r ? 1'b0 :
        !way1_valid_r ? 1'b1 :
                        random_lfsr[0];

    assign selected_victim_valid =
        replace_way ? way1_valid_r : way0_valid_r;

    assign selected_victim_dirty =
        replace_way ? way1_dirty_r : way0_dirty_r;

    assign selected_victim_tag =
        replace_way ? way1_tag_r : way0_tag_r;

    assign selected_victim_data =
        replace_way
        ? {
            way1_bank3_r,
            way1_bank2_r,
            way1_bank1_r,
            way1_bank0_r
          }
        : {
            way0_bank3_r,
            way0_bank2_r,
            way0_bank1_r,
            way0_bank0_r
          };

    // CPU-side response
    assign addr_ok = state == IDLE;
    assign data_ok =
        read_hit_done  ||
        write_hit_done ||
        state == RESP;

    assign refill_rdata =
        req_offset_r[3:2] == 2'b00 ? refill_line0_r :
        req_offset_r[3:2] == 2'b01 ? refill_line1_r :
        req_offset_r[3:2] == 2'b10 ? refill_line2_r :
                                     refill_line3_r;
    assign refill_rdata1 =
        req_offset_r[3:2] == 2'b00 ? refill_line1_r :
        req_offset_r[3:2] == 2'b01 ? refill_line2_r :
        req_offset_r[3:2] == 2'b10 ? refill_line3_r :
                                     32'b0;
    assign refill_rdata2 =
        req_offset_r[3:2] == 2'b00 ? refill_line2_r :
        req_offset_r[3:2] == 2'b01 ? refill_line3_r :
                                     32'b0;
    assign refill_rdata3 =
        req_offset_r[3:2] == 2'b00 ? refill_line3_r :
                                     32'b0;

    assign rdata =
        state == RESP ? refill_rdata
                      : hit_rdata;

    // Return every following word that remains in the same 16-byte line.
    // IF requests the next line separately; no second cache lookup is needed
    // for the other words already present in these four bank outputs.
    assign rdata1_valid = data_ok && !req_op_r &&
                          req_offset_r[3:2] != 2'b11;
    assign rdata1 = state == RESP ? refill_rdata1
                                  : hit_rdata1;
    assign rdata2_valid = data_ok && !req_op_r &&
                          req_offset_r[3:2] <= 2'b01;
    assign rdata2 = state == RESP ? refill_rdata2
                                  : hit_rdata2;
    assign rdata3_valid = data_ok && !req_op_r &&
                          req_offset_r[3:2] == 2'b00;
    assign rdata3 = state == RESP ? refill_rdata3
                                  : hit_rdata3;

    assign rd_req  = state == REFILL_REQ;
    assign rd_type = 3'b100;
    assign rd_addr = {
        req_tag_r,
        req_index_r,
        4'b0000
    };

    assign wr_req   = state == WRITEBACK;
    assign wr_type  = 3'b100;
    assign wr_addr  = {
        victim_tag_r,
        req_index_r,
        4'b0000
    };
    assign wr_wstrb = 4'b1111;
    assign wr_data  = victim_data_r;

    assign wr_fire = wr_req && wr_rdy;

    assign rd_fire = rd_req && rd_rdy;

    assign refill_target_word = refill_cnt == req_offset_r[3:2];

    assign refill_data =
        req_op_r && refill_target_word
        ? (
            (ret_data   & ~write_mask) |
            (req_wdata_r & write_mask)
          )
        : ret_data;


    always @(posedge clk_g) begin
        if (cache_reset) begin
            valid_way0 <= 256'b0;
            valid_way1 <= 256'b0;
            dirty_way0 <= 256'b0;
            dirty_way1 <= 256'b0;
            refill_line0_r <= 32'b0;
            refill_line1_r <= 32'b0;
            refill_line2_r <= 32'b0;
            refill_line3_r <= 32'b0;
        end
        else begin
            if (req_fire) begin
                // Save the CPU request
                req_op_r     <= op;
                req_index_r  <= index;
                req_tag_r    <= tag;
                req_offset_r <= offset;
                req_wstrb_r  <= wstrb;
                req_wdata_r  <= wdata;

                // Read metadata of both ways
                way0_tag_r   <= tag_way0[index];
                way1_tag_r   <= tag_way1[index];
                way0_valid_r <= valid_way0[index];
                way1_valid_r <= valid_way1[index];
                way0_dirty_r <= dirty_way0[index];
                way1_dirty_r <= dirty_way1[index];

            end
            if (write_hit_done) begin
                if (way0_hit) begin
                    dirty_way0[req_index_r] <= 1'b1;
                end
                else if (way1_hit) begin
                    dirty_way1[req_index_r] <= 1'b1;
                end
            end
            if (cache_miss) begin
                replace_way_r  <= replace_way;
                victim_tag_r   <= selected_victim_tag;
                victim_data_r  <= selected_victim_data;
            end
            if (state == REFILL && ret_valid) begin
                case (refill_cnt)
                    2'b00: refill_line0_r <= refill_data;
                    2'b01: refill_line1_r <= refill_data;
                    2'b10: refill_line2_r <= refill_data;
                    2'b11: refill_line3_r <= refill_data;
                endcase

                if (ret_last) begin
                    if (!replace_way_r) begin
                        tag_way0[req_index_r]   <= req_tag_r;
                        valid_way0[req_index_r] <= 1'b1;
                        dirty_way0[req_index_r] <= req_op_r;
                    end
                    else begin
                        tag_way1[req_index_r]   <= req_tag_r;
                        valid_way1[req_index_r] <= 1'b1;
                        dirty_way1[req_index_r] <= req_op_r;
                    end
                end
            end

            // Keep instruction fetch coherent with Monitor writes to
            // BaseRAM.  This block is deliberately last so invalidation wins
            // if a refill and a matching write complete on the same edge.
            if (EXTERNAL_INVALIDATE && invalidate_valid) begin
                if (valid_way0[invalidate_index] &&
                    tag_way0[invalidate_index] == invalidate_tag) begin
                    valid_way0[invalidate_index] <= 1'b0;
                    dirty_way0[invalidate_index] <= 1'b0;
                end
                if (valid_way1[invalidate_index] &&
                    tag_way1[invalidate_index] == invalidate_tag) begin
                    valid_way1[invalidate_index] <= 1'b0;
                    dirty_way1[invalidate_index] <= 1'b0;
                end
            end
        end
    end
endmodule


// 256 x 32 simple dual-port synchronous RAM. Keeping this small wrapper close
// to the cache makes the intended FPGA memory structure unambiguous to Vivado.
module cache_data_bank (
    input             clk,
    input             read_en,
    input      [ 7:0] read_addr,
    output reg [31:0] read_data,
    input             write_en,
    input      [ 7:0] write_addr,
    input      [31:0] write_data
);

    (* ram_style = "block" *) reg [31:0] mem [0:255];

    always @(posedge clk) begin
        if (read_en)
            read_data <= mem[read_addr];
    end

    always @(posedge clk) begin
        if (write_en)
            mem[write_addr] <= write_data;
    end

endmodule
