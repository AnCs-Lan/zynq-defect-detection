`timescale 1ns / 1ps
//连接 PS 系统与图像处理模块
module soc_top (
    inout wire [14:0] DDR_addr,
    inout wire [2:0] DDR_ba,
    inout wire DDR_cas_n,
    inout wire DDR_ck_n,
    inout wire DDR_ck_p,
    inout wire DDR_cke,
    inout wire DDR_cs_n,
    inout wire [3:0] DDR_dm,
    inout wire [31:0] DDR_dq,
    inout wire [3:0] DDR_dqs_n,
    inout wire [3:0] DDR_dqs_p,
    inout wire DDR_odt,
    inout wire DDR_ras_n,
    inout wire DDR_reset_n,
    inout wire DDR_we_n,
    inout wire FIXED_IO_ddr_vrn,
    inout wire FIXED_IO_ddr_vrp,
    inout wire [53:0] FIXED_IO_mio,
    inout wire FIXED_IO_ps_clk,
    inout wire FIXED_IO_ps_porb,
    inout wire FIXED_IO_ps_srstb,
    input wire key1,
    output wire led1,
    output wire hdmi_clk_p, hdmi_clk_n,
    output wire [2:0] hdmi_d_p, hdmi_d_n
);
    wire sys_clk, axi_rst_n;
    wire core_online;
    wire core_ready;
    wire core_write_enable;
    wire core_busy;
    wire frame_mode;
    wire [31:0] frame_amin;
    wire [15:0] ccl_count;
    wire [15:0] ccl_rd_addr;
    wire [95:0] ccl_rd_data;
    wire result_valid;
    wire [31:0] result_area;
    wire [63:0] result_bbox;
    wire frame_req;
    wire write_done;
    wire frame_abort;
    wire [41:0] frame_cfg_in;
    wire source_wr_en;
    wire [16:0] source_wr_addr;
    wire [7:0] source_wr_data;
    //PS 端负责配置、写入图像和读取结果
    ps_system_wrapper u_ps_system (
        .DDR_addr(DDR_addr),
        .DDR_ba(DDR_ba),
        .DDR_cas_n(DDR_cas_n),
        .DDR_ck_n(DDR_ck_n),
        .DDR_ck_p(DDR_ck_p),
        .DDR_cke(DDR_cke),
        .DDR_cs_n(DDR_cs_n),
        .DDR_dm(DDR_dm),
        .DDR_dq(DDR_dq),
        .DDR_dqs_n(DDR_dqs_n),
        .DDR_dqs_p(DDR_dqs_p),
        .DDR_odt(DDR_odt),
        .DDR_ras_n(DDR_ras_n),
        .DDR_reset_n(DDR_reset_n),
        .DDR_we_n(DDR_we_n),
        .FIXED_IO_ddr_vrn(FIXED_IO_ddr_vrn),
        .FIXED_IO_ddr_vrp(FIXED_IO_ddr_vrp),
        .FIXED_IO_mio(FIXED_IO_mio),
        .FIXED_IO_ps_clk(FIXED_IO_ps_clk),
        .FIXED_IO_ps_porb(FIXED_IO_ps_porb),
        .FIXED_IO_ps_srstb(FIXED_IO_ps_srstb),
        .sys_clk(sys_clk),
        .axi_rst_n(axi_rst_n),
        .core_online(core_online),
        .core_ready(core_ready),
        .core_write_enable(core_write_enable),
        .core_busy(core_busy),
        .frame_mode(frame_mode),
        .frame_amin(frame_amin),
        .ccl_count(ccl_count),
        .ccl_rd_addr(ccl_rd_addr),
        .ccl_rd_data(ccl_rd_data),
        .result_valid(result_valid),
        .result_area(result_area),
        .result_bbox(result_bbox),
        .frame_req(frame_req),
        .write_done(write_done),
        .frame_abort(frame_abort),
        .frame_cfg_in(frame_cfg_in),
        .source_wr_en(source_wr_en),
        .source_wr_addr(source_wr_addr),
        .source_wr_data(source_wr_data)
    );
    //PL 端负责帧缓存、缺陷检测和 HDMI 显示
    system_top u_system_top (
        .clk_50m(sys_clk),
        .axi_rst_n(axi_rst_n),
        .core_online(core_online),
        .core_ready(core_ready),
        .core_write_enable(core_write_enable),
        .core_busy(core_busy),
        .frame_mode(frame_mode),
        .frame_amin(frame_amin),
        .ccl_count(ccl_count),
        .ccl_rd_addr(ccl_rd_addr),
        .ccl_rd_data(ccl_rd_data),
        .result_valid(result_valid),
        .result_area(result_area),
        .result_bbox(result_bbox),
        .frame_req(frame_req),
        .write_done(write_done),
        .frame_abort(frame_abort),
        .frame_cfg_in(frame_cfg_in),
        .source_wr_en(source_wr_en),
        .source_wr_addr(source_wr_addr),
        .source_wr_data(source_wr_data),
        .key1(key1),
        .led1(led1),
        .hdmi_clk_p(hdmi_clk_p),
        .hdmi_clk_n(hdmi_clk_n),
        .hdmi_d_p(hdmi_d_p),
        .hdmi_d_n(hdmi_d_n)
    );
endmodule
