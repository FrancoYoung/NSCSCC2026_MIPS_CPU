`timescale 1ns / 1ps

module uart_mmio #(
    parameter integer CLK_FREQ = 10_000_000,
    parameter integer BAUD     = 9_600
)(
    input  wire        clk,
    input  wire        reset,

    input  wire        valid,
    input  wire [ 3:0] wen,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    output wire [31:0] rdata,
    output wire        data_ok,

    input  wire        rxd,
    output reg         txd
);

localparam integer CLKS_PER_BIT = (CLK_FREQ + BAUD / 2) / BAUD;
localparam integer HALF_BIT     = CLKS_PER_BIT / 2;

wire data_sel = addr == 32'hBFD0_03F8;
wire stat_sel = addr == 32'hBFD0_03FC;
wire write_access = |wen;

// -------------------------------------------------------------------------
// Transmitter: start bit, eight data bits (LSB first), one stop bit.
// -------------------------------------------------------------------------
reg        tx_busy;
reg [ 9:0] tx_frame;
reg [ 3:0] tx_bit_index;
reg [15:0] tx_baud_count;

wire tx_start = valid && data_sel && write_access && !tx_busy;

always @(posedge clk or posedge reset) begin
    if (reset) begin
        txd           <= 1'b1;
        tx_busy       <= 1'b0;
        tx_frame      <= 10'h3FF;
        tx_bit_index  <= 4'b0;
        tx_baud_count <= 16'b0;
    end
    else if (!tx_busy) begin
        txd <= 1'b1;
        if (tx_start) begin
            tx_frame      <= {1'b1, wdata[7:0], 1'b0};
            txd           <= 1'b0;
            tx_busy       <= 1'b1;
            tx_bit_index  <= 4'd0;
            tx_baud_count <= CLKS_PER_BIT - 1;
        end
    end
    else if (tx_baud_count != 0) begin
        tx_baud_count <= tx_baud_count - 1'b1;
    end
    else if (tx_bit_index == 4'd9) begin
        txd           <= 1'b1;
        tx_busy       <= 1'b0;
        tx_baud_count <= 16'b0;
    end
    else begin
        tx_bit_index  <= tx_bit_index + 1'b1;
        txd           <= tx_frame[tx_bit_index + 1'b1];
        tx_baud_count <= CLKS_PER_BIT - 1;
    end
end

// -------------------------------------------------------------------------
// Receiver.  Synchronize RXD, confirm the start bit at its midpoint, then
// sample each data bit near its center.
// -------------------------------------------------------------------------
reg rxd_meta;
reg rxd_sync;

always @(posedge clk or posedge reset) begin
    if (reset) begin
        rxd_meta <= 1'b1;
        rxd_sync <= 1'b1;
    end
    else begin
        rxd_meta <= rxd;
        rxd_sync <= rxd_meta;
    end
end

localparam [1:0] RX_IDLE  = 2'd0;
localparam [1:0] RX_START = 2'd1;
localparam [1:0] RX_DATA  = 2'd2;
localparam [1:0] RX_STOP  = 2'd3;

reg [ 1:0] rx_state;
reg [15:0] rx_baud_count;
reg [ 2:0] rx_bit_index;
reg [ 7:0] rx_shift;
reg [ 7:0] rx_byte;
reg        rx_byte_valid;

always @(posedge clk or posedge reset) begin
    if (reset) begin
        rx_state      <= RX_IDLE;
        rx_baud_count <= 16'b0;
        rx_bit_index  <= 3'b0;
        rx_shift      <= 8'b0;
        rx_byte       <= 8'b0;
        rx_byte_valid <= 1'b0;
    end
    else begin
        rx_byte_valid <= 1'b0;
        case (rx_state)
            RX_IDLE: begin
                if (!rxd_sync) begin
                    rx_state      <= RX_START;
                    rx_baud_count <= HALF_BIT - 1;
                end
            end

            RX_START: begin
                if (rx_baud_count != 0)
                    rx_baud_count <= rx_baud_count - 1'b1;
                else if (!rxd_sync) begin
                    rx_state      <= RX_DATA;
                    rx_baud_count <= CLKS_PER_BIT - 1;
                    rx_bit_index  <= 3'b0;
                end
                else begin
                    rx_state <= RX_IDLE;
                end
            end

            RX_DATA: begin
                if (rx_baud_count != 0)
                    rx_baud_count <= rx_baud_count - 1'b1;
                else begin
                    rx_shift[rx_bit_index] <= rxd_sync;
                    rx_baud_count <= CLKS_PER_BIT - 1;
                    if (rx_bit_index == 3'd7)
                        rx_state <= RX_STOP;
                    else
                        rx_bit_index <= rx_bit_index + 1'b1;
                end
            end

            RX_STOP: begin
                if (rx_baud_count != 0)
                    rx_baud_count <= rx_baud_count - 1'b1;
                else begin
                    rx_state <= RX_IDLE;
                    if (rxd_sync) begin
                        rx_byte       <= rx_shift;
                        rx_byte_valid <= 1'b1;
                    end
                end
            end

            default: rx_state <= RX_IDLE;
        endcase
    end
end

// Hold a received byte until the CPU reads 0xBFD003F8.
reg [7:0] rx_data;
reg       rx_pending;

wire rx_pop = valid && data_sel && !write_access && rx_pending;

always @(posedge clk or posedge reset) begin
    if (reset) begin
        rx_data    <= 8'b0;
        rx_pending <= 1'b0;
    end
    else if (rx_byte_valid) begin
        rx_data    <= rx_byte;
        rx_pending <= 1'b1;
    end
    else if (rx_pop) begin
        rx_pending <= 1'b0;
    end
end

// Status reads always complete.  Data writes wait for an idle transmitter;
// data reads wait until a received byte is available.
assign data_ok = valid &&
                 (stat_sel ||
                  (data_sel && (write_access ? !tx_busy : rx_pending)));

assign rdata = stat_sel ? {30'b0, rx_pending, !tx_busy} :
               data_sel ? {24'b0, rx_data}              :
                          32'b0;

endmodule

