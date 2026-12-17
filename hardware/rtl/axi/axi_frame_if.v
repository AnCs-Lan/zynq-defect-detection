`timescale 1ns / 1ps
//Vivado 模块引用入口，外层使用 Verilog，子模块使用 SystemVerilog
module axi_frame_if (
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 s_axi_aclk CLK",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME s_axi_aclk, ASSOCIATED_BUSIF S_AXI, ASSOCIATED_RESET s_axi_aresetn, FREQ_HZ 50000000" *)
    input wire s_axi_aclk,
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 s_axi_aresetn RST",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME s_axi_aresetn, POLARITY ACTIVE_LOW" *)
    input wire s_axi_aresetn,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWADDR",
       X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXI, PROTOCOL AXI4LITE, DATA_WIDTH 32, ADDR_WIDTH 16, READ_WRITE_MODE READ_WRITE, FREQ_HZ 50000000" *)
    input wire [15:0] s_axi_awaddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWPROT" *)
    input wire [2:0] s_axi_awprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWVALID" *)
    input wire s_axi_awvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWREADY" *)
    output wire s_axi_awready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WDATA" *)
    input wire [31:0] s_axi_wdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WSTRB" *)
    input wire [3:0] s_axi_wstrb,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WVALID" *)
    input wire s_axi_wvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WREADY" *)
    output wire s_axi_wready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BRESP" *)
    output wire [1:0] s_axi_bresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BVALID" *)
    output wire s_axi_bvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BREADY" *)
    input wire s_axi_bready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARADDR" *)
    input wire [15:0] s_axi_araddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARPROT" *)
    input wire [2:0] s_axi_arprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARVALID" *)
    input wire s_axi_arvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARREADY" *)
    output wire s_axi_arready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RDATA" *)
    output wire [31:0] s_axi_rdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RRESP" *)
    output wire [1:0] s_axi_rresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RVALID" *)
    output wire s_axi_rvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RREADY" *)
    input wire s_axi_rready,
    input wire core_online,
    input wire core_ready,
    input wire core_write_enable,
    input wire core_busy,
    output wire frame_mode,
    output wire [31:0] frame_amin,
    input wire [15:0] ccl_count,
    output wire [15:0] ccl_rd_addr,
    input wire [95:0] ccl_rd_data,
    input wire result_valid,
    input wire [31:0] result_area,
    input wire [63:0] result_bbox,
    output wire frame_req,
    output wire write_done,
    output wire frame_abort,
    output wire [41:0] frame_cfg_in,
    output wire source_wr_en,
    output wire [16:0] source_wr_addr,
    output wire [7:0] source_wr_data
);
    wire [15:0] wr_addr;
    wire [31:0] wr_data;
    wire [3:0] wr_strb;
    wire wr_valid;
    wire wr_ready;
    wire [1:0] wr_resp;
    wire [15:0] rd_addr;
    wire rd_valid;
    wire rd_ready;
    wire [31:0] rd_data;
    wire [1:0] rd_resp;
    wire ingress_start_ready;
    wire ingress_finish_ready;
    wire ingress_abort_ready;
    wire ingress_active;
    wire start_pulse;
    wire finish_pulse;
    wire abort_pulse;
    wire ingress_accepting;
    wire pixel_word_ready;
    wire pixel_word_valid;
    wire [31:0] pixel_word_data;
    wire [16:0] pixel_count;
    wire ingress_rst_n = s_axi_aresetn && core_online;

    //将 AXI 握手转换为内部读写请求
    axi_lite_slave #(.ADDR_WIDTH(16)) u_axi_lite_slave (
        .s_axi_aclk(s_axi_aclk),
        .s_axi_aresetn(s_axi_aresetn),
        .s_axi_awaddr(s_axi_awaddr),
        .s_axi_awprot(s_axi_awprot),
        .s_axi_awvalid(s_axi_awvalid),
        .s_axi_awready(s_axi_awready),
        .s_axi_wdata(s_axi_wdata),
        .s_axi_wstrb(s_axi_wstrb),
        .s_axi_wvalid(s_axi_wvalid),
        .s_axi_wready(s_axi_wready),
        .s_axi_bresp(s_axi_bresp),
        .s_axi_bvalid(s_axi_bvalid),
        .s_axi_bready(s_axi_bready),
        .s_axi_araddr(s_axi_araddr),
        .s_axi_arprot(s_axi_arprot),
        .s_axi_arvalid(s_axi_arvalid),
        .s_axi_arready(s_axi_arready),
        .s_axi_rdata(s_axi_rdata),
        .s_axi_rresp(s_axi_rresp),
        .s_axi_rvalid(s_axi_rvalid),
        .s_axi_rready(s_axi_rready),
        .wr_addr(wr_addr),
        .wr_data(wr_data),
        .wr_strb(wr_strb),
        .wr_valid(wr_valid),
        .wr_ready(wr_ready),
        .wr_resp(wr_resp),
        .rd_addr(rd_addr),
        .rd_valid(rd_valid),
        .rd_ready(rd_ready),
        .rd_data(rd_data),
        .rd_resp(rd_resp)
    );
    //处理配置、帧命令和结果回读
    frame_reg_bank #(.ADDR_WIDTH(16)) u_frame_reg_bank (
        .clk(s_axi_aclk),
        .rst_n(s_axi_aresetn),
        .wr_addr(wr_addr),
        .wr_data(wr_data),
        .wr_strb(wr_strb),
        .wr_valid(wr_valid),
        .wr_ready(wr_ready),
        .wr_resp(wr_resp),
        .rd_addr(rd_addr),
        .rd_valid(rd_valid),
        .rd_ready(rd_ready),
        .rd_data(rd_data),
        .rd_resp(rd_resp),
        .core_online(core_online),
        .core_busy(core_busy),
        .ingress_start_ready(ingress_start_ready),
        .ingress_finish_ready(ingress_finish_ready),
        .ingress_abort_ready(ingress_abort_ready),
        .ingress_active(ingress_active),
        .start_pulse(start_pulse),
        .finish_pulse(finish_pulse),
        .abort_pulse(abort_pulse),
        .ingress_accepting(ingress_accepting),
        .pixel_word_ready(pixel_word_ready),
        .pixel_word_valid(pixel_word_valid),
        .pixel_word_data(pixel_word_data),
        .pixel_count(pixel_count),
        .frame_mode(frame_mode),
        .frame_amin(frame_amin),
        .ccl_count(ccl_count),
        .ccl_rd_addr(ccl_rd_addr),
        .ccl_rd_data(ccl_rd_data),
        .result_valid(result_valid),
        .result_area(result_area),
        .result_bbox(result_bbox),
        .frame_cfg(frame_cfg_in)
    );
    //将每个 32 位数据字拆成四个灰度像素
    frame_ingress u_frame_ingress (
        .clk(s_axi_aclk),
        .rst_n(ingress_rst_n),
        .start_pulse(start_pulse),
        .finish_pulse(finish_pulse),
        .abort_pulse(abort_pulse),
        .ingress_start_ready(ingress_start_ready),
        .ingress_finish_ready(ingress_finish_ready),
        .ingress_abort_ready(ingress_abort_ready),
        .ingress_active(ingress_active),
        .ingress_accepting(ingress_accepting),
        .pixel_word_valid(pixel_word_valid),
        .pixel_word_ready(pixel_word_ready),
        .pixel_word_data(pixel_word_data),
        .pixel_count(pixel_count),
        .core_ready(core_ready),
        .core_write_enable(core_write_enable),
        .frame_req(frame_req),
        .write_done(write_done),
        .frame_abort(frame_abort),
        .source_wr_en(source_wr_en),
        .source_wr_addr(source_wr_addr),
        .source_wr_data(source_wr_data)
    );
endmodule
