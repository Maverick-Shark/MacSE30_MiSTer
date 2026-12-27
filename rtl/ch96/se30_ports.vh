assign {SDRAM_DQ, SDRAM_A, SDRAM_BA, SDRAM_CLK, SDRAM_CKE, SDRAM_DQML,
        SDRAM_DQMH, SDRAM_nWE, SDRAM_nCAS, SDRAM_nRAS, SDRAM_nCS} = 'Z;

wire clk_ram, clk_cap, ps_locked, phase_en, updn, phase_done, calibrated;
wire [4:0] cntsel;
(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
reg [1:0] online = 0;
always @(posedge clk_sys) online <= {online[0],calibrated};
assign sdram_ready = (ram_size != 2'd2) || online[1];
ch96_psram_pll pll_psram (
    .refclk(CLK_50M), .clk(clk_ram), .clk_cap(clk_cap), .locked(ps_locked),
    .phase_en(phase_en), .cntsel(cntsel), .updn(updn), .phase_done(phase_done)
);
assign PSRAM_SCLK = clk_ram;
assign PSRAM2_SCLK = clk_ram;
wire [22:0] ps_addr;
wire [3:0] ps_mask;
wire [31:0] ps_data, ps_q;
wire [1:0] ps_ready, ps_rd, ps_we;
ch96_psram phy (
    .clk(clk_ram), .scanclk(CLK_50M), .clk_cap(clk_cap), .pll_locked(ps_locked),
    .phase_en(phase_en), .cntsel(cntsel), .updn(updn), .phase_done(phase_done),
    .calibrated(calibrated), .addr1(ps_addr), .addr2(ps_addr),
    .din1(ps_data[15:0]), .din2(ps_data[31:16]), .ds1(ps_mask[1:0]), .ds2(ps_mask[3:2]),
    .rd(ps_rd), .we(ps_we), .ready(ps_ready), .q1(ps_q[15:0]), .q2(ps_q[31:16]),
    .PSRAM_CE_N(PSRAM_CE_N), .PSRAM_SIO_IN(PSRAM_SIO_IN),
    .PSRAM_SIO_OUT(PSRAM_SIO_OUT), .PSRAM_SIO_OE(PSRAM_SIO_OE),
    .PSRAM2_CE_N(PSRAM2_CE_N), .PSRAM2_SIO_IN(PSRAM2_SIO_IN),
    .PSRAM2_SIO_OUT(PSRAM2_SIO_OUT), .PSRAM2_SIO_OE(PSRAM2_SIO_OE)
);

// No IIcx expansion VRAM on the SE/30.
assign vr_ack = 1'b0;
assign vr_rdata = 0;
se30_memory memory (
    .clk(clk_sys), .phi1(phi1), .running(machine_reset_n),
    .cpu_req(mem_req), .cpu_we(mem_we), .cpu_addr(mem_addr),
    .cpu_be(mem_be), .cpu_wdata(mem_wdata), .cpu_rdata(mem_rdata), .cpu_ack(mem_ack),
    .dl_req(dl_req), .dl_addr(dl_addr[16:0]), .dl_data(dl_data), .dl_ack(dl_ack),
    .dk_req(dk_req), .dk_we(dk_we), .dk_addr(dk_addr), .dk_wdata(dk_wdata),
    .dk_rdata(dk_rdata), .dk_ack(dk_ack),
    .clk_ram(clk_ram), .calibrated(calibrated),
    .ps_addr(ps_addr), .ps_mask(ps_mask), .ps_data(ps_data), .ps_q(ps_q),
    .ps_rd(ps_rd), .ps_we(ps_we), .ps_ready(ps_ready),
    .DDRAM_ADDR(DDRAM_ADDR), .DDRAM_DIN(DDRAM_DIN), .DDRAM_BE(DDRAM_BE),
    .DDRAM_BURSTCNT(DDRAM_BURSTCNT), .DDRAM_RD(DDRAM_RD), .DDRAM_WE(DDRAM_WE),
    .DDRAM_BUSY(DDRAM_BUSY), .DDRAM_DOUT(DDRAM_DOUT), .DDRAM_DOUT_READY(DDRAM_DOUT_READY)
);
