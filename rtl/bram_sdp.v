// bram_sdp.v - true dual-port BRAM: port A write + read, port B read only.
// Read latency 1 cycle (registered output). Infers TDP Block RAM.
module bram_sdp #(
    parameter AW = 10,
    parameter DW = 8,
    parameter INIT_FILE = ""
)(
    input  wire             clk,
    input  wire             we,
    input  wire [AW-1:0]    wa,
    input  wire [DW-1:0]    wd,
    input  wire [AW-1:0]    ra,
    output reg  [DW-1:0]    da,
    input  wire [AW-1:0]    rb,
    output reg  [DW-1:0]    db
);
    reg [DW-1:0] mem [0:(1<<AW)-1];
    initial begin
        if (INIT_FILE != "") $readmemh(INIT_FILE, mem);
    end
    always @(posedge clk) begin
        if (we) mem[wa] <= wd;
        da <= mem[ra];
        db <= mem[rb];
    end
endmodule
