// Memory port for the SE/30 only. GLUE holds a single 32-bit cycle and
// samples its acknowledge on phi1. The floppy and ROM loader use 16-bit
// requests, held until acknowledged. VRAM is local to se30_video.
module se30_memory (
    input clk, phi1, running,
    input cpu_req, cpu_we,
    input [24:0] cpu_addr,       // se30_simms longwords or ROM
    input [3:0] cpu_be,
    input [31:0] cpu_wdata,
    output reg [31:0] cpu_rdata,
    output reg cpu_ack = 0,

    input dl_req,
    input [16:0] dl_addr,        // 16-bit offset within the 256 KiB ROM
    input [15:0] dl_data,
    output reg dl_ack = 0,
    input dk_req, dk_we,
    input [23:0] dk_addr,        // internal drive words 800000..9fffff
    input [15:0] dk_wdata,
    output reg [15:0] dk_rdata,
    output reg dk_ack = 0,

    input DDRAM_BUSY, DDRAM_DOUT_READY,
    input [63:0] DDRAM_DOUT,
    output reg [28:0] DDRAM_ADDR,
    output [7:0] DDRAM_BURSTCNT,
    output reg [63:0] DDRAM_DIN,
    output reg [7:0] DDRAM_BE,
    output DDRAM_RD, DDRAM_WE,

    input clk_ram, calibrated,
    output reg [22:0] ps_addr,
    output reg [3:0] ps_mask,
    output reg [31:0] ps_data,
    output [1:0] ps_rd, ps_we,
    input [1:0] ps_ready,
    input [31:0] ps_q
);
    // F2SDRAM addresses 64-bit beats. Lower Mac addresses occupy the
    // high lanes of a beat, including the first word of the boot ROM.
    localparam [28:0] DISK = 32'h1eb00000 >> 3,
                      RAM  = 32'h1ef00000 >> 3,
                      ROM  = 32'h1ff00000 >> 3;
    localparam [1:0] IDLE=0, COMMAND=1, RESPONSE=2, QPI=3;
    localparam [1:0] CPU=0, LOAD=1, FLOPPY=2;
    reg [1:0] state = IDLE, owner = CPU;
    reg writing, cancelled = 0, prefer_disk = 0;
    reg [1:0] lane;
    wire rom = cpu_addr[24:16] == 9'h060;
    wire pending_cpu = running && cpu_req && phi1 && !cpu_ack;
    wire pending_disk = dk_req && !dk_ack;
    assign DDRAM_BURSTCNT = 1;
    assign DDRAM_RD = state == COMMAND && !writing;
    assign DDRAM_WE = state == COMMAND &&  writing;

    // Parallel QPI halves. A toggle crosses each way. Command fields stay
    // fixed until the synchronized reply, including across a CPU reset.
    reg request = 0, complete = 0, active = 0;
    reg [31:0] reply;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg [1:0] req_sync = 0, ack_sync = 0;
    wire start = calibrated && !active && (&ps_ready) && req_sync[1] != complete;
    assign ps_rd = {2{start && !writing}};
    assign ps_we = {2{start && writing}} & {|ps_mask[3:2], |ps_mask[1:0]};
    always @(posedge clk_ram) begin
        req_sync <= {req_sync[0],request};
        if (!calibrated) active <= 0;
        else if (start) active <= 1;
        else if (active && (&ps_ready)) begin
            reply <= ps_q;
            complete <= req_sync[1];
            active <= 0;
        end
    end

    // Drain in-flight operations even when the owner goes away. In
    // particular, a late read response cannot satisfy a new CPU cycle.
    wire cpu_valid = running && !cancelled;
    wire disk_valid = dk_req && !cancelled;
    wire accepted = state == COMMAND && !DDRAM_BUSY;
    wire returned = DDRAM_DOUT_READY && (state == RESPONSE || (accepted && !writing));
    always @(posedge clk) begin
        ack_sync <= {ack_sync[0],complete};
        if (!running || phi1) cpu_ack <= 0;
        if (!dk_req) dk_ack <= 0;
        if (!dl_req) dl_ack <= 0;
        if ((owner == CPU && !running) || (owner == FLOPPY && !dk_req)) cancelled <= 1;

        case (state)
            IDLE: begin
                cancelled <= 0;
                if (dl_req && !dl_ack) begin
                    owner <= LOAD;
                    state <= COMMAND;
                    writing <= 1;
                    DDRAM_ADDR <= ROM + dl_addr[16:2];
                    DDRAM_DIN <= {4{dl_data}};
                    DDRAM_BE <= 8'hc0 >> {dl_addr[1:0],1'b0};
                end else if (pending_disk && (prefer_disk || !pending_cpu)) begin
                    prefer_disk <= 0;
                    if (dk_addr[23:21] != 3'b100) begin
                        dk_ack <= 1;
                        dk_rdata <= 16'hffff;
                    end else begin
                        owner <= FLOPPY;
                        state <= COMMAND;
                        writing <= dk_we;
                        lane <= dk_addr[1:0];
                        DDRAM_ADDR <= DISK + dk_addr[20:2];
                        DDRAM_DIN <= {4{dk_wdata}};
                        DDRAM_BE <= dk_we ? (8'hc0 >> {dk_addr[1:0],1'b0}) : 8'hff;
                    end
                end else if (pending_cpu) begin
                    owner <= CPU;
                    prefer_disk <= 1;
                    writing <= cpu_we;
                    // The original SIMM decoder skips the 16 MiB unit
                    // containing ROM and floppy. Unit 2 is 32 MB bank B.
                    if (cpu_addr[24:22] == 3'd2) begin
                        state <= QPI;
                        ps_addr <= {cpu_addr[21:0],1'b0};
                        ps_mask <= cpu_we ? cpu_be : 4'hf;
                        ps_data <= cpu_wdata;
                        request <= !request;
                    end else if (cpu_addr[24:22] == 0 || (rom && !cpu_we)) begin
                        state <= COMMAND;
                        lane <= {cpu_addr[0],1'b0};
                        DDRAM_ADDR <= rom ? ROM + cpu_addr[15:1] : RAM + cpu_addr[21:1];
                        DDRAM_DIN <= {2{cpu_wdata}};
                        DDRAM_BE <= !cpu_we ? 8'hff :
                                    cpu_addr[0] ? {4'd0,cpu_be} : {cpu_be,4'd0};
                    end else begin
                        cpu_ack <= 1;
                        cpu_rdata <= 32'hffffffff;
                    end
                end
            end
            COMMAND: if (accepted) begin
                if (writing) begin
                    state <= IDLE;
                    case (owner)
                        CPU:    cpu_ack <= cpu_valid;
                        LOAD:   dl_ack <= dl_req;
                        FLOPPY: dk_ack <= disk_valid;
                        default: ;
                    endcase
                end else state <= RESPONSE;
            end
            RESPONSE: ; // read data may arrive independently of waitrequest
            QPI: if (ack_sync[1] == request) begin
                state <= IDLE;
                cpu_rdata <= reply;
                cpu_ack <= cpu_valid;
            end
        endcase
        if (returned) begin
            state <= IDLE;
            if (owner == CPU) begin
                cpu_ack <= cpu_valid;
                cpu_rdata <= lane[1] ? DDRAM_DOUT[31:0] : DDRAM_DOUT[63:32];
            end else begin
                dk_ack <= disk_valid;
                dk_rdata <= DDRAM_DOUT[63-lane*16 -: 16];
            end
        end
    end
endmodule
