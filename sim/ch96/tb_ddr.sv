// Check addresses independently in bytes against the Chameleon96 reservations.
module tb_ddr;
    bit clk, phi1, running=1, cpu_req, cpu_we, dl_req, dk_req, dk_we;
    bit [24:0] cpu_addr;
    bit [31:0] cpu_wdata=32'h01020304;
    bit [3:0] cpu_be;
    bit [16:0] dl_addr;
    bit [15:0] dl_data=16'h0708, dk_wdata=16'h0506;
    bit [23:0] dk_addr;
    wire [31:0] cpu_rdata;
    wire [15:0] dk_rdata;
    wire cpu_ack, dl_ack, dk_ack;
    bit DDRAM_BUSY=1, DDRAM_DOUT_READY;
    bit [63:0] DDRAM_DOUT=64'h0123456789abcdef;
    wire [28:0] DDRAM_ADDR;
    wire [63:0] DDRAM_DIN;
    wire [7:0] DDRAM_BE, DDRAM_BURSTCNT;
    wire DDRAM_RD, DDRAM_WE;
    wire [1:0] ps_rd, ps_we;
    se30_memory dut(.*, .clk_ram(clk), .calibrated(1'b1), .ps_addr(), .ps_mask(),
        .ps_data(), .ps_ready(2'b11), .ps_q(32'd0));

    always #5 clk = !clk;
    always @(posedge clk) begin
        phi1 <= !phi1;
        if (|ps_rd || |ps_we) $fatal(1,"unexpected PSRAM cycle");
    end
    initial #100000 $fatal(1,"timeout");
    task tick; @(negedge clk); endtask

    // Hold off acceptance for four cycles. Exercise both immediate and
    // delayed read data with waitrequest reasserted in the latter case.
    task command(input [31:0] addr, input [7:0] mask, input bit wr,
                 input [63:0] data, input bit immediate);
        while (!DDRAM_WE && !DDRAM_RD) tick;
        repeat (4) begin
            if ({DDRAM_ADDR,3'b000} !== addr || DDRAM_BE !== mask ||
                DDRAM_BURSTCNT !== 1 || DDRAM_WE !== wr || DDRAM_RD !== !wr ||
                (wr && DDRAM_DIN !== data))
                $fatal(1,"bad command at %h mask %h",{DDRAM_ADDR,3'b000},DDRAM_BE);
            tick;
        end
        DDRAM_BUSY=0;
        DDRAM_DOUT_READY=immediate;
        tick;
        DDRAM_BUSY=1;
        DDRAM_DOUT_READY=0;
        if (DDRAM_WE || DDRAM_RD) $fatal(1,"duplicate command");
    endtask
    task respond;
        repeat (4) tick;
        DDRAM_DOUT_READY=1;
        tick;
        DDRAM_DOUT_READY=0;
    endtask
    task finish_cpu(input [31:0] expected);
        while (!(cpu_ack && phi1)) tick;
        if (!cpu_we && cpu_rdata !== expected) $fatal(1,"read %h expected %h",cpu_rdata,expected);
        tick;
        cpu_req=0;
        tick;
        if (cpu_ack || DDRAM_WE || DDRAM_RD) $fatal(1,"CPU request repeated");
    endtask
    integer i;
    initial begin
        tick;
        // All three clients arrive together. ROM takes priority.
        dl_req=1; dl_addr=17'h1ffff;
        dk_req=1; dk_addr=24'h800000;
        cpu_req=1; cpu_addr=25'h600000;
        command(32'h1ff3fff8,8'h03,1,{4{dl_data}},0);
        if (!dl_ack || dk_ack || cpu_ack) $fatal(1,"loader ack");
        dl_req=0;
        // On phi1 CPU gets the next turn. Its ack stays valid until phi1.
        command(32'h1ff00000,8'hff,0,0,1);
        if (!cpu_ack || cpu_rdata !== 32'h01234567) $fatal(1,"ROM data");
        while (!phi1) tick;
        tick;
        cpu_req=0;
        command(32'h1eb00000,8'hff,0,0,0);
        respond;
        if (!dk_ack || dk_rdata !== 16'h0123) $fatal(1,"disk data");
        dk_req=0;
        tick;
        cpu_req=1; cpu_addr=25'h60ffff;
        command(32'h1ff3fff8,8'hff,0,0,0);
        respond;
        finish_cpu(32'h89abcdef);
        for (i=1;i<=15;i=i+1) begin
            cpu_req=1; cpu_we=1; cpu_addr=0; cpu_be=i;
            command(32'h1ef00000,i<<4,1,{2{cpu_wdata}},0);
            finish_cpu(0);
            cpu_req=1; cpu_addr=25'h3fffff;
            command(32'h1feffff8,i,1,{2{cpu_wdata}},0);
            finish_cpu(0);
        end
        for (i=0;i<4;i=i+1) begin
            dk_addr=24'h9ffffc+i; dk_req=1; dk_we=1;
            command(32'h1eeffff8,8'hc0>>(2*i),1,{4{dk_wdata}},0);
            if (!dk_ack) $fatal(1,"disk write");
            dk_req=0; tick;
            dk_req=1; dk_we=0;
            command(32'h1eeffff8,8'hff,0,0,i[0]);
            if (!i[0]) respond;
            if (!dk_ack || dk_rdata !== DDRAM_DOUT[63-16*i -: 16]) $fatal(1,"disk lane");
            dk_req=0; tick;
        end
        // Invalid disk and CPU ranges must never drive the memory bus.
        for (i=0;i<4;i=i+1) begin
            dk_addr=i[1] ? 24'ha00000 : 24'h7fffff;
            dk_we=i[0]; dk_req=1; tick;
            if (!dk_ack || dk_rdata !== 16'hffff || DDRAM_RD || DDRAM_WE) $fatal(1,"disk bounds");
            dk_req=0; tick;
            cpu_req=1; cpu_we=i[0];
            cpu_addr=i[1] ? 25'h610000 : (i[0] ? 25'h600000 : 25'h400000);
            finish_cpu(32'hffffffff);
        end
        // A reset can end a cycle after Avalon accepted its read. The
        // old response must drain before the replacement cycle is issued.
        cpu_we=0; cpu_addr=0; cpu_req=1;
        command(32'h1ef00000,8'hff,0,0,0);
        running=0; cpu_req=0; tick;
        running=1; cpu_addr=1; cpu_req=1;
        respond;
        if (cpu_ack) $fatal(1,"stale reply");
        DDRAM_DOUT=64'h123456789abcdef0;
        command(32'h1ef00000,8'hff,0,0,1);
        finish_cpu(32'h9abcdef0);
        $display("PASS DDR3L arbitration, ranges, byte lanes, stalls and reset");
        $finish;
    end
endmodule
