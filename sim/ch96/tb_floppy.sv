`timescale 1ns/1ps
// Stream the largest HD sector image with a Disk Copy 4.2 header.
module tb_floppy;
    localparam BYTES=1474560, SECTORS=(BYTES+84+511)/512, DISK=32'h1eb00000/8;
    reg clk=0, reset_n=0, mounted=0, ack=0, wr=0;
    reg [7:0] index=0;
    reg [15:0] data;
    wire [31:0] lba;
    wire sd_rd, mem_req, mem_ack, hd, mfm, disk_in, loading;
    wire [23:0] mem_addr;
    wire [15:0] mem_wdata;
    always #10 clk=!clk;
    se30_flp_loader flp(.clk(clk),.reset_n(reset_n),.mac_reset_n(reset_n),.eject(1'b0),
        .img_mounted(mounted),.img_size(64'd84+BYTES),.img_readonly(1'b1),
        .sd_lba(lba),.sd_rd(sd_rd),.sd_ack(ack),.sd_buff_addr(index),
        .sd_buff_dout(data),.sd_buff_wr(wr),.mem_req(mem_req),.mem_addr(mem_addr),
        .mem_wdata(mem_wdata),.mem_ack(mem_ack),.disk_in(disk_in),.img_mfm(mfm),
        .img_hd(hd),.loading(loading));
    wire [28:0] addr;
    wire [7:0] be;
    wire [63:0] wdata;
    wire we;
    reg [5:0] count=0;
    wire busy=count<12;
    se30_memory ddr(.clk(clk),.running(reset_n),.cpu_req(1'b0),.phi1(1'b0),
        .dl_req(1'b0),.dk_req(mem_req),.dk_we(1'b1),.dk_addr(mem_addr),
        .dk_wdata(mem_wdata),.dk_ack(mem_ack),
        .DDRAM_BUSY(busy),.DDRAM_DOUT_READY(1'b0),.DDRAM_DOUT(64'd0),
        .DDRAM_ADDR(addr),.DDRAM_DIN(wdata),.DDRAM_BE(be),.DDRAM_WE(we));
    function automatic [15:0] pattern(input integer offset);
        pattern=(offset*73)^(offset>>8)^16'h65aa;
    endfunction
    integer written=0;
    always @(posedge clk) begin
        count<=count+1;
        if(we && !busy) begin
            if(addr!==DISK+written/4 || be!==(8'hc0>>(2*(written%4))) ||
               wdata!=={4{pattern(written)}} || addr>=32'h1ef00000/8)
                $fatal(1,"bad disk word %d addr %h be %h data %h",written,addr,be,wdata);
            written<=written+1;
        end
    end
    integer i,j;
    reg [15:0] value;
    initial begin
        repeat(5) @(negedge clk);
        reset_n=1; mounted=1; @(negedge clk); mounted=0;
        for(i=0;i<SECTORS;i=i+1) begin
            while(!sd_rd) @(negedge clk);
            if(lba!==i) $fatal(1,"wanted LBA %d got %d",i,lba);
            ack=1; wr=1;
            for(j=0;j<256;j=j+1) begin
                index=j;
                value=pattern(i*256+j-42);
                if(i==0 && j<42) case(j)
                    0: value=16'h0141;
                    32: value=BYTES>>16;
                    33: value=BYTES;
                    40: value=16'h0300;
                    41: value=16'h0100;
                    default: value=0;
                endcase
                data={value[7:0],value[15:8]};
                @(negedge clk);
            end
            ack=0; wr=0;
        end
        wait(!loading);
        if(!disk_in || !mfm || !hd || written!=SECTORS*256-42)
            $fatal(1,"invalid floppy state after %d writes",written);
        $display("PASS 1440 KiB DC42 floppy, %0d sectors, %0d payload and padding words",SECTORS,written);
        $finish;
    end
    initial #250000000 $fatal(1,"timeout");
endmodule
