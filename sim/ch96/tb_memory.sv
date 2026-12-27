`timescale 1ns/1ps
module tb_memory #(parameter RETRY=0, FULL=0);
    reg clk_ram=0, scanclk=0, clk_cap=0, pll_locked=0;
    always #4 clk_ram = !clk_ram;
    always #10 scanclk = !scanclk;
    wire phase_en, updn, calibrated;
    wire [4:0] cntsel;
    wire phase_done = !phase_en;
    real phase=1.25;
    always @(posedge phase_en) begin
        if (cntsel !== 1) $fatal(1,"wrong DPS counter");
        phase=phase+(updn ? 0.125 : -0.125);
    end
    always @(clk_ram) clk_cap <= #(phase) clk_ram;
    wire PSRAM_CE_N, PSRAM2_CE_N;
    tri0 [3:0] PSRAM_SIO_IN, PSRAM2_SIO_IN;
    wire [3:0] PSRAM_SIO_OUT, PSRAM2_SIO_OUT;
    wire [3:0] PSRAM_SIO_OE, PSRAM2_SIO_OE;
    for (genvar i=0; i<4; i=i+1) begin
        assign PSRAM_SIO_IN[i] = PSRAM_SIO_OE[i] ? PSRAM_SIO_OUT[i] : 1'bz;
        assign PSRAM2_SIO_IN[i] = PSRAM2_SIO_OE[i] ? PSRAM2_SIO_OUT[i] : 1'bz;
    end
    // Use the model's high impedance idle level with the board pull-downs
    // modelled by tri0, so a command can override them as soon as CE falls.
    aps6404l_model #(.IDLE_NS(4'bzzzz),.TACLK_NS(2.0),.MISS_35(RETRY)) chip1 (
        .sclk(clk_ram), .ce_n(PSRAM_CE_N), .sio(PSRAM_SIO_IN));
    aps6404l_model #(.IDLE_NS(4'bzzzz),.TACLK_NS(5.5),.START_QPI(1)) chip2 (
        .sclk(clk_ram), .ce_n(PSRAM2_CE_N), .sio(PSRAM2_SIO_IN));

    reg clk=0, running=0, req=0, wr=0, phi1=0;
    always #15.957 clk = !clk;
    always @(posedge clk) phi1 <= !phi1;
    reg [21:0] word_addr;
    reg [3:0] be;
    reg [31:0] wdata;
    wire ack;
    wire [31:0] rdata, din, q;
    wire [22:0] addr;
    wire [3:0] mask;
    wire [1:0] rd, we, ready;
    se30_memory dut(.clk(clk), .running(running), .phi1(phi1),
        .cpu_req(req), .cpu_we(wr), .cpu_be(be), .cpu_wdata(wdata),
        .cpu_addr({3'd2,word_addr}), .cpu_rdata(rdata), .cpu_ack(ack),
        .dl_req(1'b0), .dk_req(1'b0), .DDRAM_DOUT_READY(1'b0), .DDRAM_BUSY(1'b0),
        .clk_ram(clk_ram), .calibrated(calibrated),
        .ps_addr(addr), .ps_mask(mask), .ps_data(din), .ps_rd(rd), .ps_we(we),
        .ps_q(q), .ps_ready(ready));
    ch96_psram phy(.clk(clk_ram), .addr1(addr), .addr2(addr),
        .din1(din[15:0]), .din2(din[31:16]), .q1(q[15:0]), .q2(q[31:16]),
        .ds1(mask[1:0]), .ds2(mask[3:2]), .*);
    defparam phy.cal.PASSES = FULL ? 4 : 1;
    defparam phy.cal.N_WORDS = FULL ? 16 : 4;
    integer launches=0;
    always @(posedge clk_ram) if (|rd || |we) begin
        if (!calibrated || ready!==3 || (|rd && |we)) $fatal(1,"bad command");
        launches <= launches+1;
    end
    task tick;
        @(negedge clk);
    endtask
    task automatic access(input [21:0] a,input [3:0] lanes,input [31:0] d);
        integer before_count;
        begin
            before_count=launches;
            word_addr=a; be=lanes; wdata=d; wr=|lanes;
            req=1;
            while (!(ack && phi1)) tick;
            if(!lanes && rdata!==d) $fatal(1,"%h read %h expected %h",a,rdata,d);
            tick; req=0;
            if(ack || launches!=before_count+1) $fatal(1,"duplicate QPI transfer");
            tick;
        end
    endtask
    integer i,j;
    reg [31:0] val,pattern;
    initial begin
        #100; pll_locked=1;
        wait(calibrated); repeat(4) tick; running=1;
        if(chip1.miss35!=RETRY || !chip1.n_qpien || !chip2.n_qpien)
            $fatal(1,"initialization");
        val=32'hdeadbeef;
        access(0,15,val);
        for(i=1;i<=15;i=i+1) begin
            pattern=$urandom;
            for(j=0;j<4;j=j+1)
                if(i[j]) val[8*j+:8]=pattern[8*j+:8];
            access(0,i,pattern);
            access(0,0,val);
        end
        for(i=0;i<4;i=i+1) access('h3ffffc+i,15,'h1234abc0+i);
        for(i=0;i<4;i=i+1) access('h3ffffc+i,0,'h1234abc0+i);
        req=1; wait(|rd); tick; req=0; running=0;
        repeat(50) begin tick; if(ack) $fatal(1,"ack during reset"); end
        running=1;
        access(0,0,val);
        for(i=0;i<512;i=i+1) access(i*'h10501,15,i^32'hbbd2c0de);
        for(i=0;i<512;i=i+1) access(i*'h10501,0,i^32'hbbd2c0de);
        if(chip1.tsp_fails || chip2.tsp_fails || chip1.thd_fails || chip2.thd_fails)
            $fatal(1,"PSRAM timing");
        $display("PASS dual QPI, masks, reset, boundaries, %0d transfers, tap %0d",launches,phy.cap_c);
        $finish;
    end
    initial #50000000 $fatal(1,"timeout");
endmodule
