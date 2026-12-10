`include "mycpu.h"

module if_stage(
    input                          clk            ,
    input                          reset          ,
    //allwoin
    input                          ds_allowin     ,
    input                          ds_pair_pop_extra,
    //brbus
    input  [`BR_BUS_WD       -1:0] br_bus         ,
    //to ds
    output                         fs_to_ds_valid ,
    output [`FS_TO_DS_BUS_WD -1:0] fs_to_ds_bus   ,
    // instruction request/response interface
    output        inst_req_valid,
    output [31:0] inst_req_addr ,
    input         inst_addr_ok  ,
    input         inst_data_ok  ,
    input  [31:0] inst_rdata    ,
    input         inst_rdata1_valid,
    input  [31:0] inst_rdata1,
    input         inst_rdata2_valid,
    input  [31:0] inst_rdata2,
    input         inst_rdata3_valid,
    input  [31:0] inst_rdata3,
    // A completed CPU data write may replace instructions in BaseRAM.
    // Keep the IF-local loop buffer coherent with the ordinary I-cache.
    input         inst_invalidate_valid,
    input  [31:0] inst_invalidate_addr
);

// Eight-entry fetch FIFO. IF2/IF3 remain the two entries visible to ID, while
// the other entries absorb complete four-word I-cache-line responses.
reg  [3:0]  queue_count;
reg  [31:0] queue_inst [0:7];
reg  [31:0] queue_pc   [0:7];
reg  [2:0]  queue_head;
wire        if2_valid;
wire        if2_ready_go;
// A circular head pointer keeps the ID consume event off the 256-bit FIFO
// storage bank. Popping an instruction updates only head/count; response data
// is written at the tail and never shifted between physical entries.
(* keep = "true", max_fanout = 16 *) wire if2_fire_ctrl;
wire        if3_valid;

// Address request waiting for addr_ok.
reg         req_valid;
reg  [31:0] req_pc;

// Request accepted by the instruction memory, waiting for data_ok.
reg         fetch_outstanding;
reg  [31:0] fetch_outstanding_pc;
reg         drop_outstanding;
reg         keep_only_first_outstanding;
reg         fetch_outstanding_loop_fill;

wire        request_fire;
wire        response_fire;
wire        response_capture;
wire        response_enqueue;
wire        can_create_request;
wire [3:0]  response_word_count;
wire [4:0]  queue_count_after_response;
wire        queue_has_four_free_entries;

wire         br_delay_slot_ready;
wire         br_delay_slot_available;
(* keep = "true", max_fanout = 8 *) wire br_taken;
wire [ 31:0] br_target;
assign {br_delay_slot_ready,br_taken,br_target} = br_bus;

wire [31:0] if2_inst;
wire [31:0] if2_pc;
wire [31:0] if3_inst;
wire [31:0] if3_pc;
wire [2:0]  queue_head_next;
wire [2:0]  queue_tail;
wire [2:0]  queue_tail_next;
wire [2:0]  queue_tail_next2;
wire [2:0]  queue_tail_next3;
reg  [31:0] fetch_pc;
reg         redirect_pending;
reg  [31:0] redirect_pc;

// IF-local backward-branch recognition. The branch kind and target are derived
// from registered FIFO contents, so no new decode/target metadata crosses
// from ID into this stage.
wire        if_local_exact_loop;
wire [31:0] if_local_loop_target;
wire        if_local_loop_issue;
reg         loop_cache_valid;
reg  [31:0] loop_cache_pc;
reg  [31:0] loop_cache_next_pc;
reg  [2:0]  loop_cache_count;
reg  [31:0] loop_cache_inst0;
reg  [31:0] loop_cache_inst1;
reg  [31:0] loop_cache_inst2;
reg  [31:0] loop_cache_inst3;
reg         loop_replay_prepared;
reg         loop_fill_arm;
reg  [31:0] loop_target_pc;
wire        replay_redirect;
wire        loop_cache_invalidate_match;
wire        loop_fill_invalidate_match;

// Replay uses only an index into the cached response.  Keeping a single copy
// avoids a second 128-bit register bank and its wide per-cycle shift network.
// The redirect pulse loads the narrow replay count/index registers directly.
// The pending bit remains as a one-cycle request-side guard, but replay no
// longer spends an otherwise idle cycle waiting for that guard to mature.
reg         replay_load_pending;
reg  [2:0]  replay_count;
reg  [1:0]  replay_index;
wire        replay_active;
wire        queue_fire_ctrl;
wire [31:0] replay_if2_inst;
wire [31:0] replay_if3_inst;
wire [ 1:0] replay_word_index;
wire [31:0] replay_current_pc;
wire        if_local_consume_two;

assign if_local_exact_loop =
       if2_valid &&
       if2_inst[15] &&
       ((if2_inst[31:26] == 6'b000001) ||
        (if2_inst[31:28] == 4'b0001));
assign if_local_loop_target =
       if2_pc + 32'd4 +
       {{14{if2_inst[15]}}, if2_inst[15:0], 2'b0};
assign if_local_loop_issue = if2_fire_ctrl && if3_valid &&
                             if_local_exact_loop;
assign loop_cache_invalidate_match = inst_invalidate_valid &&
       loop_cache_valid &&
       (loop_cache_pc[31:4] == inst_invalidate_addr[31:4]);
assign loop_fill_invalidate_match = inst_invalidate_valid &&
       fetch_outstanding && fetch_outstanding_loop_fill &&
       (fetch_outstanding_pc[31:4] == inst_invalidate_addr[31:4]);
assign replay_redirect = br_taken && br_delay_slot_ready &&
                         loop_replay_prepared &&
                         !loop_cache_invalidate_match;
assign replay_active = replay_count != 3'd0;
assign queue_fire_ctrl = if2_fire_ctrl && !replay_active;
assign replay_if2_inst =
       (replay_index == 2'd0) ? loop_cache_inst0 :
       (replay_index == 2'd1) ? loop_cache_inst1 :
       (replay_index == 2'd2) ? loop_cache_inst2 :
                                loop_cache_inst3;
assign replay_if3_inst =
       (replay_index == 2'd0) ? loop_cache_inst1 :
       (replay_index == 2'd1) ? loop_cache_inst2 :
       (replay_index == 2'd2) ? loop_cache_inst3 :
                                loop_cache_inst0;
// A cached response never crosses its 16-byte I-cache line.  Reconstruct the
// replay PC from the registered line base and the two-bit word index instead
// of conditionally updating a 32-bit adder from ID's issue/ready cone.
assign replay_word_index = loop_cache_pc[3:2] + replay_index;
assign replay_current_pc = {loop_cache_pc[31:4],
                            replay_word_index,
                            2'b00};
assign if_local_consume_two = if2_fire_ctrl &&
                              ds_pair_pop_extra && if3_valid;

assign if2_valid = replay_active || (queue_count != 4'd0);
assign if3_valid = replay_active
                 ? ((replay_count >= 3'd2) ||
                    ((replay_count == 3'd1) && (queue_count != 4'd0)))
                 : (queue_count >= 4'd2);
assign queue_head_next = queue_head + 3'd1;
assign queue_tail       = queue_head + queue_count[2:0];
assign queue_tail_next  = queue_tail + 3'd1;
assign queue_tail_next2 = queue_tail + 3'd2;
assign queue_tail_next3 = queue_tail + 3'd3;
assign if2_inst  = replay_active ? replay_if2_inst
                                 : queue_inst[queue_head];
assign if2_pc    = replay_active ? replay_current_pc
                                 : queue_pc[queue_head];
assign if3_inst  = replay_active
                 ? ((replay_count >= 3'd2) ? replay_if3_inst
                                           : queue_inst[queue_head])
                 : queue_inst[queue_head_next];
assign if3_pc    = replay_active
                 ? ((replay_count >= 3'd2)
                                            ? {replay_current_pc[31:4],
                                               replay_current_pc[3:2] + 2'd1,
                                               2'b00}
                                            : queue_pc[queue_head])
                 : queue_pc[queue_head_next];
// The delay slot is available once it has either left IF (paired/in ID) or is
// currently at IF2.  In the latter case IF2 is consumed while all later
// sequential fetches are killed.
assign br_delay_slot_available = br_delay_slot_ready || if2_valid;

// Keep the legacy metadata bit reserved so the wide bus layout and downstream
// opcode slice remain unchanged. AND/SLL2 authorization is now registered in
// ID from FIFO data instead of decoded on the I-cache response path.
assign fs_to_ds_bus = {1'b0,
                       if3_valid,
                       if3_inst,
                       if3_pc,
                       if2_inst,
                       if2_pc};

// IF2 handshake with ID.
assign if2_ready_go   = 1'b1;
assign fs_to_ds_valid =  if2_valid && if2_ready_go;
assign if2_fire_ctrl    = fs_to_ds_valid && ds_allowin;

// Instruction-side handshakes.
assign inst_req_valid = req_valid;
assign inst_req_addr  = req_pc;
assign request_fire   = inst_req_valid && inst_addr_ok;
assign response_fire  = inst_data_ok;
// Capture returned bits independently from deciding whether they are
// architecturally live.  A redirect may invalidate a response in the same
// cycle, but writing it into an unreferenced physical FIFO slot is harmless.
assign response_capture = response_fire &&
                          fetch_outstanding &&
                         !drop_outstanding;
// A response marked as wrong-path is consumed but not inserted into the
// instruction queue. A taken branch also rejects a same-cycle response that
// is younger than a delay-slot instruction already issued or held in ID.
assign response_enqueue = response_capture &&
                         !(br_taken && br_delay_slot_available);

assign response_word_count = response_enqueue
                           ? (keep_only_first_outstanding ? 4'd1 :
                              inst_rdata3_valid ? 4'd4 :
                              inst_rdata2_valid ? 4'd3 :
                              inst_rdata1_valid ? 4'd2 : 4'd1)
                           : 4'd0;
// Reserve room for the next possible four-word response from registered queue
// occupancy and the response arriving now.  Do not borrow a slot from the ID
// consume event in the same cycle: that event contains the complete decode,
// hazard and dual-issue decision and previously fed this result back into the
// fetch-PC/request enables.  A conservative one-cycle-late prefetch decision
// can occur only while at least four instructions remain buffered.
assign queue_count_after_response = {1'b0, queue_count} +
                                    response_word_count;
assign queue_has_four_free_entries =
       (br_taken && br_delay_slot_available) ||
       (queue_count_after_response <= 5'd4);

// Keep one request outstanding at most, but reserve four FIFO entries for its
// wide response. response_fire permits immediate request-state turnover.
assign can_create_request = !req_valid &&
                            (!fetch_outstanding || response_fire) &&
                             queue_has_four_free_entries &&
                            !(br_taken && !br_delay_slot_available) &&
                            // A cache hit is known one cycle before the
                            // branch redirect.  Block the redundant SRAM
                            // request from this registered state instead of
                            // feeding replay_redirect's ID/IF decode cone
                            // into req_valid.
                            !loop_replay_prepared &&
                            !replay_load_pending;

always @(posedge clk) begin
    if (reset) begin
        queue_count   <= 4'd0;
        queue_head    <= 3'd0;
    end
    else if (br_taken) begin
        // Once the delay slot is paired in EX or held in ID, every queued
        // instruction is younger and belongs to the old sequential path.
        if (br_delay_slot_ready) begin
            queue_count <= 4'd0;
        end
        // Otherwise IF2 is the missing architectural delay slot. Preserve at
        // most that one word and discard IF3 and later words.
        else if (if2_fire_ctrl) begin
            queue_count <= 4'd0;
        end
        else if (!if2_valid && response_enqueue) begin
            // Conservative fallback: if the delay slot was still returning,
            // keep that response as the new queue head.
            queue_count <= 4'd1;
        end
        else if (if2_valid) begin
            queue_count <= 4'd1;
        end
        else begin
            queue_count <= 4'd0;
        end
    end
    else begin
        if (queue_fire_ctrl)
            queue_head <= queue_head +
                          (if_local_consume_two ? 3'd2 : 3'd1);

        queue_count <= queue_count -
                       (queue_fire_ctrl
                        ? (if_local_consume_two ? 4'd2 : 4'd1)
                        : 4'd0) +
                       response_word_count;
    end
end

// FIFO storage changes only when a memory response is inserted.  Keeping
// these wide register enables independent of queue consumption prevents the
// ID ready/issue cone from being replicated across all instruction/PC bits.
always @(posedge clk) begin
    if (!reset && response_capture) begin
        queue_pc[queue_tail]   <= fetch_outstanding_pc;
        queue_inst[queue_tail] <= inst_rdata;
        // Wrong-path words may be captured physically, but response_word_count
        // and queue_count alone determine whether they become visible.
        if (inst_rdata1_valid && !keep_only_first_outstanding) begin
            queue_pc[queue_tail_next]   <= fetch_outstanding_pc + 32'd4;
            queue_inst[queue_tail_next] <= inst_rdata1;
        end
        if (inst_rdata2_valid && !keep_only_first_outstanding) begin
            queue_pc[queue_tail_next2]   <= fetch_outstanding_pc + 32'd8;
            queue_inst[queue_tail_next2] <= inst_rdata2;
        end
        if (inst_rdata3_valid && !keep_only_first_outstanding) begin
            queue_pc[queue_tail_next3]   <= fetch_outstanding_pc + 32'd12;
            queue_inst[queue_tail_next3] <= inst_rdata3;
        end
    end
end

always @(posedge clk) begin
    if (reset) begin
        loop_cache_valid      <= 1'b0;
        loop_cache_pc         <= 32'b0;
        loop_cache_next_pc    <= 32'b0;
        loop_cache_count      <= 3'd0;
        loop_cache_inst0      <= 32'b0;
        loop_cache_inst1      <= 32'b0;
        loop_cache_inst2      <= 32'b0;
        loop_cache_inst3      <= 32'b0;
        loop_replay_prepared  <= 1'b0;
        loop_fill_arm         <= 1'b0;
        loop_target_pc        <= 32'b0;
    end
    else begin
        // Keep the candidate target prepared while no cache-line fill is
        // pending.  The wide target register is therefore enabled only by
        // the shallow IF handshake/state cone; the exact-loop opcode decode
        // updates the narrow control bits below.  Once a miss arms a fill,
        // hold this value until its request is accepted.
        if (if2_fire_ctrl && !loop_fill_arm) begin
            loop_target_pc <= if_local_loop_target;
        end

        if (br_taken) begin
            loop_replay_prepared <= 1'b0;
        end
        else if (if_local_loop_issue) begin
            loop_replay_prepared <= loop_cache_valid &&
                                    (loop_cache_pc ==
                                     if_local_loop_target);
            loop_fill_arm <= !(loop_cache_valid &&
                               (loop_cache_pc ==
                                if_local_loop_target));
        end

        if (request_fire && loop_fill_arm &&
            (req_pc == loop_target_pc)) begin
            loop_fill_arm <= 1'b0;
        end

        if (response_capture && fetch_outstanding_loop_fill &&
            !loop_fill_invalidate_match) begin
            loop_cache_valid   <= 1'b1;
            loop_cache_pc      <= fetch_outstanding_pc;
            loop_cache_next_pc <= {fetch_outstanding_pc[31:4], 4'b0000} +
                                  32'd16;
            loop_cache_count   <= inst_rdata3_valid ? 3'd4 :
                                  inst_rdata2_valid ? 3'd3 :
                                  inst_rdata1_valid ? 3'd2 : 3'd1;
            loop_cache_inst0   <= inst_rdata;
            loop_cache_inst1   <= inst_rdata1;
            loop_cache_inst2   <= inst_rdata2;
            loop_cache_inst3   <= inst_rdata3;
        end

        // Invalidation has priority over preparation from a branch in the
        // same cycle.  An unrelated simultaneous loop fill may still replace
        // the old entry, because its line remains coherent.
        if (loop_cache_invalidate_match) begin
            loop_cache_valid     <= 1'b0;
            loop_replay_prepared <= 1'b0;
        end
        if (loop_fill_invalidate_match)
            loop_replay_prepared <= 1'b0;
    end
end

always @(posedge clk) begin
    if (reset) begin
        replay_load_pending <= 1'b0;
        replay_count <= 3'd0;
        replay_index <= 2'd0;
    end
    else begin
        // A replay request is a narrow pulse. Ordinary ID/EX redirects must
        // not enter the hold mux of the 32-bit replay PC when replay is idle.
        replay_load_pending <= replay_redirect;
        if (replay_redirect) begin
            replay_count <= loop_cache_count;
            replay_index <= 2'd0;
        end
        else if (replay_active) begin
            if (br_taken) begin
                replay_count <= 3'd0;
            end
            else if (if2_fire_ctrl) begin
                replay_count <= replay_count -
                                (if_local_consume_two ? 3'd2 : 3'd1);
                replay_index <= replay_index +
                                (if_local_consume_two ? 2'd2 : 2'd1);
            end
        end
    end
end

always @(posedge clk) begin
    if (reset) begin
        req_valid               <= 1'b0;
        req_pc                  <= 32'b0;
        fetch_outstanding       <= 1'b0;
        fetch_outstanding_pc    <= 32'b0;
        drop_outstanding        <= 1'b0;
        keep_only_first_outstanding <= 1'b0;
        fetch_outstanding_loop_fill <= 1'b0;
        fetch_pc                <= 32'h80000000;
        redirect_pending        <= 1'b0;
        redirect_pc             <= 32'b0;
    end
    else begin
        // br_taken is a one-cycle redirect event from EX. The ready bit says
        // whether the MIPS delay slot has already left IF.
        if (br_taken) begin
            // Capture the target on every redirect event.  Keeping this
            // register's enable independent of FIFO-space/request arbitration
            // removes that wide control cone from all 32 target bits.
            redirect_pc <= br_target;
            // Retain a non-replayed redirect until its fetch address is
            // actually accepted. req_pc is already held while req_valid, so
            // this cannot duplicate a request and avoids feeding the complete
            // can_create_request arbitration cone back into this register.
            redirect_pending <= !replay_redirect;
        end
        else if (request_fire && redirect_pending) begin
            redirect_pending <= 1'b0;
        end

        if (request_fire) begin
            req_valid            <= 1'b0;
            fetch_outstanding    <= 1'b1;
            fetch_outstanding_pc <= req_pc;
            fetch_outstanding_loop_fill <= loop_fill_arm &&
                                           (req_pc == loop_target_pc);
            // Advance from the registered request address only after the
            // request is accepted.  Redirect targets therefore feed req_pc
            // directly instead of passing through another 32-bit increment
            // before reaching a register in the same cycle.
            fetch_pc <= {req_pc[31:4], 4'b0000} + 32'd16;
        end

        if (response_fire) begin
            fetch_outstanding <= 1'b0;
            drop_outstanding  <= 1'b0;
            keep_only_first_outstanding <= 1'b0;
            fetch_outstanding_loop_fill <= 1'b0;
        end

        if (replay_load_pending) begin
            fetch_pc <= loop_cache_next_pc;
        end

        // If the delay slot was not already buffered when the branch issued,
        // the current/next sequential fetch supplies it. Keep only its first
        // word; every later word in the cache-line response is wrong-path.
        if (br_taken && !br_delay_slot_available &&
            !response_fire) begin
            keep_only_first_outstanding <= 1'b1;
        end

        // Once IF2 already contains the delay slot, pending sequential fetches
        // are younger wrong-path instructions. Cancel an unaccepted request or
        // mark an accepted/outstanding one so that its response is discarded.
        if (br_taken && br_delay_slot_available) begin
            if (req_valid && !request_fire) begin
                req_valid <= 1'b0;
            end
            if ((fetch_outstanding && !response_fire) || request_fire) begin
                drop_outstanding <= 1'b1;
            end
        end

        // Keep the next request address prepared whenever no accepted
        // address is being held for addr_ok.  The much wider FIFO-space and
        // response arbitration cone then controls only req_valid, rather than
        // being replicated onto the write enable of every req_pc bit.
        if (!req_valid) begin
            if (br_taken && br_delay_slot_available) begin
                req_pc <= br_target;
            end
            else if (redirect_pending) begin
                req_pc <= redirect_pc;
            end
            else begin
                req_pc <= fetch_pc;
            end
        end

        if (can_create_request) begin
            req_valid <= 1'b1;
        end
    end
end

endmodule
