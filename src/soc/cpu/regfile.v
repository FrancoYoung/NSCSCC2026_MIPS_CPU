module regfile(
    input         clk,
    // READ PORT 1
    input  [ 4:0] raddr1,
    output [31:0] rdata1,
    // READ PORT 2
    input  [ 4:0] raddr2,
    output [31:0] rdata2,
    // READ PORT 3
    input  [ 4:0] raddr3,
    output [31:0] rdata3,
    // READ PORT 4
    input  [ 4:0] raddr4,
    output [31:0] rdata4,
    // EARLY REGISTERED READ PORT
    input         re5,
    input  [ 4:0] raddr5,
    output [31:0] rdata5,
    // WRITE PORT 1
    input         we1,       //write enable, HIGH valid
    input  [ 4:0] waddr1,
    input  [31:0] wdata1,
    // WRITE PORT 2
    input         we2,
    input  [ 4:0] waddr2,
    input  [31:0] wdata2
);
reg [31:0] rf[31:0];
reg [4:0] raddr5_hold;
reg [31:0] rdata5_value;

// WRITE
// If both ports target the same register, port 2 has priority. Pairing logic
// will normally reject this WAW case, but defining the priority keeps the
// register file deterministic when it is tested on its own.
always @(posedge clk) begin
    // Keep the architectural zero register physically constant. This removes
    // a zero-address data mux from every timing-sensitive read path.
    rf[0] <= 32'b0;
    if (we1 && (waddr1 != 5'd0)) rf[waddr1] <= wdata1;
    if (we2 && (waddr2 != 5'd0)) rf[waddr2] <= wdata2;
end

// This port samples the source register while a new instruction enters ID.
// Holding both the address and value lets a following synchronous cache use a
// local register as its address source.  Same-cycle writeback is forwarded and
// later writebacks keep the held value coherent while ID is stalled.
always @(posedge clk) begin
    if (re5) begin
        raddr5_hold <= raddr5;
        rdata5_value <= (we2 && (waddr2 == raddr5)) ? wdata2 :
                        (we1 && (waddr1 == raddr5)) ? wdata1 :
                                                     rf[raddr5];
    end
    else if (raddr5_hold != 5'd0) begin
        if (we2 && (waddr2 == raddr5_hold))
            rdata5_value <= wdata2;
        else if (we1 && (waddr1 == raddr5_hold))
            rdata5_value <= wdata1;
    end
end

//READ OUT 1
assign rdata1 = rf[raddr1];

//READ OUT 2
assign rdata2 = rf[raddr2];

//READ OUT 3
assign rdata3 = rf[raddr3];

//READ OUT 4
assign rdata4 = rf[raddr4];

assign rdata5 = (raddr5_hold == 5'd0) ? 32'b0 : rdata5_value;

endmodule
