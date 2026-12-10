`include "mycpu.h"

module mem_stage(
    input                          clk           ,
    input                          reset         ,
    //allowin
    input                          ws_allowin    ,
    output                         ms_allowin    ,
    //from es
    input                          es_to_ms_valid,
    input  [`ES_TO_MS_BUS_WD -1:0] es_to_ms_bus  ,
    input                          es_to_ms_valid1,
    input  [`ES_TO_MS_BUS_WD -1:0] es_to_ms_bus1 ,
    //to ws
    output                         ms_to_ws_valid,
    output [`MS_TO_WS_BUS_WD -1:0] ms_to_ws_bus  ,
    output                         ms_to_ws_valid1,
    output [`MS_TO_WS_BUS_WD -1:0] ms_to_ws_bus1 ,
    output [`MS_TO_DS_BUS_WD -1:0] ms_to_ds_bus,
    output [`MS_TO_DS_BUS_WD -1:0] ms_to_ds_bus1,
    output [31:0]                  ms_mul_bypass_value,
    //from data-sram
    input  [31                 :0] data_sram_rdata
);

reg         ms_valid;
reg         ms_valid1;
wire        ms_ready_go;

reg [`ES_TO_MS_BUS_WD -1:0] es_to_ms_bus_r;
reg [`ES_TO_MS_BUS_WD -1:0] es_to_ms_bus1_r;
wire        ms_inst_mul;
wire [31:0] ms_mul_result;
wire        ms_res_from_mem;
wire        ms_load_byte;
wire        ms_load_half;
wire        ms_load_unsigned;
wire        ms_load_left;
wire        ms_load_right;
wire        ms_gr_we;
wire [ 4:0] ms_dest;
wire [31:0] ms_rt_value;
wire [31:0] ms_alu_result;
wire [31:0] ms_pc;
wire [ 1:0] ms_load_addr_low;
wire [ 7:0] load_byte_data;
wire [15:0] load_half_data;
wire [31:0] lwl_result;
wire [31:0] lwr_result;
assign {ms_inst_mul,
        ms_mul_result,
        ms_res_from_mem,  //73:73
        ms_load_byte   ,
        ms_load_half   ,
        ms_load_unsigned,
        ms_load_left   ,
        ms_load_right  ,
        ms_gr_we       ,  //69:69
        ms_dest        ,  //68:64
        ms_rt_value    ,
        ms_alu_result  ,  //63:32
        ms_pc             //31:0
       } = es_to_ms_bus_r;
// Keep the late MUL consumer path physically independent from the generic
// MEM forwarding mux.  In particular, an ExtRAM load must never be able to
// feed the same-cycle EX ALU through this dedicated registered field.
assign ms_mul_bypass_value = ms_mul_result;

wire [31:0] mem_result;
wire [31:0] ms_final_result;

assign ms_to_ws_bus = {ms_gr_we       ,  //69:69
                       ms_dest        ,  //68:64
                       ms_final_result,  //63:32
                       ms_pc             //31:0
                      };

// Only one memory instruction may be present in a pair, so both slots can
// share data_sram_rdata. EX selects which slot drives the memory address.
wire        ms1_res_from_mem;
wire        ms1_load_byte;
wire        ms1_load_half;
wire        ms1_load_unsigned;
wire        ms1_load_left;
wire        ms1_load_right;
wire        ms1_gr_we;
wire [ 4:0] ms1_dest;
wire [31:0] ms1_rt_value;
wire [31:0] ms1_alu_result;
wire [31:0] ms1_pc;
wire [31:0] ms1_final_result;
wire        ms1_inst_mul_unused;
wire [31:0] ms1_mul_result_unused;
assign {ms1_inst_mul_unused,
        ms1_mul_result_unused,
        ms1_res_from_mem,
        ms1_load_byte,
        ms1_load_half,
        ms1_load_unsigned,
        ms1_load_left,
        ms1_load_right,
        ms1_gr_we,
        ms1_dest,
        ms1_rt_value,
        ms1_alu_result,
        ms1_pc} = es_to_ms_bus1_r;
assign ms_to_ws_bus1 = {ms1_gr_we, ms1_dest, ms1_final_result, ms1_pc};

assign ms_ready_go    = 1'b1;
assign ms_allowin     = !(ms_valid || ms_valid1) || ms_ready_go && ws_allowin;
assign ms_to_ws_valid = ms_valid && ms_ready_go;
assign ms_to_ws_valid1 = ms_valid1 && ms_ready_go;
always @(posedge clk) begin
    if (reset) begin
        ms_valid <= 1'b0;
        ms_valid1 <= 1'b0;
    end
    else if (ms_allowin) begin
        ms_valid <= es_to_ms_valid;
        ms_valid1 <= es_to_ms_valid1;
    end

    if (es_to_ms_valid && ms_allowin) begin
        es_to_ms_bus_r <= es_to_ms_bus;
    end
    if (es_to_ms_valid1 && ms_allowin) begin
        es_to_ms_bus1_r <= es_to_ms_bus1;
    end
end

assign ms_load_addr_low = ms_alu_result[1:0];

assign load_byte_data = ms_load_addr_low == 2'b00 ? data_sram_rdata[ 7: 0] :
                        ms_load_addr_low == 2'b01 ? data_sram_rdata[15: 8] :
                        ms_load_addr_low == 2'b10 ? data_sram_rdata[23:16] :
                                                    data_sram_rdata[31:24];

assign load_half_data = ms_load_addr_low[1] ? data_sram_rdata[31:16]
                                            : data_sram_rdata[15: 0];

assign lwl_result =
    ms_load_addr_low == 2'b00
        ? {data_sram_rdata[7:0],  ms_rt_value[23:0]} :
    ms_load_addr_low == 2'b01
        ? {data_sram_rdata[15:0], ms_rt_value[15:0]} :
    ms_load_addr_low == 2'b10
        ? {data_sram_rdata[23:0], ms_rt_value[7:0]}  :
          data_sram_rdata;

assign lwr_result =
    ms_load_addr_low == 2'b00
        ? data_sram_rdata :
    ms_load_addr_low == 2'b01
        ? {ms_rt_value[31:24], data_sram_rdata[31:8]}  :
    ms_load_addr_low == 2'b10
        ? {ms_rt_value[31:16], data_sram_rdata[31:16]} :
          {ms_rt_value[31:8], data_sram_rdata[31:24]};

assign mem_result = ms_load_left  ? lwl_result :
                    ms_load_right ? lwr_result :
                    ms_load_byte ? (ms_load_unsigned ? {24'b0, load_byte_data}
                                                     : {{24{load_byte_data[7]}}, load_byte_data}) :
                    ms_load_half ? (ms_load_unsigned ? {16'b0, load_half_data}
                                                     : {{16{load_half_data[15]}}, load_half_data}) :
                                   data_sram_rdata;

assign ms_final_result = ms_res_from_mem ? mem_result :
                         ms_inst_mul     ? ms_mul_result :
                                           ms_alu_result;

function [31:0] format_load_data;
    input        load_byte_f;
    input        load_half_f;
    input        load_unsigned_f;
    input        load_left_f;
    input        load_right_f;
    input [ 1:0] addr_low_f;
    input [31:0] rt_value_f;
    input [31:0] memory_data_f;
    reg   [ 7:0] byte_data_f;
    reg  [15:0] half_data_f;
    begin
        case (addr_low_f)
            2'b00: byte_data_f = memory_data_f[7:0];
            2'b01: byte_data_f = memory_data_f[15:8];
            2'b10: byte_data_f = memory_data_f[23:16];
            default: byte_data_f = memory_data_f[31:24];
        endcase
        half_data_f = addr_low_f[1] ? memory_data_f[31:16]
                                    : memory_data_f[15:0];

        if (load_left_f) begin
            case (addr_low_f)
                2'b00: format_load_data =
                    {memory_data_f[7:0], rt_value_f[23:0]};
                2'b01: format_load_data =
                    {memory_data_f[15:0], rt_value_f[15:0]};
                2'b10: format_load_data =
                    {memory_data_f[23:0], rt_value_f[7:0]};
                default: format_load_data = memory_data_f;
            endcase
        end
        else if (load_right_f) begin
            case (addr_low_f)
                2'b00: format_load_data = memory_data_f;
                2'b01: format_load_data =
                    {rt_value_f[31:24], memory_data_f[31:8]};
                2'b10: format_load_data =
                    {rt_value_f[31:16], memory_data_f[31:16]};
                default: format_load_data =
                    {rt_value_f[31:8], memory_data_f[31:24]};
            endcase
        end
        else if (load_byte_f) begin
            format_load_data = load_unsigned_f
                ? {24'b0, byte_data_f}
                : {{24{byte_data_f[7]}}, byte_data_f};
        end
        else if (load_half_f) begin
            format_load_data = load_unsigned_f
                ? {16'b0, half_data_f}
                : {{16{half_data_f[15]}}, half_data_f};
        end
        else begin
            format_load_data = memory_data_f;
        end
    end
endfunction

assign ms1_final_result = ms1_res_from_mem
    ? format_load_data(ms1_load_byte, ms1_load_half,
                       ms1_load_unsigned, ms1_load_left, ms1_load_right,
                       ms1_alu_result[1:0], ms1_rt_value, data_sram_rdata)
    : ms1_alu_result;
// EX only advances a load after data_sram_data_ok, so its formatted value is
// ready while the instruction is in MEM. Advertise it as an ordinary
// forwarding result instead of forcing ID to wait for WB.
assign ms_to_ds_bus = {
    1'b0,
    ms_valid && ms_gr_we,
    ms_dest,
    ms_final_result
};
assign ms_to_ds_bus1 = {
    1'b0,
    ms_valid1 && ms1_gr_we,
    ms1_dest,
    ms1_final_result
};

endmodule
