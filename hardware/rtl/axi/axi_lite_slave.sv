`timescale 1ns / 1ps
//AXI-Lite 读写通道各允许一笔未完成的事务
module axi_lite_slave #(parameter ADDR_WIDTH=16)(
    input logic s_axi_aclk, s_axi_aresetn,
    input logic [ADDR_WIDTH-1:0] s_axi_awaddr,
    input logic [2:0] s_axi_awprot,
    input logic s_axi_awvalid,
    output logic s_axi_awready,
    input logic [31:0] s_axi_wdata,
    input logic [3:0] s_axi_wstrb,
    input logic s_axi_wvalid,
    output logic s_axi_wready,
    output logic [1:0] s_axi_bresp,
    output logic s_axi_bvalid,
    input logic s_axi_bready,
    input logic [ADDR_WIDTH-1:0] s_axi_araddr,
    input logic [2:0] s_axi_arprot,
    input logic s_axi_arvalid,
    output logic s_axi_arready,
    output logic [31:0] s_axi_rdata,
    output logic [1:0] s_axi_rresp,
    output logic s_axi_rvalid,
    input logic s_axi_rready,
    output logic [ADDR_WIDTH-1:0] wr_addr,
    output logic [31:0] wr_data,
    output logic [3:0] wr_strb,
    output logic wr_valid,
    input logic wr_ready,
    input logic [1:0] wr_resp,
    output logic [ADDR_WIDTH-1:0] rd_addr,
    output logic rd_valid,
    input logic rd_ready,
    input logic [31:0] rd_data,
    input logic [1:0] rd_resp
);
    logic aw_pending, w_pending, ar_pending;
    //上次响应被接收后，才允许同方向的下一笔请求
    assign s_axi_awready = s_axi_aresetn && !aw_pending && !s_axi_bvalid;
    assign s_axi_wready  = s_axi_aresetn && !w_pending && !s_axi_bvalid;
    assign wr_valid = s_axi_aresetn && aw_pending && w_pending && !s_axi_bvalid;
    assign s_axi_arready = s_axi_aresetn && !ar_pending && !s_axi_rvalid;
    assign rd_valid = s_axi_aresetn && ar_pending && !s_axi_rvalid;
    //分别缓存写地址和数据，收齐后发起写入
    always_ff @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            wr_addr <= '0; wr_data <= '0; wr_strb <= '0;
            aw_pending <= 0; w_pending <= 0;
            s_axi_bresp <= 0; s_axi_bvalid <= 0;
        end else begin
            if (s_axi_awvalid && s_axi_awready) begin
                wr_addr <= s_axi_awaddr; aw_pending <= 1;
            end
            if (s_axi_wvalid && s_axi_wready) begin
                wr_data <= s_axi_wdata; wr_strb <= s_axi_wstrb; w_pending <= 1;
            end
            if (wr_valid && wr_ready) begin
                aw_pending <= 0; w_pending <= 0;
                s_axi_bresp <= wr_resp; s_axi_bvalid <= 1;
            end
            if (s_axi_bvalid && s_axi_bready) s_axi_bvalid <= 0;
        end
    end
    //锁存读地址，读数据保持到主机接收
    always_ff @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            rd_addr <= '0; ar_pending <= 0;
            s_axi_rdata <= '0; s_axi_rresp <= '0; s_axi_rvalid <= 0;
        end else begin
            if (s_axi_arvalid && s_axi_arready) begin
                rd_addr <= s_axi_araddr; ar_pending <= 1;
            end
            if (rd_valid && rd_ready) begin
                ar_pending <= 0; s_axi_rdata <= rd_data;
                s_axi_rresp <= rd_resp; s_axi_rvalid <= 1;
            end
            if (s_axi_rvalid && s_axi_rready) s_axi_rvalid <= 0;
        end
    end
endmodule
