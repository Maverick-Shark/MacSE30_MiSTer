// System test with synchronous device models. tb_memory tests the real
// asynchronous PSRAM interface and calibration separately.
module pll(input refclk, rst, output outclk_0, outclk_1, outclk_2, outclk_3,
                outclk_4, locked);
    assign outclk_0=refclk;
    assign locked=1;
endmodule
module ch96_psram_pll(input refclk, phase_en, updn, input [4:0] cntsel,
    output clk, clk_cap, locked, phase_done);
    assign clk=refclk;
    assign clk_cap=refclk;
    assign locked=1;
    assign phase_done=0;
endmodule
module ch96_psram (
    input clk, scanclk, clk_cap, pll_locked, phase_done,
    output phase_en, updn, calibrated,
    output [4:0] cntsel,
    input [22:0] addr1, addr2,
    input [1:0] ds1, ds2,
    input [15:0] din1, din2,
    input [1:0] rd, we,
    output [1:0] ready,
    output [15:0] q1, q2,
    output PSRAM_CE_N, PSRAM2_CE_N,
    output [3:0] PSRAM_SIO_OUT, PSRAM_SIO_OE, PSRAM2_SIO_OUT, PSRAM2_SIO_OE,
    input [3:0] PSRAM_SIO_IN, PSRAM2_SIO_IN
);
    reg [31:0] mem[4194304];
    reg [31:0] data;
    reg [3:0] count=0;
    wire [31:0] d={din2,din1};
    wire [3:0] be={ds2,ds1};
    assign calibrated=boot.addon;
    assign ready={2{!count}};
    assign {q2,q1}=data;
    always @(posedge clk) begin
        if(count) count<=count-1;
        if(|rd || |we) begin
            if(count || (|rd && |we) || addr1!=addr2 || addr1[0]) $fatal(1,"bad QPI command");
            for(integer i=0;i<4;i=i+1)
                if(we[i/2] && be[i]) mem[addr1[22:1]][i*8+:8]<=d[i*8+:8];
            if(|rd) data<=mem[addr1[22:1]];
            count<=12;
        end
    end
endmodule

module boot (
    input clk, reset, fp, uio, strobe, addon,
    input [15:0] word,
    input [21:0] inspect,
    output [31:0] ram_a, ram_b, addr,
    output [15:0] rom,
    output [7:0] video_rom,
    output waiting, pixel, hs, vs, de, overlay, loaded, running,
    output [1:0] ramcfg
);
    wire [45:0] hb;
    assign hb[35:33]={fp,uio,strobe};
    assign hb[31:16]=word;
    assign waiting=hb[37];
    reg [63:0] mem[4194304];
    reg [31:0] cycle=0;
    wire busy=cycle[3:0]>=13;
    reg [21:0] pos;
    reg [3:0] left;
    reg [2:0] delay_count;
    wire data_valid=left!=0 && !delay_count;
    emu dut(.CLK_50M(clk),.CLK_AUDIO(clk),.RESET(reset),.HPS_BUS(hb),
            .UART_RXD(1'b1),.USER_IN('1),.DDRAM_BUSY(busy),.DDRAM_DOUT(mem[pos]),
            .DDRAM_DOUT_READY(data_valid),
            .CE_PIXEL(pixel),.VGA_HS(hs),.VGA_VS(vs),.VGA_DE(de));
    assign ram_a=mem['h1e0000+inspect[21:1]][(inspect[0]?0:32)+:32];
    assign ram_b=dut.phy.mem[inspect];
    assign rom=mem['h3e0000+inspect[16:2]][63-16*inspect[1:0]-:16];
    assign video_rom=dut.machine.g_se30.video.declrom[inspect[12:0]];
    assign running=dut.machine_reset_n;
    assign loaded=dut.rom_loaded;
    assign overlay=dut.machine.overlay;
    assign addr=dut.machine.cpu_addr;
    assign ramcfg=dut.ram_size;
    wire [31:0] phys={dut.DDRAM_ADDR,3'd0};
    always @(posedge clk) begin
        cycle<=cycle+1;
        if(delay_count) delay_count<=delay_count-1;
        if(data_valid) begin left<=left-1; pos<=pos+1; end
        if(running && (dut.machine.berr || dut.machine.halted))
            $fatal(1,"fault at %h",addr);
        if(!busy && (dut.DDRAM_WE || dut.DDRAM_RD)) begin
            if(phys<'h1ef00000 || phys>='h1ff40000 || left || dut.DDRAM_BURSTCNT!=1)
                $fatal(1,"DDR range/overlap %h",phys);
            if(dut.DDRAM_RD) begin
                pos<=dut.DDRAM_ADDR[21:0]; left<=dut.DDRAM_BURSTCNT; delay_count<=5;
            end else
                for(integer i=0;i<8;i=i+1)
                    if(dut.DDRAM_BE[i]) mem[dut.DDRAM_ADDR[21:0]][i*8+:8]<=dut.DDRAM_DIN[i*8+:8];
        end
    end
endmodule
