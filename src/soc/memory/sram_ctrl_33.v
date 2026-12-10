`timescale 1ns / 1ps

module sram_ctrl33 #(
  parameter TWO_CYCLE_WRITE       = 1'b0,
  parameter EARLY_REGISTERED_READ = 1'b0
) (clk, reset, req, wr, address_input, data_fsm_to_sram,
                   size, wstrb, addr_ok, data_ok, data_sram_to_fsm,
                   address_to_sram_output, we_to_sram_output,
                   oe_to_sram_output, ce_to_sram_output,
                   be_to_sram_output, data_from_to_sram_input_output,
                   busy_signal_output);

  input  wire clk;
  input  wire reset;

  input  wire req;
  input  wire wr;
  input  wire [1:0] size;
  input  wire [3:0] wstrb;
  input  wire [31:0] address_input;
  input  wire [31:0] data_fsm_to_sram;
  output wire addr_ok;
  output wire data_ok;
  output wire [31:0] data_sram_to_fsm;

  output reg  [19:0] address_to_sram_output;
  output reg         we_to_sram_output;
  output reg         oe_to_sram_output;
  output reg         ce_to_sram_output;
  output reg  [3:0]  be_to_sram_output;
  inout  wire [31:0] data_from_to_sram_input_output;
  output reg          busy_signal_output;

  wire [31:0] temp_addr;
  wire [31:0] temp_data;

  localparam [3:0]
  rd0  = 4'b0000,
  rd1  = 4'b0001,
  rd2  = 4'b0010,
  rd3  = 4'b0011,
  wr0  = 4'b0100,
  wr1  = 4'b0101,
  wr2  = 4'b0110,
  wr3  = 4'b0111,
  idle = 4'b1000;

  reg [3:0] state_reg;
  // Capture asynchronous SRAM inputs in the pin-side input registers.  The
  // external address/SRAM/data round trip is not represented by core WNS;
  // leaving this bank in fabric consumed several additional nanoseconds of
  // the two-cycle read interval, which is especially fragile under sustained
  // random ExtRAM traffic.
  (* IOB = "TRUE" *) reg [31:0] register_for_reading_data;
  reg [31:0] write_data_staging;
  (* IOB = "TRUE" *) reg [31:0] register_for_writing_data;
  // Use one identical tri-state register per data bit. A single shared bit
  // creates a 32-pin high-fanout route that is not covered by ordinary core
  // WNS and can consume most of an asynchronous SRAM write pulse.
  (* IOB = "TRUE" *) reg [31:0] register_for_splitting;

  // Accept a new request while idle.  The same clock edge also launches the
  // SRAM access below, avoiding the old idle -> rd0/wr0 setup bubble.
  assign addr_ok = (state_reg == idle) && req;
  // The optional early completion is safe only when the consumer uses
  // register_for_reading_data after the rd2 capture edge.  It must never use
  // the asynchronous SRAM pins directly in the same cycle.
  assign data_ok = ((EARLY_REGISTERED_READ ? state_reg == rd2
                                           : state_reg == rd3) ||
                    state_reg == wr2);

  assign temp_addr = address_input;
  // Store data is already aligned/replicated by the CPU. Byte selection is
  // performed solely by the active-low SRAM byte enables in wstrb.
  assign temp_data = data_fsm_to_sram;

  always @(posedge clk or posedge reset) begin
    if (reset) begin
      ce_to_sram_output         <= 1'b1;
      oe_to_sram_output         <= 1'b1;
      we_to_sram_output         <= 1'b1;
      be_to_sram_output         <= 4'b1111;
      address_to_sram_output    <= 20'b0;
      state_reg                 <= idle;
      register_for_reading_data <= 32'b0;
      write_data_staging        <= 32'b0;
      register_for_writing_data <= 32'b0;
      register_for_splitting    <= 32'b0;
      busy_signal_output        <= 1'b0;
    end
    else begin
      // The pin-side output registers consume only this registered staging
      // value. This isolates their long I/O placement from the CPU/store-data
      // cone without adding a cycle to the posted CPU completion path.
      register_for_writing_data <= write_data_staging;

      case (state_reg)
        idle: begin
          // The controller contract requires wr to be asserted only with a
          // valid request. Test that registered write qualifier first so the
          // write-launch enable does not inherit the much wider read-arbiter
          // request cone.
          if (wr) begin
            // First capture the request in fabric-local staging registers.
            // The following wr0 edge moves data/tri-state control into the I/O
            // tiles before the full write pulse begins.
            busy_signal_output        <= 1'b1;
            address_to_sram_output    <= temp_addr[21:2];
            write_data_staging        <= temp_data;
            ce_to_sram_output         <= 1'b1;
            oe_to_sram_output         <= 1'b1;
            we_to_sram_output         <= 1'b1;
            be_to_sram_output         <= wstrb;
            state_reg                 <= wr0;
          end
          else if (req) begin
            // Launch the read as the request is accepted.  Keep the existing
            // rd1/rd2 interval so address/CE/OE still have two full 70 MHz
            // cycles to settle before the asynchronous SRAM bus is sampled.
            busy_signal_output       <= 1'b1;
            address_to_sram_output   <= temp_addr[21:2];
            ce_to_sram_output        <= 1'b0;
            oe_to_sram_output        <= 1'b0;
            we_to_sram_output        <= 1'b1;
            be_to_sram_output        <= 4'b0000;
            state_reg                <= rd1;
          end
          else begin
            state_reg <= idle;
          end
        end

        rd0: begin
          busy_signal_output       <= 1'b1;
          address_to_sram_output   <= temp_addr[21:2];
          ce_to_sram_output        <= 1'b0;
          oe_to_sram_output        <= 1'b0;
          we_to_sram_output        <= 1'b1;
          be_to_sram_output        <= 4'b0000;
          state_reg                <= rd1;
        end

        // Keep address/CE/OE stable for a second 70 MHz cycle before
        // sampling the asynchronous SRAM data bus.
        rd1: begin
          state_reg <= rd2;
        end

        rd2: begin
          register_for_reading_data <= data_from_to_sram_input_output;
          state_reg                  <= rd3;
        end

        rd3: begin
          ce_to_sram_output  <= 1'b1;
          oe_to_sram_output  <= 1'b1;
          we_to_sram_output  <= 1'b1;
          busy_signal_output <= 1'b0;
          state_reg          <= idle;
        end

        wr0: begin
          busy_signal_output     <= 1'b1;
          ce_to_sram_output      <= 1'b0;
          oe_to_sram_output      <= 1'b1;
          we_to_sram_output      <= 1'b0;
          register_for_splitting <= {32{1'b1}};
          state_reg              <= TWO_CYCLE_WRITE ? wr1 : wr2;
        end

        // Optional extra full write-pulse cycle.  Address, write data, byte
        // enables, CE and WE retain the values registered when the request
        // was launched in idle.
        wr1: begin
          state_reg <= wr2;
        end

        wr2: begin
          ce_to_sram_output <= 1'b1;
          oe_to_sram_output <= 1'b1;
          we_to_sram_output <= 1'b1;
          busy_signal_output     <= 1'b0;
          register_for_splitting <= 32'b0;
          state_reg              <= idle;
        end

        default: state_reg <= idle;
      endcase
    end
  end

  assign data_sram_to_fsm = register_for_reading_data;
  genvar data_bit;
  generate
    for (data_bit = 0; data_bit < 32; data_bit = data_bit + 1) begin : gen_sram_data_iobuf
      assign data_from_to_sram_input_output[data_bit] =
          register_for_splitting[data_bit]
          ? register_for_writing_data[data_bit] : 1'bz;
    end
  endgenerate

  wire unused_size = |size;

endmodule
