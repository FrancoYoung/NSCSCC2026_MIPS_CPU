`timescale 1ns / 1ps

// Convert one 16-byte cache-line request into four single-word transactions
// on the existing BaseRAM request/response interface.
module icache_sram_adapter (
    input         clk,
    input         resetn,

    input         rd_req,
    input  [ 2:0] rd_type,
    input  [31:0] rd_addr,
    output        rd_rdy,

    output        ret_valid,
    output        ret_last,
    output [31:0] ret_data,

    input         wr_req,
    input  [ 2:0] wr_type,
    input  [31:0] wr_addr,
    input  [ 3:0] wr_wstrb,
    input [127:0] wr_data,
    output        wr_rdy,

    output        mem_req_valid,
    output [31:0] mem_req_addr,
    input         mem_addr_ok,
    input         mem_data_ok,
    input  [31:0] mem_rdata
);

localparam [1:0] IDLE    = 2'd0;
localparam [1:0] REQUEST = 2'd1;
localparam [1:0] WAIT    = 2'd2;

reg [1:0]  state;
reg [31:0] line_base;
reg [1:0]  word_index;

wire rd_fire;
wire mem_addr_fire;
wire mem_data_fire;

assign rd_rdy        = state == IDLE;
assign rd_fire       = rd_req && rd_rdy;
assign mem_req_valid = state == REQUEST;
assign mem_req_addr  = line_base + {28'b0, word_index, 2'b00};
assign mem_addr_fire = mem_req_valid && mem_addr_ok;
assign mem_data_fire = state == WAIT && mem_data_ok;

assign ret_valid = mem_data_fire;
assign ret_last  = mem_data_fire && word_index == 2'b11;
assign ret_data  = mem_rdata;

// op is tied low for the instruction cache, so writeback is unreachable.
assign wr_rdy = 1'b1;

always @(posedge clk) begin
    if (!resetn) begin
        state      <= IDLE;
        line_base  <= 32'b0;
        word_index <= 2'b0;
    end
    else begin
        case (state)
            IDLE: begin
                if (rd_fire) begin
                    line_base  <= {rd_addr[31:4], 4'b0};
                    word_index <= 2'b0;
                    state      <= REQUEST;
                end
            end

            REQUEST: begin
                if (mem_addr_fire)
                    state <= WAIT;
            end

            WAIT: begin
                if (mem_data_fire) begin
                    if (word_index == 2'b11)
                        state <= IDLE;
                    else begin
                        word_index <= word_index + 2'b1;
                        state <= REQUEST;
                    end
                end
            end

            default: state <= IDLE;
        endcase
    end
end

// These inputs document the complete cache lower-memory contract.  They are
// intentionally unused because a read-only I-Cache can never request a write.
wire unused_write_channel = wr_req | (|wr_type) | (|wr_addr) |
                            (|wr_wstrb) | (|wr_data) | (|rd_type);

endmodule
