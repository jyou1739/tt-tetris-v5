// ============================================================================
// Area-minimised Tetris, VGA 640x480 @ 25.175 MHz, RGB222
// ============================================================================

module tt_um_jyou1739_tetris_v5(
    input  wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe,
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n
);

// constants
localparam [5:0] WHITE  = 6'b111111;
localparam [5:0] BLACK  = 6'b000000;
localparam [5:0] GRAY   = 6'b101010;
localparam [5:0] CYAN   = 6'b001111;
localparam [5:0] YELLOW = 6'b111100;
localparam [5:0] PURPLE = 6'b110011;
localparam [5:0] GREEN  = 6'b001100;
localparam [5:0] RED    = 6'b110000;
localparam [5:0] BLUE   = 6'b000011;
localparam [5:0] ORANGE = 6'b111000;

localparam [2:0] P_I = 3'd1, P_O = 3'd2, P_T = 3'd3, P_S = 3'd4,
                 P_Z = 3'd5, P_J = 3'd6, P_L = 3'd7;

// State 5 is unused (falls into default)
localparam [2:0] S_INIT = 3'd0, S_IDLE = 3'd1, S_CHK  = 3'd2, S_LOCK = 3'd3,
                 S_SCAN = 3'd4, S_DONE = 3'd6, S_DEAD = 3'd7;

// act[2] set = downward move
localparam [2:0] A_NONE = 3'd0, A_LEFT = 3'd1, A_RIGHT = 3'd2, A_ROT = 3'd3,
                 A_DOWN = 3'd4, A_DROP = 3'd5;

// IO
wire rst = ~rst_n;

wire btn_left   = ui_in[0];
wire btn_right  = ui_in[1];
wire btn_rotate = ui_in[2];
wire btn_down   = ui_in[3];
wire btn_drop   = ui_in[4];
wire sw_pause   = ui_in[5];

wire hsync, vsync;
wire [9:0] hpos, vpos;
reg  [5:0] rgb;

hvsync_generator hv (.clk(clk), .reset(rst), .hsync(hsync), .vsync(vsync),
                     .hpos(hpos), .vpos(vpos));

// rgb is already BLACK outside the board, so no display_on gating is needed.
assign uo_out = {
    hsync,
    rgb[1], rgb[3], rgb[5],
    vsync,
    rgb[0], rgb[2], rgb[4]
};
assign uio_out = 8'h00;
assign uio_oe  = 8'h00;
wire _unused_ok = &{ena, uio_in, ui_in[7:6]};

// vpos >= 480
wire vb = vpos[9] | (&vpos[8:5]);

// ring
reg  [39:0] r0, r1, r2, r3, r4;
wire [9:0]   tap = r0[9:0];        // row at the tap
reg  [4:0]   ph;                   // row label at the tap, counts 19 -> 0
wire         last = (ph == 5'd0);
wire [9:0]   nxt  = r0[19:10];     // row arriving at the tap next clock (y-1)
reg  [9:0]   rowbuf, pbuf;         // VGA line data: locked cells / piece cells
reg  [9:0]   rin;                  // row written back into the ring

always @(posedge clk) begin
    r0 <= {r1[9:0], r0[39:10]};
    r1 <= {r2[9:0], r1[39:10]};
    r2 <= {r3[9:0], r2[39:10]};
    r3 <= {r4[9:0], r3[39:10]};
    r4 <= {rin,     r4[39:10]};
    ph <= (rst || last) ? 5'd19 : ph - 5'd1;
end

// state
reg [2:0] st, act;
reg [3:0] px;
reg [4:0] py;
reg [1:0] rot;
reg [2:0] piece;
reg [5:0] gcnt;                    // frame counter -> gravity every 64 frames
reg [2:0] rp;                      // 3-bit LFSR, cycles 1..7
reg [4:0] bp;                      // previous buttons {drop,down,rot,right,left}
reg       hit;                     // pass accumulator

// candidate
wire       chk = (st == S_CHK);
wire [2:0] ea  = chk ? act : A_NONE;          // outside CHK: candidate == current

wire [3:0] tpx  = (ea == A_RIGHT) ? px + 4'd1 : (ea == A_LEFT) ? px - 4'd1 : px;
wire [4:0] tpy  = py + {4'd0, ea[2]};
wire [1:0] trot = rot + {1'b0, (ea == A_ROT)};

// 4x4 piece mask, bit = row*4 + col
reg [15:0] mask;
always @(*) begin
    case (piece)
        P_I: mask = trot[0] ? 16'b0000_0000_0000_1111 : 16'b0001_0001_0001_0001;
        P_O: mask = 16'b0000_0000_0011_0011;
        P_T: case (trot)
                 2'd0:    mask = 16'b0000_0000_0111_0010;
                 2'd1:    mask = 16'b0000_0001_0011_0001;
                 2'd2:    mask = 16'b0000_0000_0010_0111;
                 default: mask = 16'b0000_0010_0011_0010;
             endcase
        P_S: mask = trot[0] ? 16'b0000_0010_0011_0001 : 16'b0000_0000_0011_0110;
        P_Z: mask = trot[0] ? 16'b0000_0001_0011_0010 : 16'b0000_0000_0110_0011;
        P_J: case (trot)
                 2'd0:    mask = 16'b0000_0011_0010_0010;
                 2'd1:    mask = 16'b0000_0000_0111_0001;
                 2'd2:    mask = 16'b0000_0001_0001_0011;
                 default: mask = 16'b0000_0000_0100_0111;
             endcase
        P_L: case (trot)
                 2'd0:    mask = 16'b0000_0011_0001_0001;
                 2'd1:    mask = 16'b0000_0000_0001_0111;
                 2'd2:    mask = 16'b0000_0010_0010_0011;
                 default: mask = 16'b0000_0000_0111_0100;
             endcase
        default: mask = 16'd0;
    endcase
end

// Piece row that overlaps the tap row this clock
wire [4:0]  rd     = ph - tpy;
wire        inwin  = (rd[4:2] == 3'd0);
wire [3:0]  mrow   = mask[{rd[1:0], 2'b00} +: 4];
wire [13:0] shifted = {10'd0, mrow} << tpx;
wire [9:0]  pbits  = inwin ? shifted[9:0] : 10'd0;

// Bits 10..13 act as a right wall
wire rowhit_chk = inwin & (|(shifted & {4'hF, tap}));

// Floor and left wall (rows >19 are never at the tap)
wire [1:0] b  = (|mask[15:12]) ? 2'd3 : (|mask[11:8]) ? 2'd2 : (|mask[7:4]) ? 2'd1 : 2'd0;
wire [4:0] bot = tpy + {3'd0, b};
wire       floor_hit = (bot >= 5'd20);
wire       lb        = (ea == A_LEFT) && (px == 4'd0);

wire tap_full = (tap == 10'h3ff);
wire rowhit   = chk ? rowhit_chk : ((st == S_SCAN) & tap_full);
wire nhit     = hit | rowhit;

// ring write
always @(*) begin
    case (st)
        S_INIT:  rin = 10'd0;
        S_LOCK:  rin = tap | pbits;
        // Once a full row has been seen in this pass (nhit), every row from
        // there up is replaced by the row above it; the top row becomes empty.
        S_SCAN:  rin = nhit ? (last ? 10'd0 : nxt) : tap;
        default: rin = tap;
    endcase
end

// game FSM
wire en_left  = btn_left   & ~bp[0];
wire en_right = btn_right  & ~bp[1];
wire en_rot   = btn_rotate & ~bp[2];
wire en_down  = btn_down   & ~bp[3];
wire en_drop  = btn_drop   & ~bp[4];

always @(posedge clk) begin
    rp  <= {rp[1:0], rp[2] ^ rp[1]};
    hit <= last ? 1'b0 : nhit;

    if (rst) begin
        st <= S_INIT; act <= A_NONE;
        px <= 4'd4; py <= 5'd0; rot <= 2'd0; piece <= P_I;
        gcnt <= 6'd0; rp <= 3'd1; bp <= 5'd0;
        hit <= 1'b0;
    end else if (st == S_DONE) begin
        if (!vb) st <= S_IDLE;
    end else if (last) begin
        case (st)
            S_INIT: st <= S_IDLE;

            S_IDLE: if (vb) begin
                if (sw_pause) st <= S_DONE;
                else begin
                    st   <= S_CHK;
                    gcnt <= gcnt + 6'd1;
                    bp   <= {btn_drop, btn_down, btn_rotate, btn_right, btn_left};
                    act  <= en_drop              ? A_DROP  :
                            (&gcnt || en_down)   ? A_DOWN  :
                            en_left              ? A_LEFT  :
                            en_right             ? A_RIGHT :
                            en_rot               ? A_ROT   : A_NONE;
                end
            end

            S_CHK: begin
                if (nhit | floor_hit | lb) begin
                    st <= act[2] ? S_LOCK : S_DONE;      // blocked
                end else begin
                    px <= tpx; py <= tpy; rot <= trot;   // commit
                    st <= (act == A_DROP) ? S_CHK : S_DONE;
                end
            end

            S_LOCK: begin
                if (py == 5'd0) st <= S_DEAD;            // locked at spawn row
                else begin
                    piece <= rp; px <= 4'd4; py <= 5'd0; rot <= 2'd0;
                    st <= S_SCAN;
                end
            end

            // repeat until a pass finds no full row
            S_SCAN: st <= nhit ? S_SCAN : S_DONE;
            default: ;
        endcase
    end
end

// VGA drawing
// Board: x 256..415, y 80..399, 16x16 cells, column = hpos[7:4].
wire [5:0] rd6  = vpos[9:4] - 6'd5;
wire [5:0] cx6  = hpos[9:4] - 6'd16;
wire       in_y = (rd6 < 6'd20);
wire       in_x = (cx6 < 6'd10);

// Pull this screen row (and the piece's cells in it) out of the ring
always @(posedge clk) begin
    if (ph == rd6[4:0]) begin
        rowbuf <= tap;
        pbuf   <= pbits;
    end
end

wire gb = rowbuf[cx6[3:0]];
wire gp = pbuf[cx6[3:0]];

reg [5:0] pc;
always @(*) begin
    case (piece)
        P_I:     pc = CYAN;
        P_O:     pc = YELLOW;
        P_T:     pc = PURPLE;
        P_S:     pc = GREEN;
        P_Z:     pc = RED;
        P_J:     pc = BLUE;
        default: pc = ORANGE;
    endcase
end

always @(*) begin
    if (!(in_x && in_y) || hpos[3:0] == 4'd0 || vpos[3:0] == 4'd0) rgb = BLACK;
    else if (gp) rgb = pc;
    else if (gb) rgb = WHITE;
    else         rgb = GRAY;
end

endmodule

// ----------------------------------------------------------------------------
// VGA sync generator
// ----------------------------------------------------------------------------
module hvsync_generator (
    input  wire       clk,
    input  wire       reset,
    output reg        hsync,
    output reg        vsync,
    output reg  [9:0] hpos,
    output reg  [9:0] vpos
);
    localparam H_LAST = 799;
    localparam V_LAST = 524;

    wire line_end = (hpos == H_LAST);

    always @(posedge clk) begin
        if (reset || line_end) hpos <= 10'd0;
        else                   hpos <= hpos + 10'd1;

        if (reset)         vpos <= 10'd0;
        else if (line_end) vpos <= (vpos == V_LAST) ? 10'd0 : vpos + 10'd1;

        if (reset) begin
            hsync <= 1'b1;
            vsync <= 1'b1;
        end else begin
            hsync <= ~(hpos >= 10'd656 && hpos <= 10'd751);
            vsync <= ~(vpos >= 10'd490 && vpos <= 10'd491);
        end
    end
endmodule
