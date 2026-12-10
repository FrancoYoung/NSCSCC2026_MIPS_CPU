`default_nettype none

// The submission flow imports RTL and the PLL XCI into a fresh project and
// does not inject a SYSTEM_CLOCK_HZ define. Keep the UART divider synchronized
// with the submitted MMCM output when the source is compiled standalone.
`ifndef SYSTEM_CLOCK_HZ
`define SYSTEM_CLOCK_HZ 125_000_000
`endif

module thinpad_top #(
    parameter ENABLE_EXT_READ_CACHE = 1'b1
) (
    input wire clk_50M,           //50MHz 时钟输入
    input wire clk_11M0592,       //11.0592MHz 时钟输入（备用，可不用）

    input wire clock_btn,         //BTN5手动时钟按钮开关，带消抖电路，按下时为1
    input wire reset_btn,         //BTN6手动复位按钮开关，带消抖电路，按下时为1

    input  wire[3:0]  touch_btn,  //BTN1~BTN4，按钮开关，按下时为1
    input  wire[31:0] dip_sw,     //32位拨码开关，拨到“ON”时为1
    output wire[15:0] leds,       //16位LED，输出时1点亮
    output wire[7:0]  dpy0,       //数码管低位信号，包括小数点，输出1点亮
    output wire[7:0]  dpy1,       //数码管高位信号，包括小数点，输出1点亮

    //BaseRAM信号
    inout wire[31:0] base_ram_data,  //BaseRAM数据，低8位与CPLD串口控制器共享
    output wire[19:0] base_ram_addr, //BaseRAM地址
    output wire[3:0] base_ram_be_n,  //BaseRAM字节使能，低有效。如果不使用字节使能，请保持为0
    output wire base_ram_ce_n,       //BaseRAM片选，低有效
    output wire base_ram_oe_n,       //BaseRAM读使能，低有效
    output wire base_ram_we_n,       //BaseRAM写使能，低有效

    //ExtRAM信号
    inout wire[31:0] ext_ram_data,  //ExtRAM数据
    output wire[19:0] ext_ram_addr, //ExtRAM地址
    output wire[3:0] ext_ram_be_n,  //ExtRAM字节使能，低有效。如果不使用字节使能，请保持为0
    output wire ext_ram_ce_n,       //ExtRAM片选，低有效
    output wire ext_ram_oe_n,       //ExtRAM读使能，低有效
    output wire ext_ram_we_n,       //ExtRAM写使能，低有效

    //直连串口信号
    output wire txd,  //直连串口发送端
    input  wire rxd,  //直连串口接收端

    //Flash存储器信号，参考 JS28F640 芯片手册
    output wire [22:0]flash_a,      //Flash地址，a0仅在8bit模式有效，16bit模式无意义
    inout  wire [15:0]flash_d,      //Flash数据
    output wire flash_rp_n,         //Flash复位信号，低有效
    output wire flash_vpen,         //Flash写保护信号，低电平时不能擦除、烧写
    output wire flash_ce_n,         //Flash片选信号，低有效
    output wire flash_oe_n,         //Flash读使能信号，低有效
    output wire flash_we_n,         //Flash写使能信号，低有效
    output wire flash_byte_n,       //Flash 8bit模式选择，低有效。在使用flash的16位模式时请设为1

    //图像输出信号
    output wire[2:0] video_red,    //红色像素，3位
    output wire[2:0] video_green,  //绿色像素，3位
    output wire[1:0] video_blue,   //蓝色像素，2位
    output wire video_hsync,       //行同步（水平同步）信号
    output wire video_vsync,       //场同步（垂直同步）信号
    output wire video_clk,         //像素时钟输出
    output wire video_de           //行数据有效信号，用于区分消隐区
);
   
// CPU instruction request/response interface.
wire        inst_req_valid;
wire [31:0] inst_req_addr;
wire        inst_addr_ok;
wire        inst_data_ok;
wire [31:0] inst_rdata;

// I-Cache lower-memory line interface.
wire         icache_rd_req;
wire [ 2:0]  icache_rd_type;
wire [31:0]  icache_rd_addr;
wire         icache_rd_rdy;
wire         icache_ret_valid;
wire         icache_ret_last;
wire [31:0]  icache_ret_data;
wire         icache_wr_req;
wire [ 2:0]  icache_wr_type;
wire [31:0]  icache_wr_addr;
wire [ 3:0]  icache_wr_wstrb;
wire [127:0] icache_wr_data;
wire         icache_wr_rdy;
wire         icache_rdata1_valid;
wire [31:0]  icache_rdata1;
wire         icache_rdata2_valid;
wire [31:0]  icache_rdata2;
wire         icache_rdata3_valid;
wire [31:0]  icache_rdata3;

// Single-word BaseRAM requests emitted by the line-refill adapter.
wire        icache_mem_req_valid;
wire [31:0] icache_mem_req_addr;
wire        icache_mem_addr_ok;
wire        icache_mem_data_ok;
wire [31:0] icache_mem_rdata;

// Raw responses from the two physical SRAM controllers.
wire        addr_ok_base_ram;
wire        data_ok_base_ram;
wire [31:0] rdata_base_ram;
wire        addr_ok_ext_ram;
wire        data_ok_ext_ram;
wire [31:0] rdata_ext_ram;


wire        data_sram_en;
wire [ 3:0] data_sram_wen;
wire [31:0] data_sram_addr;
wire [31:0] data_sram_wdata;
wire        data_sram_ext_store_fast;
wire        data_sram_base_load_fast;
wire        data_sram_ext_c_load_early_valid;
wire        data_sram_ext_c_load_early_issue;
wire [31:0] data_sram_ext_c_load_early_addr;
wire        data_sram_ext_store_ready;
reg  [31:0] data_sram_rdata;
wire        data_sram_data_ok;
reg         ext_read_forward_valid;
wire [31:0] cpu_data_sram_rdata;
// An early ExtRAM completion advances the load into MEM on the same edge that
// the SRAM controller captures its input. During the following cycle, forward
// that controller register directly; BaseRAM and I-cache never use this path.
assign cpu_data_sram_rdata = ext_read_forward_valid
                           ? rdata_ext_ram
                           : data_sram_rdata;
wire [31:0] debug_wb_pc;
wire [ 3:0] debug_wb_rf_wen;
wire [ 4:0] debug_wb_rf_wnum;
wire [31:0] debug_wb_rf_wdata;
wire [31:0] debug_wb1_pc;
wire [ 3:0] debug_wb1_rf_wen;
wire [ 4:0] debug_wb1_rf_wnum;
wire [31:0] debug_wb1_rf_wdata;

assign leds[15:0] = debug_wb_pc[17:2];
assign {dpy1[7:0],dpy0[7:0]} = 16'b0;
    
    
// CPU, cache, SRAM controllers and UART remain in one MMCM-generated clock
// domain. SYSTEM_CLOCK_HZ must match the MMCM output frequency.
wire locked;
wire clk_sys_generated;
wire clk_20M_unused;
`ifdef SIMULATION
assign clk_sys_generated = clk_50M;
assign clk_20M_unused    = clk_50M;
assign locked            = ~reset_btn;
`else
// Instantiate 7-series clocking primitives directly so the submission is
// independent of the Vivado version used to generate a Clock Wizard XCI.
// 50 MHz / 1 * 15.25 = 762.5 MHz VCO
// 762.5 MHz / 6.25    = 122 MHz system clock
// 762.5 MHz / 45       = 16.944 MHz unused auxiliary clock
wire clkfb_mmcm;
wire clkfb_global;
wire clk_120M_mmcm;
wire clk_20M_mmcm;

MMCME2_BASE #(
   .BANDWIDTH            ("OPTIMIZED"),
   .CLKFBOUT_MULT_F      (20.000),
   .CLKFBOUT_PHASE       (0.000),
   .CLKIN1_PERIOD        (20.000),
   .CLKOUT0_DIVIDE_F     (8.000),
   .CLKOUT0_DUTY_CYCLE   (0.500),
   .CLKOUT0_PHASE        (0.000),
   .CLKOUT1_DIVIDE       (45),
   .CLKOUT1_DUTY_CYCLE   (0.500),
   .CLKOUT1_PHASE        (0.000),
   .DIVCLK_DIVIDE        (1),
   .REF_JITTER1          (0.010),
   .STARTUP_WAIT         ("FALSE")
) clock_mmcm (
   .CLKFBOUT             (clkfb_mmcm),
   .CLKOUT0              (clk_120M_mmcm),
   .CLKOUT1              (clk_20M_mmcm),
   .LOCKED               (locked),
   .CLKFBIN              (clkfb_global),
   .CLKIN1               (clk_50M),
   .PWRDWN               (1'b0),
   .RST                  (reset_btn)
);

BUFG clock_feedback_buf (
   .I (clkfb_mmcm),
   .O (clkfb_global)
);

BUFG clock_120M_buf (
   .I (clk_120M_mmcm),
   .O (clk_sys_generated)
);

BUFG clock_20M_buf (
   .I (clk_20M_mmcm),
   .O (clk_20M_unused)
);
`endif

wire sys_clk;
assign sys_clk = clk_sys_generated;

// Assert reset immediately while the button is pressed or the PLL is not
// locked.  Deassert it synchronously after two stable sys_clk edges.
wire reset_async;
reg  [1:0] reset_pipe = 2'b11;
wire sys_reset;
wire sys_resetn;

assign reset_async = reset_btn | ~locked;

always @(posedge sys_clk or posedge reset_async) begin
   if (reset_async)
      reset_pipe <= 2'b11;
   else
      reset_pipe <= {reset_pipe[0], 1'b0};
end

assign sys_reset  = reset_pipe[1];
assign sys_resetn = ~sys_reset;

// Data address decoding.  UART addresses deliberately match neither RAM;
// they will be handled by the MMIO UART in the next stage.
wire data_req_base;
wire data_req_ext;
wire data_req_uart;
assign data_req_base = data_sram_en &&
                       (data_sram_addr[31:22] == 10'h200);
assign data_req_ext  = data_sram_en &&
                       (data_sram_addr[31:22] == 10'h201);
assign data_req_uart = data_sram_en &&
                       ((data_sram_addr == 32'hBFD0_03F8) ||
                        (data_sram_addr == 32'hBFD0_03FC));

wire        uart_data_ok;
wire [31:0] uart_rdata;
reg         uart_req_pending;
reg  [ 3:0] uart_req_wen;
reg  [31:0] uart_req_addr;
reg  [31:0] uart_req_wdata;
reg         uart_resp_valid;
reg  [31:0] uart_resp_rdata;

// One-entry posted-write buffer for ExtRAM.  A CPU store is complete once its
// address/data/byte enables are safely captured here; the asynchronous SRAM
// write then runs in the background.  ExtRAM loads and following stores remain
// ordered because the buffered transaction owns the physical controller until
// data_ok_ext_ram.
reg         ext_store_valid;
reg  [31:0] ext_store_addr;
reg  [31:0] ext_store_wdata;
reg  [ 3:0] ext_store_wstrb;
wire        ext_store_request;
wire        ext_store_accept;
wire        ext_ctrl_req;
wire        ext_ctrl_wr;
wire [31:0] ext_ctrl_addr;
wire [31:0] ext_ctrl_wdata;
wire [ 3:0] ext_ctrl_wstrb;
wire        ext_store_physical_done;
wire        ext_direct_done;
wire        ext_read_request;
wire        ext_store_load_forward_match;
wire        ext_store_load_forward_early_match;
wire        ext_store_load_forward_accept;
wire        ext_store_buffer_word_match;
wire        ext_last_store_word_match;
wire        ext_store_buffer_early_word_match;
wire        ext_last_store_early_word_match;
wire [31:0] ext_store_load_forward_value;
reg         ext_store_load_forward_pending;
reg  [31:0] ext_store_load_forward_data;
reg         ext_last_store_valid;
reg  [31:0] ext_last_store_addr;
reg  [31:0] ext_last_store_data;
wire        ext_read_cache_hit;
wire [31:0] ext_read_cache_data;
wire        ext_read_cache_accept;
wire        ext_b_read_cache_usable_hit;
reg         ext_read_cache_pending;
reg  [31:0] ext_read_cache_pending_data;
wire        ext_c_cache_hit;
wire [31:0] ext_c_cache_data;
wire        ext_c_cache_accept;
reg         ext_c_cache_pending;
wire        ext_c_cache_early_hit;
wire        ext_c_cache_early_accept;
reg         ext_c_cache_early_pending;
wire        ext_c_cache_store_event;
wire [31:0] ext_c_cache_store_addr;
wire [31:0] ext_c_cache_store_data;
wire [ 3:0] ext_c_cache_store_wstrb_n;
reg         ext_c_store_update_pending;
reg  [31:0] ext_c_store_update_addr;
reg  [31:0] ext_c_store_update_data;
reg  [ 3:0] ext_c_store_update_wstrb_n;
reg         ext_load_pending;
reg  [31:0] ext_load_pending_addr;
wire        ext_cache_fill_valid;
wire        ext_cache_invalidate_valid;
wire [31:0] ext_cache_invalidate_addr;
wire        ext_uncached_request;
wire        ext_cache_invalidate_event;
wire [31:0] ext_cache_invalidate_event_addr;
reg         ext_cache_invalidate_pending;
reg  [31:0] ext_cache_invalidate_pending_addr;
wire        ext_read_cache_usable_hit;

assign ext_store_request = data_req_ext && (|data_sram_wen);
assign ext_read_request  = data_req_ext && !(|data_sram_wen);
assign data_sram_ext_store_ready = !ext_store_valid;
// A posted full-word store is already architecturally visible even while the
// physical SRAM pulse is still in flight.  Forward an immediately following
// same-word load from the registered write-buffer payload.  This is the normal
// store-to-load rule for any ExtRAM address; partial stores conservatively wait
// for the physical write and subsequent read so byte merging remains exact.
assign ext_store_buffer_word_match = ext_store_valid &&
                  (ext_store_wstrb == 4'b0000) &&
                  (data_sram_addr[21:2] == ext_store_addr[21:2]);
assign ext_last_store_word_match = ext_last_store_valid &&
                  (data_sram_addr[21:2] == ext_last_store_addr[21:2]);
assign ext_store_load_forward_match = ext_read_request &&
                  (ext_store_buffer_word_match || ext_last_store_word_match);
assign ext_store_buffer_early_word_match = ext_store_valid &&
                  (ext_store_wstrb == 4'b0000) &&
                  (data_sram_ext_c_load_early_addr[21:2] ==
                   ext_store_addr[21:2]);
assign ext_last_store_early_word_match = ext_last_store_valid &&
                  (data_sram_ext_c_load_early_addr[21:2] ==
                   ext_last_store_addr[21:2]);
assign ext_store_load_forward_early_match =
                  data_sram_ext_c_load_early_issue &&
                  (ext_store_buffer_early_word_match ||
                   ext_last_store_early_word_match);
assign ext_store_load_forward_accept =
                                       ext_store_load_forward_early_match &&
                                       !ext_store_load_forward_pending;
assign ext_store_load_forward_value = ext_store_buffer_early_word_match
                                    ? ext_store_wdata
                                    : ext_last_store_data;
// Use the CPU's conservative predecoded proof instead of feeding the 32-bit
// AGU result back into global ready.  Boundary stores fall back to data_ok.
assign ext_store_accept  = data_sram_ext_store_fast &&
                           (|data_sram_wen) &&
                           data_sram_ext_store_ready;
// Cache hits are decided one stage early from a dependency-checked ID address.
// EX therefore sees only registered pending bits; no asynchronous tag lookup
// feeds the ExtRAM controller request/CE path.
assign ext_b_read_cache_usable_hit = 1'b0;
assign ext_read_cache_usable_hit = 1'b0;
assign ext_read_cache_accept = ENABLE_EXT_READ_CACHE &&
                               data_sram_ext_c_load_early_issue &&
                               !ext_store_load_forward_early_match &&
                               !ext_cache_invalidate_event &&
                               ext_read_cache_hit &&
                               !ext_read_cache_pending &&
                               !ext_c_cache_early_pending;
assign ext_c_cache_accept = 1'b0;
assign ext_c_cache_early_accept = ENABLE_EXT_READ_CACHE &&
                                  data_sram_ext_c_load_early_issue &&
                                  !ext_store_load_forward_early_match &&
                                  !ext_cache_invalidate_event &&
                                  !ext_c_store_update_pending &&
                                  !ext_read_cache_hit &&
                                  ext_c_cache_early_hit &&
                                  !ext_c_cache_early_pending;
assign ext_uncached_request = data_req_ext &&
                              !ext_store_load_forward_pending &&
                              !ext_read_cache_pending &&
                              !ext_c_cache_early_pending;

// Launch the newly accepted store directly when the controller is idle.  If
// it is still finishing the previous write, the registered entry keeps the
// request stable until the controller can accept it.
assign ext_ctrl_req   = ext_store_valid || ext_store_accept ||
                        ext_uncached_request;
assign ext_ctrl_wr    = ext_store_valid || ext_store_accept ||
                        ext_store_request;
assign ext_ctrl_addr  = ext_store_valid ? ext_store_addr  :
                        ext_store_accept ? data_sram_addr  :
                                           data_sram_addr;
assign ext_ctrl_wdata = ext_store_valid ? ext_store_wdata :
                                           data_sram_wdata;
assign ext_ctrl_wstrb = ext_store_valid ? ext_store_wstrb :
                                           ~data_sram_wen;
assign ext_store_physical_done = ext_store_valid &&
                                 data_ok_ext_ram;
assign ext_direct_done = data_ok_ext_ram && ext_load_pending;
// The controller register is updated on the early-completion edge. Fill the
// read cache one cycle later so it also consumes registered data only.
assign ext_cache_fill_valid = ENABLE_EXT_READ_CACHE &&
                              ext_read_forward_valid;
// A posted store becomes architecturally visible as soon as it enters the
// buffer, so invalidate then rather than waiting for the physical controller.
// Conservative stores invalidate when the SRAM controller accepts them.
assign ext_cache_invalidate_event =
                     ext_store_accept ||
                     (addr_ok_ext_ram && ext_ctrl_wr &&
                     !ext_store_valid && !ext_store_accept);
assign ext_cache_invalidate_event_addr = ext_store_accept
                                       ? data_sram_addr
                                       : ext_ctrl_addr;
assign ext_cache_invalidate_valid = ENABLE_EXT_READ_CACHE &&
                                    ext_cache_invalidate_pending;
assign ext_cache_invalidate_addr = ext_cache_invalidate_pending_addr;
assign ext_c_cache_store_event = ENABLE_EXT_READ_CACHE &&
                                 ext_cache_invalidate_event;
assign ext_c_cache_store_addr = ext_cache_invalidate_event_addr;
assign ext_c_cache_store_data = ext_store_accept
                              ? data_sram_wdata : ext_ctrl_wdata;
assign ext_c_cache_store_wstrb_n = ext_store_accept
                                 ? ~data_sram_wen : ext_ctrl_wstrb;

ext_word_cache #(
   .INDEX_BITS(7)
) u_ext_word_cache (
   .clk               (sys_clk),
   .reset             (sys_reset),
   .lookup_addr       (data_sram_ext_c_load_early_addr),
   .lookup_hit        (ext_read_cache_hit),
   .lookup_data       (ext_read_cache_data),
   .fill_valid        (ext_cache_fill_valid),
   .fill_addr         (ext_load_pending_addr),
   .fill_data         (rdata_ext_ram),
   .invalidate_valid  (ext_cache_invalidate_valid),
   .invalidate_addr   (ext_cache_invalidate_addr)
);

ext_sequential_store_cache u_ext_sequential_store_cache (
   .clk               (sys_clk),
   .reset             (sys_reset),
   .lookup_addr       (data_sram_addr),
   .lookup_hit        (ext_c_cache_hit),
   .lookup_read_enable(ext_c_cache_accept),
   .lookup_data       (ext_c_cache_data),
   .early_lookup_valid(data_sram_ext_c_load_early_issue),
   .early_lookup_addr (data_sram_ext_c_load_early_addr),
   .early_lookup_hit  (ext_c_cache_early_hit),
   .fill_valid        (ext_cache_fill_valid),
   .fill_addr         (ext_load_pending_addr),
   .fill_data         (rdata_ext_ram),
   .store_valid       (ext_c_store_update_pending),
   .store_addr        (ext_c_store_update_addr),
   .store_data        (ext_c_store_update_data),
   .store_wstrb_n     (ext_c_store_update_wstrb_n)
);

always @(posedge sys_clk or posedge sys_reset) begin
   if (sys_reset) begin
      ext_read_cache_pending      <= 1'b0;
      ext_read_cache_pending_data <= 32'b0;
      ext_store_load_forward_pending <= 1'b0;
      ext_last_store_valid        <= 1'b0;
      ext_c_cache_pending         <= 1'b0;
      ext_c_cache_early_pending   <= 1'b0;
      ext_load_pending            <= 1'b0;
      ext_load_pending_addr       <= 32'b0;
      ext_read_forward_valid      <= 1'b0;
      ext_cache_invalidate_pending <= 1'b0;
      ext_cache_invalidate_pending_addr <= 32'b0;
      ext_c_store_update_pending <= 1'b0;
      ext_c_store_update_addr <= 32'b0;
      ext_c_store_update_data <= 32'b0;
      ext_c_store_update_wstrb_n <= 4'b1111;
   end
   else begin
      // ext_direct_done is the rd2 interval. The register becomes valid after
      // its exit edge and remains selected throughout the load's MEM cycle.
      ext_read_forward_valid <= ext_direct_done;

      // Sample the asynchronous cache output every cycle.  Only the pending
      // valid bit makes a sample architecturally visible, so this is exactly
      // equivalent to enabling the data bank on ext_read_cache_accept.  It
      // also keeps the multi-level tag-hit equation off the high-fanout CE of
      // all 32 data flops; the one-bit pending register still qualifies the
      // response on the following cycle.
      ext_read_cache_pending_data <= ext_read_cache_data;

      if (ext_store_load_forward_pending)
         ext_store_load_forward_pending <= 1'b0;
      if (ext_store_load_forward_accept) begin
         ext_store_load_forward_pending <= 1'b1;
         ext_store_load_forward_data <= ext_store_load_forward_value;
      end

      // Keep the most recently accepted full-word store as a coherent bypass
      // entry even after its physical pulse finishes.  This covers SRAM write
      // recovery/turnaround without making correctness depend on board timing.
      if (ext_cache_invalidate_event) begin
         if (ext_c_cache_store_wstrb_n == 4'b0000) begin
            ext_last_store_valid <= 1'b1;
            ext_last_store_addr <= ext_c_cache_store_addr;
            ext_last_store_data <= ext_c_cache_store_data;
         end
         else if (ext_last_store_valid &&
                  (ext_last_store_addr[21:2] ==
                   ext_c_cache_store_addr[21:2])) begin
            ext_last_store_valid <= 1'b0;
         end
      end

      if (ext_read_cache_pending)
         ext_read_cache_pending <= 1'b0;
      if (ext_read_cache_accept) begin
         ext_read_cache_pending <= 1'b1;
      end
      if (ext_c_cache_pending)
         ext_c_cache_pending <= 1'b0;
      if (ext_c_cache_accept)
         ext_c_cache_pending <= 1'b1;
      if (ext_c_cache_early_pending)
         ext_c_cache_early_pending <= 1'b0;
      if (ext_c_cache_early_accept)
         ext_c_cache_early_pending <= 1'b1;

      if (ext_direct_done)
         ext_load_pending <= 1'b0;
      if (addr_ok_ext_ram && !ext_ctrl_wr) begin
         ext_load_pending      <= 1'b1;
         ext_load_pending_addr <= ext_ctrl_addr;
      end

      if (ext_cache_invalidate_pending)
         ext_cache_invalidate_pending <= 1'b0;
      if (ENABLE_EXT_READ_CACHE && ext_cache_invalidate_event) begin
         ext_cache_invalidate_pending <= 1'b1;
         ext_cache_invalidate_pending_addr <=
                                      ext_cache_invalidate_event_addr;
      end

      // Decouple the accepted CPU store/AGU path from the sequential-cache
      // row/tag update.  The cache is only a write-through shadow, so delaying
      // its update by one cycle does not delay architectural store completion.
      // Cache hits are gated above while either the source event or this
      // registered update is pending, including conservative partial stores.
      ext_c_store_update_pending <= ENABLE_EXT_READ_CACHE &&
                                    ext_c_cache_store_event;
      if (ENABLE_EXT_READ_CACHE && ext_c_cache_store_event) begin
         ext_c_store_update_addr <= ext_c_cache_store_addr;
         ext_c_store_update_data <= ext_c_cache_store_data;
         ext_c_store_update_wstrb_n <= ext_c_cache_store_wstrb_n;
      end
   end
end

always @(posedge sys_clk or posedge sys_reset) begin
   if (sys_reset) begin
      ext_store_valid <= 1'b0;
      ext_store_addr  <= 32'b0;
      ext_store_wdata <= 32'b0;
      ext_store_wstrb <= 4'b1111;
   end
   else begin
      if (ext_store_physical_done)
         ext_store_valid <= 1'b0;

      if (ext_store_accept) begin
         ext_store_valid <= 1'b1;
         ext_store_addr  <= data_sram_addr;
         ext_store_wdata <= data_sram_wdata;
         ext_store_wstrb <= ~data_sram_wen;
      end
   end
end

// BaseRAM is shared by instruction fetches and CPU data accesses.  Latch one
// selected request until the SRAM controller returns data_ok, so its owner,
// address and write controls cannot change in the middle of a transaction.
reg         base_arb_busy;
reg         base_arb_is_data;
reg         base_arb_is_prefetch;
reg         base_arb_wr;
reg  [31:0] base_arb_addr;
reg  [31:0] base_arb_wdata;
reg  [ 3:0] base_arb_wstrb;

// Two-entry sequential data stream buffer. Alternating BaseRAM loads and work
// on another slave leave idle BaseRAM cycles that can fetch future words.
// Address tags keep the speculation transparent to non-sequential code.
reg         base_stream_valid0;
reg  [31:0] base_stream_addr0;
reg  [31:0] base_stream_data0;
reg         base_stream_valid1;
reg  [31:0] base_stream_addr1;
reg  [31:0] base_stream_data1;
reg         base_stream_next_valid;
reg  [31:0] base_stream_next_addr;
reg         base_stream_hit_pending;
reg  [31:0] base_stream_hit_data;
reg         base_stream_inflight_demand;
reg         base_stream_advance_pending;

wire        base_read_request;
wire        base_fast_read_request;
wire        base_stream_hit0;
wire        base_stream_hit1;
wire        base_stream_buffer_match;
wire        base_stream_hit_accept;
wire        base_stream_inflight_match;
wire        base_stream_prefetch_can_launch;
wire        base_stream_prefetch_complete;
wire        base_stream_prefetch_demand_done;
wire        base_stream_normal_read_done;
wire        base_stream_write_accept;
wire        base_data_launch;

assign base_read_request = data_req_base && !(|data_sram_wen);
assign base_fast_read_request = data_sram_en &&
                                !(|data_sram_wen) &&
                                data_sram_base_load_fast;
// BaseRAM ultimately receives only address[21:2].  Compare that physical word
// address here as well; the upper virtual segment bits and aligned low bits
// cannot distinguish two locations in this SRAM and only lengthen the
// hit-to-controller control path.
// Keep the comparison exact, but build it as four parallel LUT-sized pieces.
// A monolithic 20-bit equality is otherwise mapped to a serial CARRY4 chain
// on 7-series parts, placing the EX address adder and that carry chain on the
// arbiter launch path.  These intermediate terms are a balanced two-level
// implementation of precisely the same physical-word comparison.
(* KEEP = "TRUE" *) wire base_hit0_eq0 =
                          (base_stream_addr0[ 6: 2] == data_sram_addr[ 6: 2]);
(* KEEP = "TRUE" *) wire base_hit0_eq1 =
                          (base_stream_addr0[11: 7] == data_sram_addr[11: 7]);
(* KEEP = "TRUE" *) wire base_hit0_eq2 =
                          (base_stream_addr0[16:12] == data_sram_addr[16:12]);
(* KEEP = "TRUE" *) wire base_hit0_eq3 =
                          (base_stream_addr0[21:17] == data_sram_addr[21:17]);
(* KEEP = "TRUE" *) wire base_hit1_eq0 =
                          (base_stream_addr1[ 6: 2] == data_sram_addr[ 6: 2]);
(* KEEP = "TRUE" *) wire base_hit1_eq1 =
                          (base_stream_addr1[11: 7] == data_sram_addr[11: 7]);
(* KEEP = "TRUE" *) wire base_hit1_eq2 =
                          (base_stream_addr1[16:12] == data_sram_addr[16:12]);
(* KEEP = "TRUE" *) wire base_hit1_eq3 =
                          (base_stream_addr1[21:17] == data_sram_addr[21:17]);
assign base_stream_hit0 = base_stream_valid0 && base_hit0_eq0 &&
                          base_hit0_eq1 && base_hit0_eq2 && base_hit0_eq3;
assign base_stream_hit1 = base_stream_valid1 && base_hit1_eq0 &&
                          base_hit1_eq1 && base_hit1_eq2 && base_hit1_eq3;
assign base_stream_buffer_match = base_stream_hit0 || base_stream_hit1;
// A registered hit response avoids rebuilding the AGU/tag-compare/allowin
// combinational path that was removed to reach 90 MHz.
assign base_stream_hit_accept = base_fast_read_request &&
                                !base_stream_hit_pending &&
                                !(base_arb_busy && base_arb_is_data) &&
                                base_stream_buffer_match;
// If the CPU asks for the word currently being prefetched, let that physical
// transaction satisfy the demand directly instead of reading it twice.
assign base_stream_inflight_match = base_fast_read_request &&
                                    base_arb_busy &&
                                    base_arb_is_prefetch &&
                                    (base_arb_addr[21:2] ==
                                     data_sram_addr[21:2]);
assign base_stream_prefetch_can_launch =
                                    base_stream_next_valid &&
                                    !(base_stream_valid0 &&
                                      base_stream_valid1);
// Every consumer of this signal is already in the !base_arb_busy case.  In
// that state an inflight match is impossible and hit_accept reduces exactly
// to the expression below.  Writing the idle-state equation directly avoids
// feeding ownership-state muxing back into the arbiter launch register.
assign base_data_launch = data_req_base &&
                          !base_stream_hit_pending &&
                          !(base_fast_read_request &&
                            base_stream_buffer_match);

// When the arbiter is idle, drive the selected request directly into the SRAM
// controller on the same cycle in which ownership is registered.  The
// registered fields continue to hold the transaction stable after that edge.
wire        base_direct_data;
wire        base_direct_icache;
wire        base_direct_prefetch;
wire        base_ctrl_req;
wire        base_ctrl_is_data;
wire        base_ctrl_is_prefetch;
wire        base_ctrl_wr;
wire [31:0] base_ctrl_addr;
wire [31:0] base_ctrl_wdata;
wire [ 3:0] base_ctrl_wstrb;

// CPU data requests are first captured by the common arbiter.  The sequential
// read buffer hides this single launch cycle after the initial miss, while the
// register boundary keeps the EX memory-control cone out of the asynchronous
// SRAM pin registers.
assign base_direct_data   = 1'b0;
// Do not make a new instruction/prefetch launch wait on the complete
// data-buffer tag comparison.  Any CPU BaseRAM request owns this arbitration
// cycle, including a buffered hit; other physical traffic may start on the
// next cycle after that registered hit is delivered.
assign base_direct_icache = !base_arb_busy && !data_req_base &&
                            icache_mem_req_valid;
assign base_direct_prefetch = !base_arb_busy &&
                              !data_req_base &&
                              !icache_mem_req_valid &&
                              base_stream_prefetch_can_launch;
assign base_ctrl_req      = base_arb_busy ||
                            base_direct_data || base_direct_icache ||
                            base_direct_prefetch;
assign base_ctrl_is_data  = base_arb_busy ? base_arb_is_data :
                                             base_direct_data;
assign base_ctrl_is_prefetch = base_arb_busy ? base_arb_is_prefetch :
                                                base_direct_prefetch;
assign base_ctrl_wr       = base_arb_busy ? base_arb_wr :
                            base_direct_data ? |data_sram_wen : 1'b0;
assign base_ctrl_addr     = base_arb_busy ? base_arb_addr :
                            base_direct_data ? data_sram_addr :
                            base_direct_icache ? icache_mem_req_addr :
                                                 base_stream_next_addr;
assign base_ctrl_wdata    = base_arb_busy ? base_arb_wdata :
                            base_direct_data ? data_sram_wdata : 32'b0;
assign base_ctrl_wstrb    = base_arb_busy ? base_arb_wstrb :
                            base_direct_data ? ~data_sram_wen : 4'b0000;

always @(posedge sys_clk or posedge sys_reset) begin
   if (sys_reset) begin
      base_arb_busy    <= 1'b0;
      base_arb_is_data <= 1'b0;
      base_arb_is_prefetch <= 1'b0;
      base_arb_wr      <= 1'b0;
      base_arb_addr    <= 32'b0;
      base_arb_wdata   <= 32'b0;
      base_arb_wstrb   <= 4'b1111;
   end
   else if (!base_arb_busy) begin
      // Data gets priority so a stalled load/store can always make progress.
      if (base_data_launch) begin
         base_arb_busy    <= 1'b1;
         base_arb_is_data <= 1'b1;
         base_arb_is_prefetch <= 1'b0;
         base_arb_wr      <= |data_sram_wen;
         base_arb_addr    <= data_sram_addr;
         base_arb_wdata   <= data_sram_wdata;
         base_arb_wstrb   <= ~data_sram_wen;
      end
       else if (icache_mem_req_valid) begin
          base_arb_busy    <= 1'b1;
          base_arb_is_data <= 1'b0;
          base_arb_is_prefetch <= 1'b0;
          base_arb_wr      <= 1'b0;
          base_arb_addr    <= icache_mem_req_addr;
          base_arb_wdata   <= 32'b0;
          base_arb_wstrb   <= 4'b0000;
      end
      else if (base_stream_prefetch_can_launch) begin
         base_arb_busy        <= 1'b1;
         base_arb_is_data     <= 1'b0;
         base_arb_is_prefetch <= 1'b1;
         base_arb_wr          <= 1'b0;
         base_arb_addr        <= base_stream_next_addr;
         base_arb_wdata       <= 32'b0;
         base_arb_wstrb       <= 4'b0000;
      end
   end
   else if (data_ok_base_ram) begin
      base_arb_busy <= 1'b0;
   end
end

assign icache_mem_addr_ok = base_ctrl_req && !base_ctrl_is_data &&
                            !base_ctrl_is_prefetch &&
                            addr_ok_base_ram;
assign icache_mem_data_ok = base_arb_busy && !base_arb_is_data &&
                            !base_arb_is_prefetch &&
                            data_ok_base_ram;
assign icache_mem_rdata   = rdata_base_ram;

// A completed CPU data write to BaseRAM may modify code loaded by Monitor.
// Invalidate the matching instruction-cache line after the physical write.
wire icache_invalidate_valid;
assign icache_invalidate_valid = base_arb_busy && base_arb_is_data &&
                                  base_arb_wr && data_ok_base_ram;

// Select a completion from the slave that owns a registered transaction,
// rather than decoding the current EX address again. This cuts the former
// ALU-address -> decoder -> data_ok -> EX/ID/IF allowin combinational path.
wire base_data_done;
wire ext_data_done;
wire uart_data_done;
assign base_data_done = base_arb_busy && base_arb_is_data &&
                        data_ok_base_ram;
assign base_stream_prefetch_complete = base_arb_busy &&
                                       base_arb_is_prefetch &&
                                       data_ok_base_ram;
assign base_stream_prefetch_demand_done =
                                       base_stream_prefetch_complete &&
                                       base_stream_inflight_demand;
assign base_stream_normal_read_done = base_data_done && !base_arb_wr;
assign base_stream_write_accept = !base_arb_busy &&
                                  base_data_launch &&
                                  (|data_sram_wen);
// Fast posted stores complete through the dedicated registered-ready path
// wired directly back to EX. Do not also fold ext_store_accept into the
// generic data_ok tree: EX ignores that tree for a proven fast store, while
// retaining it creates a false AGU/wstrb -> data_ok -> allowin feedback path.
// Loads and conservative boundary stores still complete on physical data_ok.
// A buffered store's physical completion is excluded so it cannot acknowledge
// a younger memory instruction.
assign ext_data_done  = data_ok_ext_ram && !ext_store_valid;
assign uart_data_done = uart_resp_valid;
assign data_sram_data_ok = base_data_done |
                           base_stream_hit_pending |
                           base_stream_prefetch_demand_done |
                           ext_store_load_forward_pending |
                           ext_read_cache_pending |
                           ext_c_cache_early_pending |
                           ext_c_cache_pending |
                           ext_data_done  |
                           uart_data_done;

// Manage the speculative words independently from the SRAM controller.  A
// demand miss restarts the sequential stream at address+4.  Any BaseRAM write
// discards speculative data so self-modifying Monitor operations stay correct.
always @(posedge sys_clk or posedge sys_reset) begin
   if (sys_reset) begin
      base_stream_valid0      <= 1'b0;
      base_stream_addr0       <= 32'b0;
      base_stream_data0       <= 32'b0;
      base_stream_valid1      <= 1'b0;
      base_stream_addr1       <= 32'b0;
      base_stream_data1       <= 32'b0;
      base_stream_next_valid  <= 1'b0;
      base_stream_next_addr   <= 32'b0;
      base_stream_hit_pending <= 1'b0;
      base_stream_hit_data    <= 32'b0;
      base_stream_inflight_demand <= 1'b0;
      base_stream_advance_pending <= 1'b0;
   end
   else begin
      // Advance the sequential address one cycle after ownership is assigned.
      // The SRAM controller remains busy for several cycles, so this register
      // cut cannot delay or duplicate the next prefetch. It only removes the
      // AGU/tag/arbitration cone from the next-address register enable.
      base_stream_advance_pending <= base_direct_prefetch;

      // A buffered response is presented for exactly one cycle.
      if (base_stream_hit_pending)
         base_stream_hit_pending <= 1'b0;

      if (base_stream_hit_accept) begin
         base_stream_hit_pending <= 1'b1;
         if (base_stream_hit0) begin
            base_stream_hit_data <= base_stream_data0;
            base_stream_valid0   <= 1'b0;
         end
         else begin
            base_stream_hit_data <= base_stream_data1;
            base_stream_valid1   <= 1'b0;
         end
      end

      // The asynchronous SRAM transaction already spans multiple cycles.
      // Capture a matching CPU demand during that existing wait interval so
      // completion no longer contains AGU -> address compare -> global
      // pipeline-ready logic. This adds no stage to the normal demand path.
      if (base_stream_prefetch_complete)
         base_stream_inflight_demand <= 1'b0;
      else if (base_stream_inflight_match)
         base_stream_inflight_demand <= 1'b1;

      // base_arb_busy is already set while this pulse is consumed, preventing
      // another prefetch from observing the old next address.
      if (base_stream_advance_pending) begin
         if (base_stream_next_addr[21:2] == 20'hfffff) begin
            base_stream_next_valid <= 1'b0;
         end
         else begin
            base_stream_next_addr <= base_stream_next_addr + 32'd4;
         end
      end

      if (base_stream_prefetch_complete &&
          !base_stream_prefetch_demand_done) begin
         if (!base_stream_valid0) begin
            base_stream_valid0 <= 1'b1;
            base_stream_addr0  <= base_arb_addr;
            base_stream_data0  <= rdata_base_ram;
         end
         else if (!base_stream_valid1) begin
            base_stream_valid1 <= 1'b1;
            base_stream_addr1  <= base_arb_addr;
            base_stream_data1  <= rdata_base_ram;
         end
      end

      if (base_stream_normal_read_done) begin
         base_stream_valid0 <= 1'b0;
         base_stream_valid1 <= 1'b0;
         if (base_arb_addr[21:2] == 20'hfffff) begin
            base_stream_next_valid <= 1'b0;
         end
         else begin
            base_stream_next_valid <= 1'b1;
            base_stream_next_addr  <= base_arb_addr + 32'd4;
         end
      end

      if (base_stream_write_accept) begin
         base_stream_valid0     <= 1'b0;
         base_stream_valid1     <= 1'b0;
         base_stream_next_valid <= 1'b0;
      end
   end
end

// Register UART ownership and request fields. The extra request cycle keeps
// MMIO address decoding out of the global pipeline-ready path.
always @(posedge sys_clk or posedge sys_reset) begin
   if (sys_reset) begin
      uart_req_pending <= 1'b0;
      uart_req_wen     <= 4'b0;
      uart_req_addr    <= 32'b0;
      uart_req_wdata   <= 32'b0;
   end
   else if (!uart_req_pending) begin
      // uart_resp_valid acknowledges the old EX request during this cycle.
      // Do not capture that still-visible request again before EX advances.
      if (!uart_resp_valid && data_req_uart) begin
         uart_req_pending <= 1'b1;
         uart_req_wen     <= data_sram_wen;
         uart_req_addr    <= data_sram_addr;
         uart_req_wdata   <= data_sram_wdata;
      end
   end
   else if (uart_data_ok) begin
      uart_req_pending <= 1'b0;
   end
end

// Cut the UART address/status decoder out of the global EX -> ID allowin
// feedback path. The raw peripheral completion is captured here, then exposed
// to the CPU as one registered pulse. Capture rdata at the same boundary so a
// receive-pop cannot change the value before MEM consumes it.
always @(posedge sys_clk or posedge sys_reset) begin
   if (sys_reset) begin
      uart_resp_valid <= 1'b0;
      uart_resp_rdata <= 32'b0;
   end
   else begin
      uart_resp_valid <= uart_req_pending && uart_data_ok;
      if (uart_req_pending && uart_data_ok)
         uart_resp_rdata <= uart_rdata;
   end
end

// The CPU consumes load data in MEM, one cycle after EXE observes data_ok.
// Keep the selected slave response alive across that pipeline boundary.
always @(posedge sys_clk or posedge sys_reset) begin
   if (sys_reset) begin
      data_sram_rdata <= 32'b0;
   end
   else if (data_sram_data_ok) begin
      if (base_data_done)
         data_sram_rdata <= rdata_base_ram;
      else if (base_stream_prefetch_demand_done)
         data_sram_rdata <= rdata_base_ram;
      else if (base_stream_hit_pending)
         data_sram_rdata <= base_stream_hit_data;
      else if (ext_store_load_forward_pending)
         data_sram_rdata <= ext_store_load_forward_data;
      else if (ext_read_cache_pending)
         data_sram_rdata <= ext_read_cache_pending_data;
      else if (ext_c_cache_early_pending)
         data_sram_rdata <= ext_c_cache_data;
      else if (ext_c_cache_pending)
         data_sram_rdata <= ext_c_cache_data;
      else if (uart_data_done)
         data_sram_rdata <= uart_resp_rdata;
   end
end

uart_mmio #(
   .CLK_FREQ (`SYSTEM_CLOCK_HZ),
   .BAUD     (9_600)
) uart0 (
   .clk      (sys_clk),
   .reset    (sys_reset),
   .valid    (uart_req_pending),
   .wen      (uart_req_wen),
   .addr     (uart_req_addr),
   .wdata    (uart_req_wdata),
   .rdata    (uart_rdata),
   .data_ok  (uart_data_ok),
   .rxd      (rxd),
   .txd      (txd)
);

cache #(
   .EXTERNAL_INVALIDATE(1'b1)
) u_icache (
   .clk_g             (sys_clk),
   .resetn            (sys_resetn),
   .invalidate_valid  (icache_invalidate_valid),
   .invalidate_addr   (base_arb_addr),
   .valid             (inst_req_valid),
   .op                (1'b0),
   .index             (inst_req_addr[11:4]),
   .tag               (inst_req_addr[31:12]),
   .offset            (inst_req_addr[3:0]),
   .wstrb             (4'b0),
   .wdata             (32'b0),
   .addr_ok           (inst_addr_ok),
   .data_ok           (inst_data_ok),
   .rdata             (inst_rdata),
   .rdata1_valid      (icache_rdata1_valid),
   .rdata1            (icache_rdata1),
   .rdata2_valid      (icache_rdata2_valid),
   .rdata2            (icache_rdata2),
   .rdata3_valid      (icache_rdata3_valid),
   .rdata3            (icache_rdata3),

   .rd_req            (icache_rd_req),
   .rd_type           (icache_rd_type),
   .rd_addr           (icache_rd_addr),
   .rd_rdy            (icache_rd_rdy),
   .ret_valid         (icache_ret_valid),
   .ret_last          (icache_ret_last),
   .ret_data          (icache_ret_data),

   .wr_req            (icache_wr_req),
   .wr_type           (icache_wr_type),
   .wr_addr           (icache_wr_addr),
   .wr_wstrb          (icache_wr_wstrb),
   .wr_data           (icache_wr_data),
   .wr_rdy            (icache_wr_rdy)
);

icache_sram_adapter u_icache_sram_adapter (
   .clk          (sys_clk),
   .resetn       (sys_resetn),
   .rd_req       (icache_rd_req),
   .rd_type      (icache_rd_type),
   .rd_addr      (icache_rd_addr),
   .rd_rdy       (icache_rd_rdy),
   .ret_valid    (icache_ret_valid),
   .ret_last     (icache_ret_last),
   .ret_data     (icache_ret_data),
   .wr_req       (icache_wr_req),
   .wr_type      (icache_wr_type),
   .wr_addr      (icache_wr_addr),
   .wr_wstrb     (icache_wr_wstrb),
   .wr_data      (icache_wr_data),
   .wr_rdy       (icache_wr_rdy),
   .mem_req_valid(icache_mem_req_valid),
   .mem_req_addr (icache_mem_req_addr),
   .mem_addr_ok  (icache_mem_addr_ok),
   .mem_data_ok  (icache_mem_data_ok),
   .mem_rdata    (icache_mem_rdata)
);

mycpu_top u_mycpu(
   .clk             (sys_clk          ),
   .resetn          (sys_resetn       ),
   .inst_req_valid  (inst_req_valid   ),
   .inst_req_addr   (inst_req_addr    ),
   .inst_addr_ok    (inst_addr_ok     ),
   .inst_data_ok    (inst_data_ok     ),
   .inst_rdata      (inst_rdata       ),
   .inst_rdata1_valid(icache_rdata1_valid),
   .inst_rdata1     (icache_rdata1    ),
   .inst_rdata2_valid(icache_rdata2_valid),
   .inst_rdata2     (icache_rdata2    ),
   .inst_rdata3_valid(icache_rdata3_valid),
   .inst_rdata3     (icache_rdata3    ),
   .inst_cache_miss (icache_rd_req && icache_rd_rdy),
   .inst_invalidate_valid(icache_invalidate_valid),
   .inst_invalidate_addr(base_arb_addr),
   .data_sram_en    (data_sram_en     ),
   .data_sram_wen   (data_sram_wen    ),
   .data_sram_addr  (data_sram_addr   ),
   .data_sram_wdata (data_sram_wdata  ),
   .data_sram_ext_store_fast(data_sram_ext_store_fast),
   .data_sram_base_load_fast(data_sram_base_load_fast),
   .data_sram_ext_c_load_early_valid(data_sram_ext_c_load_early_valid),
   .data_sram_ext_c_load_early_issue(data_sram_ext_c_load_early_issue),
   .data_sram_ext_c_load_early_addr(data_sram_ext_c_load_early_addr),
   .data_sram_ext_store_ready(data_sram_ext_store_ready),
   .data_sram_fusion_fast_valid(base_stream_hit_pending),
   .data_sram_fusion_fast_rdata(base_stream_hit_data),
   .data_sram_rdata (cpu_data_sram_rdata),
   .data_sram_data_ok(data_sram_data_ok),
   .debug_wb_pc       (debug_wb_pc      ),
   .debug_wb_rf_wen   (debug_wb_rf_wen  ),
   .debug_wb_rf_wnum  (debug_wb_rf_wnum ),
   .debug_wb_rf_wdata (debug_wb_rf_wdata),
   .debug_wb1_pc      (debug_wb1_pc      ),
   .debug_wb1_rf_wen  (debug_wb1_rf_wen  ),
   .debug_wb1_rf_wnum (debug_wb1_rf_wnum ),
   .debug_wb1_rf_wdata(debug_wb1_rf_wdata),
   .perf_cycle_count(),
   .perf_retired_inst_count(),
   .perf_single_issue_count(),
   .perf_dual_issue_count(),
   .perf_frontend_starve_count(),
   .perf_load_stall_count(),
   .perf_divide_busy_count(),
   .perf_branch_taken_count(),
   .perf_icache_access_count(),
   .perf_icache_miss_count()
);

sram_ctrl33 #(
   .TWO_CYCLE_WRITE(1'b1)
) base_ram_ctrl(
   .clk             (sys_clk        ),
   .reset           (sys_reset      ),
   .req             (base_ctrl_req  ),
   .wr              (base_ctrl_wr   ),
   .size            (2'b10          ),
   .wstrb           (base_ctrl_wstrb),

   .address_input   (base_ctrl_addr ),
   .data_fsm_to_sram(base_ctrl_wdata),
   .addr_ok         (addr_ok_base_ram),
   .data_ok         (data_ok_base_ram),
   .data_sram_to_fsm(rdata_base_ram ),

   .address_to_sram_output(base_ram_addr),
   .we_to_sram_output(base_ram_we_n),
   .oe_to_sram_output(base_ram_oe_n),
   .ce_to_sram_output(base_ram_ce_n),
   .be_to_sram_output(base_ram_be_n),
   .data_from_to_sram_input_output(base_ram_data),

   .busy_signal_output()
);

sram_ctrl33 #(
   .TWO_CYCLE_WRITE      (1'b1),
   .EARLY_REGISTERED_READ(1'b1)
) ext_ram_ctrl(
   .clk             (sys_clk        ),
   .reset           (sys_reset      ),
   .req             (ext_ctrl_req   ),
   .wr              (ext_ctrl_wr    ),
   .size            (2'b10          ),
   .wstrb           (ext_ctrl_wstrb ),

   .address_input   (ext_ctrl_addr  ),
   .data_fsm_to_sram(ext_ctrl_wdata),
   .addr_ok         (addr_ok_ext_ram),
   .data_ok         (data_ok_ext_ram),
   .data_sram_to_fsm(rdata_ext_ram  ),

   .address_to_sram_output(ext_ram_addr),
   .we_to_sram_output(ext_ram_we_n),
   .oe_to_sram_output(ext_ram_oe_n),
   .ce_to_sram_output(ext_ram_ce_n),
   .be_to_sram_output(ext_ram_be_n),
   .data_from_to_sram_input_output(ext_ram_data),
//   .data_from_to_sram_input_output(),
   .busy_signal_output()
);

endmodule

`default_nettype wire
