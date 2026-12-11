////////////////////////////////////////////////////////////////////////////////////
// girders.v
//
// Draws the solid pink Donkey Kong girders AND the cyan ladders (level 1 layout)
// into the draw frame once after reset, for a monitor turned on its side (portrait).
//
// GAME coordinates (what you see on the sideways monitor):
//     gx = 0..119  (left -> right)
//     gy = 0..159  (top  -> bottom)
//
// MEMORY layout is unchanged from the frame driver:
//     address = mem_x * 120 + mem_y,   mem_x = 0..159, mem_y = 0..119
//
// ROTATE_CW = 1 : monitor turned 90 degrees CLOCKWISE
//                 (the monitor's old top edge is now on the RIGHT)
//                     mem_x = gy
//                     mem_y = 119 - gx
// ROTATE_CW = 0 : monitor turned 90 degrees COUNTER-CLOCKWISE
//                 (the monitor's old top edge is now on the LEFT)
//                     mem_x = 159 - gy
//                     mem_y = gx
//
// Outputs:
//   wr_addr / wr_data / wr_en : connect to the draw-frame write port while done == 0
//   done                      : goes high after all 19,200 pixels are written
//   q_hit                     : combinational - is game pixel (q_gx, q_gy) a girder?
//                               (solid: used for collisions and repainting)
//   q_lad                     : combinational - is game pixel (q_gx, q_gy) a ladder?
//                               (NOT solid: only used for repainting behind Mario)
//   q_color                   : combinational - the background color at (q_gx, q_gy),
//                               including Donkey Kong (used to repaint behind Mario)
//   lad_*                     : combinational - is the box at (m_bx, m_by) on a ladder?
/////////////////////////////////////////////////////////////////////////////////////

module girders #(
	parameter ROTATE_CW = 1,
	parameter [23:0] GIRDER_COLOR = 24'hFF1E64,   // DK pink/red
	parameter [23:0] LADDER_COLOR = 24'h00D8FF,   // DK cyan
	parameter [23:0] BG_COLOR     = 24'h000000,   // black
	parameter [7:0]  GAP          = 8'd16         // empty space at the open end of G1..G4
)(
	input clk,
	input rst,                    // active low

	/* write port to the draw frame (only used until done = 1) */
	output reg [14:0] wr_addr,
	output reg [23:0] wr_data,
	output reg        wr_en,
	output reg        done,

	/* pixel lookup port (combinational) */
	input  [7:0] q_gx,
	input  [7:0] q_gy,
	output       q_hit,           // girder pixel
	output       q_lad,           // ladder pixel
	output [23:0] q_color,        // what the screen shows at (q_gx, q_gy) with no Mario:
	                              // Donkey Kong, barrels, cat, girder, ladder or black

	/* ladder lookup for the box (combinational) */
	input  [7:0]     m_bx,        // box left edge
	input  [7:0]     m_by,        // box top edge
	output reg       lad_zone,    // box is lined up with a ladder (bottom, middle or top)
	output reg [7:0] lad_lx,      // that ladder's x - the box snaps to it while climbing
	output reg [7:0] lad_top,     // highest by the box may climb to
	output reg [7:0] lad_bot,     // lowest by (standing on the lower girder)
	output           lad_mid      // box is hanging on the ladder (no gravity, no walking)
);

/* ---------------- LEVEL GEOMETRY ----------------
   Every girder is 4 game pixels thick. "t" is the top row of the girder at a
   given gx. Sloped girders step 1 pixel every 16 pixels across (the >> 4).

   G0  bottom floor : x 0..119, flat at 152 for x <= 55, then rises to the right
   G1               : x 0..119-GAP, top 128 at left, slopes DOWN to the right
   G2               : x GAP..119,   top 113 at left, slopes UP   to the right
   G3               : x 0..119-GAP, top  86 at left, slopes DOWN to the right
   G4               : x GAP..119,   top  71 at left, slopes UP   to the right
   (GAP is a parameter - make it bigger for shorter girders)
   G5  DK's girder  : x 0..119, flat at 44 for x <= 79, then slopes DOWN
   Pauline          : x 48..79, flat at 24
   Rows 0..20 are left empty for the score / bonus display.
------------------------------------------------- */

/* is gy inside a 4-pixel-thick girder whose top row is t? */
function band;
	input [7:0] gy;
	input [7:0] t;
	begin
		band = (gy >= t) && (gy <= t + 8'd3);
	end
endfunction

function is_girder;
	input [7:0] gx;
	input [7:0] gy;
	reg hit;
	begin
		hit = 1'b0;

		// G0 - bottom floor
		if (gx <= 8'd55)
			hit = hit | band(gy, 8'd152);
		else if (gx <= 8'd119)
			hit = hit | band(gy, 8'd152 - ((gx - 8'd56) >> 4));

		// G1
		if (gx <= 8'd119 - GAP)
			hit = hit | band(gy, 8'd128 + (gx >> 4));

		// G2
		if (gx >= GAP && gx <= 8'd119)
			hit = hit | band(gy, 8'd113 - ((gx - GAP) >> 4));

		// G3
		if (gx <= 8'd119 - GAP)
			hit = hit | band(gy, 8'd86 + (gx >> 4));

		// G4
		if (gx >= GAP && gx <= 8'd119)
			hit = hit | band(gy, 8'd71 - ((gx - GAP) >> 4));

		//donkey kong
		if (gx <= 8'd79)
			hit = hit | band(gy, 8'd44);
		else if (gx <= 8'd119 - GAP)   // gap on the right so Mario can get up
			hit = hit | band(gy, 8'd44 + ((gx - 8'd80) >> 4));
		// Pauline's platform
		if (gx >= 8'd48 && gx <= 8'd79)
			hit = hit | band(gy, 8'd24);

		is_girder = hit;
	end
endfunction

/* ---------------- LADDERS ----------------
   Each ladder is 8 game pixels wide (same as Mario), starting at column X.
   UT = top row of the girder ABOVE the ladder at that x
   LT = top row of the girder BELOW the ladder at that x
   Mario stands at the bottom with by = LT-8 and at the top with by = UT-8.

   Every X was picked so both girders are FLAT from X-2 to X+9 (girders step
   every 16 pixels). If you move a ladder or change GAP, keep that true and
   update UT/LT, or Mario will hover or get stuck at the ladder ends.

   L0..L4 = the 5 full ladders, one between each pair of girders
   L5     = DK's girder up to Pauline's platform
   B0, B1 = broken ladders: a stub hanging from the upper girder and a stub
            standing on the lower one. Mario can only climb BROKEN_CLIMB pixels
            up the bottom stub (barrels can still use them later). */
localparam [7:0] L0_X = 8'd36, L0_UT = 8'd130, L0_LT = 8'd152;   // G0 -> G1
localparam [7:0] L1_X = 8'd84, L1_UT = 8'd109, L1_LT = 8'd133;   // G1 -> G2
localparam [7:0] L2_X = 8'd20, L2_UT = 8'd87,  L2_LT = 8'd113;   // G2 -> G3
localparam [7:0] L3_X = 8'd68, L3_UT = 8'd68,  L3_LT = 8'd90;    // G3 -> G4
localparam [7:0] L4_X = 8'd84, L4_UT = 8'd44,  L4_LT = 8'd67;    // G4 -> G5 (DK's girder)
localparam [7:0] B0_X = 8'd52, B0_UT = 8'd111, B0_LT = 8'd131;   // broken, G1 -> G2
localparam [7:0] B1_X = 8'd36, B1_UT = 8'd70,  B1_LT = 8'd88;    // broken, G3 -> G4
localparam [7:0] L5_X = 8'd68, L5_UT = 8'd24,  L5_LT = 8'd44;    // G5 -> Pauline's platform
localparam [7:0] BROKEN_CLIMB = 8'd6;

/* Two tall ladders next to Pauline's platform, going up past it like the real
   game. They are only DRAWN - Mario can't climb them (in the arcade game only
   Donkey Kong uses them). They stand on DK's girder (top row 44). */
localparam [7:0] T0_X = 8'd32, T1_X = 8'd40;   // x 32..47, right up against Pauline's platform (x 48)
localparam [7:0] TALL_TOP = 8'd16;    // top row of the tall ladders (8 rows above Pauline's platform)
localparam [7:0] TALL_BOT = 8'd43;    // bottom row (just above DK's girder)

/* one ladder piece: rails at X+1 and X+6, a rung every 4 rows, rows r0..r1 */
function lad_px;
	input [7:0] gx;
	input [7:0] gy;
	input [7:0] lx;
	input [7:0] r0;
	input [7:0] r1;
	begin
		lad_px = (gx >= lx + 8'd1) && (gx <= lx + 8'd6) && (gy >= r0) && (gy <= r1) &&
		         ((gx == lx + 8'd1) || (gx == lx + 8'd6) || (gy[1:0] == 2'd2));
	end
endfunction

function is_ladder;
	input [7:0] gx;
	input [7:0] gy;
	begin
		is_ladder =
			  lad_px(gx, gy, L0_X, L0_UT, L0_LT - 8'd1)
			| lad_px(gx, gy, L1_X, L1_UT, L1_LT - 8'd1)
			| lad_px(gx, gy, L2_X, L2_UT, L2_LT - 8'd1)
			| lad_px(gx, gy, L3_X, L3_UT, L3_LT - 8'd1)
			| lad_px(gx, gy, L4_X, L4_UT, L4_LT - 8'd1)
			| lad_px(gx, gy, L5_X, L5_UT, L5_LT - 8'd1)
			// tall ladders past Pauline's platform (drawing only)
			| lad_px(gx, gy, T0_X, TALL_TOP, TALL_BOT)
			| lad_px(gx, gy, T1_X, TALL_TOP, TALL_BOT)
			// broken: top stub (under the upper girder) + bottom stub (on the lower girder)
			| lad_px(gx, gy, B0_X, B0_UT, B0_UT + 8'd6) | lad_px(gx, gy, B0_X, B0_LT - 8'd7, B0_LT - 8'd1)
			| lad_px(gx, gy, B1_X, B1_UT, B1_UT + 8'd6) | lad_px(gx, gy, B1_X, B1_LT - 8'd7, B1_LT - 8'd1);
	end
endfunction

assign q_hit = is_girder(q_gx, q_gy);
assign q_lad = is_ladder(q_gx, q_gy);

/* ---------------- DONKEY KONG ----------------
   DK stands still, so he is drawn into the screen at reset like the girders.
   donkey_kong_image.v is 16x16, drawn 1 image pixel = 1 game pixel, so DK is
   twice Mario's size, like the arcade game.
   He stands on DK's girder (top row 44) just left of the two tall ladders
   (x 32..47), with the barrel stack on his left (x 0..15). */
localparam [7:0] DK_X = 8'd16;   // left edge  (x 16..31)
localparam [7:0] DK_Y = 8'd28;   // top edge   (y 28..43, feet on row 43)

/* is (gx, gy) inside DK's 16x16 box? and which image pixel is it? */
function in_dk;
	input [7:0] gx;
	input [7:0] gy;
	begin
		in_dk = (gx >= DK_X) && (gx <= DK_X + 8'd15) && (gy >= DK_Y) && (gy <= DK_Y + 8'd15);
	end
endfunction

wire [7:0] q_dk_dx = q_gx - DK_X;   // 0..15 inside the box
wire [7:0] q_dk_dy = q_gy - DK_Y;
wire [23:0] q_dk_color;
wire        q_dk_clear;

donkey_kong_image dk_q(
	.row(q_dk_dy[3:0]),          // 0..15 inside DK's box
	.col(q_dk_dx[3:0]),
	.color(q_dk_color),
	.transparent(q_dk_clear)
);

/* ---------------- BARREL STACK ----------------
   barrel_image.v is a 16x16 stack of 4 barrels, standing on DK's girder
   to the left of DK. Drawn once at reset, like DK. */
localparam [7:0] BS_X = 8'd0;    // left edge (x 0..15)
localparam [7:0] BS_Y = 8'd28;   // top edge  (y 28..43, sitting on row 44)

function in_bs;
	input [7:0] gx;
	input [7:0] gy;
	begin
		in_bs = (gx >= BS_X) && (gx <= BS_X + 8'd15) && (gy >= BS_Y) && (gy <= BS_Y + 8'd15);
	end
endfunction

wire [7:0] q_bs_dx = q_gx - BS_X;
wire [7:0] q_bs_dy = q_gy - BS_Y;
wire [23:0] q_bs_color;
wire        q_bs_clear;

barrel_image bs_q(
	.row(q_bs_dy[3:0]),
	.col(q_bs_dx[3:0]),
	.color(q_bs_color),
	.transparent(q_bs_clear)
);

/* ---------------- CAT ----------------
   cat_image.v (8x8) sits on Pauline's platform - the very top girder (x 48..79,
   top row 24). Mario wins when he reaches it. The top module has the same
   CAT_X / CAT_Y for the win check - keep them matching. */
localparam [7:0] CAT_X = 8'd52;   // x 52..59 (Mario comes up the ladder at x 68)
localparam [7:0] CAT_Y = 8'd16;   // y 16..23, sitting on row 24

function in_cat;
	input [7:0] gx;
	input [7:0] gy;
	begin
		in_cat = (gx >= CAT_X) && (gx <= CAT_X + 8'd7) && (gy >= CAT_Y) && (gy <= CAT_Y + 8'd7);
	end
endfunction

wire [7:0] q_cat_dx = q_gx - CAT_X;
wire [7:0] q_cat_dy = q_gy - CAT_Y;
wire [23:0] q_cat_color;
wire        q_cat_clear;

cat_image cat_q(
	.row(q_cat_dy[2:0]),
	.col(q_cat_dx[2:0]),
	.color(q_cat_color),
	.transparent(q_cat_clear)
);

assign q_color = (in_dk(q_gx, q_gy) && !q_dk_clear) ? q_dk_color :
                 (in_bs(q_gx, q_gy) && !q_bs_clear) ? q_bs_color :
                 (in_cat(q_gx, q_gy) && !q_cat_clear) ? q_cat_color :
                 q_hit ? GIRDER_COLOR :
                 q_lad ? LADDER_COLOR : BG_COLOR;

/* ---------------- LADDER LOOKUP FOR THE BOX ----------------
   The box is "on" a ladder when its left edge is within 2 pixels of the ladder's
   X and its top edge is between the ladder's top and bottom standing spots. */
function in_lad;
	input [7:0] bx;
	input [7:0] by;
	input [7:0] lx;
	input [7:0] top;
	input [7:0] bot;
	begin
		in_lad = (bx + 8'd2 >= lx) && (bx <= lx + 8'd2) && (by >= top) && (by <= bot);
	end
endfunction

reg lad_full;   // 0 = broken ladder (its top end is not a place to stand)

always @(*)
begin
	lad_zone = 1'b1;
	lad_full = 1'b1;
	if      (in_lad(m_bx, m_by, L0_X, L0_UT - 8'd8, L0_LT - 8'd8)) begin lad_lx = L0_X; lad_top = L0_UT - 8'd8; lad_bot = L0_LT - 8'd8; end
	else if (in_lad(m_bx, m_by, L1_X, L1_UT - 8'd8, L1_LT - 8'd8)) begin lad_lx = L1_X; lad_top = L1_UT - 8'd8; lad_bot = L1_LT - 8'd8; end
	else if (in_lad(m_bx, m_by, L2_X, L2_UT - 8'd8, L2_LT - 8'd8)) begin lad_lx = L2_X; lad_top = L2_UT - 8'd8; lad_bot = L2_LT - 8'd8; end
	else if (in_lad(m_bx, m_by, L3_X, L3_UT - 8'd8, L3_LT - 8'd8)) begin lad_lx = L3_X; lad_top = L3_UT - 8'd8; lad_bot = L3_LT - 8'd8; end
	else if (in_lad(m_bx, m_by, L4_X, L4_UT - 8'd8, L4_LT - 8'd8)) begin lad_lx = L4_X; lad_top = L4_UT - 8'd8; lad_bot = L4_LT - 8'd8; end
	else if (in_lad(m_bx, m_by, L5_X, L5_UT - 8'd8, L5_LT - 8'd8)) begin lad_lx = L5_X; lad_top = L5_UT - 8'd8; lad_bot = L5_LT - 8'd8; end
	else if (in_lad(m_bx, m_by, B0_X, B0_LT - 8'd8 - BROKEN_CLIMB, B0_LT - 8'd8))
	begin
		lad_lx = B0_X; lad_top = B0_LT - 8'd8 - BROKEN_CLIMB; lad_bot = B0_LT - 8'd8; lad_full = 1'b0;
	end
	else if (in_lad(m_bx, m_by, B1_X, B1_LT - 8'd8 - BROKEN_CLIMB, B1_LT - 8'd8))
	begin
		lad_lx = B1_X; lad_top = B1_LT - 8'd8 - BROKEN_CLIMB; lad_bot = B1_LT - 8'd8; lad_full = 1'b0;
	end
	else
	begin
		lad_zone = 1'b0; lad_lx = 8'd0; lad_top = 8'd0; lad_bot = 8'd0;
	end
end

/* hanging on the ladder = above the bottom spot, and (for full ladders) below the top spot */
assign lad_mid = lad_zone && (m_by < lad_bot) && (!lad_full || (m_by > lad_top));

/* ---------------- SCREEN FILL AFTER RESET ----------------
   Walk every memory address in order (mem_x outer, mem_y inner, which matches
   address = mem_x*120 + mem_y), convert to game coordinates, and write
   DK, pink, cyan or black. Takes 19,200 clocks (~0.4 ms). */
reg [7:0]  mx;     // 0..159
reg [6:0]  my;     // 0..119
reg [14:0] addr;   // 0..19200

wire [7:0] scan_gx = ROTATE_CW ? (8'd119 - my) : {1'b0, my};
wire [7:0] scan_gy = ROTATE_CW ? mx            : (8'd159 - mx);

/* a second copy of the Donkey Kong image for the screen fill (the one above is busy with q_gx/q_gy) */
wire [7:0] scan_dk_dx = scan_gx - DK_X;
wire [7:0] scan_dk_dy = scan_gy - DK_Y;
wire [23:0] scan_dk_color;
wire        scan_dk_clear;

donkey_kong_image dk_scan(
	.row(scan_dk_dy[3:0]),
	.col(scan_dk_dx[3:0]),
	.color(scan_dk_color),
	.transparent(scan_dk_clear)
);

/* and a second copy of the barrel stack image for the screen fill */
wire [7:0] scan_bs_dx = scan_gx - BS_X;
wire [7:0] scan_bs_dy = scan_gy - BS_Y;
wire [23:0] scan_bs_color;
wire        scan_bs_clear;

barrel_image bs_scan(
	.row(scan_bs_dy[3:0]),
	.col(scan_bs_dx[3:0]),
	.color(scan_bs_color),
	.transparent(scan_bs_clear)
);

/* and a second copy of the cat image for the screen fill */
wire [7:0] scan_cat_dx = scan_gx - CAT_X;
wire [7:0] scan_cat_dy = scan_gy - CAT_Y;
wire [23:0] scan_cat_color;
wire        scan_cat_clear;

cat_image cat_scan(
	.row(scan_cat_dy[2:0]),
	.col(scan_cat_dx[2:0]),
	.color(scan_cat_color),
	.transparent(scan_cat_clear)
);

wire [23:0] scan_color = (in_dk(scan_gx, scan_gy) && !scan_dk_clear) ? scan_dk_color :
                         (in_bs(scan_gx, scan_gy) && !scan_bs_clear) ? scan_bs_color :
                         (in_cat(scan_gx, scan_gy) && !scan_cat_clear) ? scan_cat_color :
                         is_girder(scan_gx, scan_gy) ? GIRDER_COLOR :
                         is_ladder(scan_gx, scan_gy) ? LADDER_COLOR : BG_COLOR;

always @(posedge clk or negedge rst)
begin
	if (rst == 1'b0)
	begin
		mx      <= 8'd0;
		my      <= 7'd0;
		addr    <= 15'd0;
		wr_addr <= 15'd0;
		wr_data <= 24'd0;
		wr_en   <= 1'b0;
		done    <= 1'b0;
	end
	else if (done == 1'b0)
	begin
		if (addr == 15'd19200)
		begin
			/* the write of the last pixel (19199) happens this cycle; stop after it */
			wr_en <= 1'b0;
			done  <= 1'b1;
		end
		else
		begin
			wr_addr <= addr;
			wr_data <= scan_color;   // DK, barrels, girder, ladder or black
			wr_en   <= 1'b1;
			addr    <= addr + 1'b1;

			if (my == 7'd119)
			begin
				my <= 7'd0;
				mx <= mx + 1'b1;
			end
			else
				my <= my + 1'b1;
		end
	end
end

endmodule