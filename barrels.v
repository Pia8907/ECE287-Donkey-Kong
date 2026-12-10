////////////////////////////////////////////////////////////////////////////////////
// barrels.v
//
// Donkey Kong's rolling barrels, drawn with barrel_side_image.v (8x8).
//
// Up to NB barrels are on screen at once. Each barrel lives in a "slot" (a set
// of registers: position, state, direction, ...). The top module calls this
// module twice every frame, in vertical blank:
//     erase_go -> repaint the background behind every barrel     -> erase_done
//     draw_go  -> move every barrel one step, then draw it again  -> draw_done
// In between, Mario does his own checks. Order each frame:
//     erase Mario, erase barrels, move Mario, move+draw barrels, draw Mario
// so nothing leaves a hole in anything else, and Mario is drawn on top.
//
// BARREL STATES (one per slot):
//   ROLL   - on a girder, rolling 1 pixel per frame in its direction. Follows the
//            slopes by "falling" 1 pixel at each step. At a ladder top it may go
//            down the ladder (1 in 4 chance). After a real landing it bounces.
//   FALL   - nothing under it: falls 1 pixel per frame. When it lands after a fall
//            of BIG_FALL+ pixels it turns around and bounces (that's how barrels
//            zig-zag down: each girder slopes the opposite way).
//   LADDER - going straight down a ladder (through the girders) to the girder below,
//            then turns around.
//   DROP   - falls straight down through everything:
//              type 1 barrels drop from DK to the bottom girder, then roll left;
//              other barrels that land too far below Mario drop off the screen.
//
// BARREL TYPES (from the original game):
//   T1 - falls vertically from DK to the bottom, then rolls to the oil drum
//   T2 - normal: rolls, takes ladders, vanishes if it lands far below Mario
//   T4 - like T2 but never vanishes below Mario (keeps coming)
//   (T3, the diagonal bouncer, isn't done yet)
//
// HAMMER: while ham_on, a barrel touching Mario or the hammer box is smashed:
// it disappears and smash_tick pulses (+100 points) instead of a hit.
//   Barrels come in groups of 8: the 1st is T4 (7/8) or T1 (1/8), the rest are
//   T2 with an occasional T4.
//
// Game coordinates are the same as everywhere else: gx 0..119, gy 0..159,
// box (x, y) = top-left of the 8x8 barrel.
/////////////////////////////////////////////////////////////////////////////////////

module barrels #(
	parameter ROTATE_CW = 1
)(
	input clk,
	input rst,                   // active low

	/* handshake with the top module's frame FSM */
	input            erase_go,   // 1-clock pulse: start erasing
	input            draw_go,    // 1-clock pulse: start moving + drawing
	input            clear,      // held high with draw_go: remove every barrel instead (after a hit / game over)
	output reg       erase_done, // 1-clock pulse: erasing finished
	output reg       draw_done,  // 1-clock pulse: drawing finished

	/* Mario, for the "below Mario" rule and for hits */
	input      [7:0] mario_x,
	input      [7:0] mario_y,
	output reg       hit,        // a barrel touched Mario this frame
	input            mario_air,  // Mario is in the air (jumping/falling, not on a ladder)
	output reg       score_tick, // 1-clock pulse per barrel Mario jumped over (+10 points)

	/* hammer: while Mario holds it, barrels touching him or the hammer get smashed */
	input            ham_on,     // Mario is holding the hammer
	input      [7:0] ham_x,      // the hammer's 8x8 box this frame
	input      [7:0] ham_y,
	output reg       smash_tick, // 1-clock pulse per smashed barrel (+100 points)

	/* shared lookup port into girders.v (the top module muxes it to us while we run) */
	output     [7:0] q_gx,
	output     [7:0] q_gy,
	input            q_hit,      // girder pixel?
	input     [23:0] q_color,    // background color (DK, barrel stack, girder, ladder, black)

	/* write port to the draw frame (the top module muxes it to us while we run) */
	output reg [14:0] wr_addr,
	output reg [23:0] wr_data,
	output reg        wr_en
);

/* ---------------- SETTINGS ---------------- */
localparam [2:0] NB        = 3'd6;     // number of barrel slots (max barrels on screen)
localparam [7:0] SPAWN_GAP = 8'd180;   // frames between barrels (minus 0..63 random) ~2-3 s
localparam [7:0] SPAWN_X   = 8'd32;    // where DK puts a rolling barrel (right of DK, on his girder)
localparam [7:0] SPAWN_Y   = 8'd36;
localparam [7:0] T1_X      = 8'd20;    // where a type 1 barrel drops straight down
localparam [4:0] BIG_FALL  = 5'd4;     // shorter falls are just slope steps (no bounce)
localparam [8:0] BELOW_GAP = 9'd12;    // land more than this below Mario's y -> drop off screen

/* states */
localparam [1:0] ROLL = 2'd0, FALL = 2'd1, LADDER = 2'd2, DROP = 2'd3;
/* types */
localparam [1:0] T1 = 2'd1, T2 = 2'd2, T4 = 2'd3;

/* ---------------- LADDER TOPS THE BARRELS CAN USE ----------------
   These MUST match the ladders in girders.v:
     x       = ladder X
     top y   = where an 8x8 box stands on the upper girder  (UT - 8)
     bot y   = where it stands on the lower girder           (LT - 8)
   Includes the broken ladders - barrels go down those too.
   Returns the bottom y if (x, y) is exactly at a ladder top, else 0. */
function [7:0] lad_bot_at;
	input [7:0] x;
	input [7:0] y;
	begin
		if      (x == 8'd36 && y == 8'd122) lad_bot_at = 8'd144;   // L0: G1 -> G0
		else if (x == 8'd84 && y == 8'd101) lad_bot_at = 8'd125;   // L1: G2 -> G1
		else if (x == 8'd20 && y == 8'd79)  lad_bot_at = 8'd105;   // L2: G3 -> G2
		else if (x == 8'd68 && y == 8'd60)  lad_bot_at = 8'd82;    // L3: G4 -> G3
		else if (x == 8'd84 && y == 8'd36)  lad_bot_at = 8'd59;    // L4: G5 -> G4
		else if (x == 8'd52 && y == 8'd103) lad_bot_at = 8'd123;   // B0 (broken): G2 -> G1
		else if (x == 8'd36 && y == 8'd62)  lad_bot_at = 8'd80;    // B1 (broken): G4 -> G3
		else                                lad_bot_at = 8'd0;
	end
endfunction

/* ---------------- BARREL SLOTS ----------------
   ramstyle = "logic" keeps these as plain registers: we read them the same
   clock we pick the slot, and a block RAM would answer one clock late. */
(* ramstyle = "logic" *) reg        b_on   [0:5];   // slot in use
(* ramstyle = "logic" *) reg  [7:0] b_x    [0:5];
(* ramstyle = "logic" *) reg  [7:0] b_y    [0:5];
(* ramstyle = "logic" *) reg  [1:0] b_st   [0:5];   // ROLL / FALL / LADDER / DROP
(* ramstyle = "logic" *) reg        b_dir  [0:5];   // 1 = rolling right, 0 = left
(* ramstyle = "logic" *) reg  [3:0] b_bnc  [0:5];   // bounce step 1..13, 0 = not bouncing
(* ramstyle = "logic" *) reg  [4:0] b_fall [0:5];   // how far it has fallen (to tell slope steps from real falls)
(* ramstyle = "logic" *) reg  [7:0] b_tgt  [0:5];   // ladder: y where it reaches the girder below
(* ramstyle = "logic" *) reg  [1:0] b_type [0:5];
(* ramstyle = "logic" *) reg        b_under[0:5];   // passed under Mario during his current jump

/* ---------------- FSM REGISTERS ---------------- */
localparam [3:0] S_IDLE   = 4'd0,
                 E_NEXT   = 4'd1,   // erase: find the next barrel
                 E_PIX    = 4'd2,   // erase: 64 pixels of background
                 E_END    = 4'd3,
                 D_NEXT   = 4'd4,   // draw: find the next barrel (or spawn one)
                 D_CHECK  = 4'd5,   // draw: look at the 8 pixels under the barrel
                 D_UPDATE = 4'd6,   // draw: move it one step
                 D_PIX    = 4'd7,   // draw: 64 pixels of barrel image
                 D_END    = 4'd8;

reg  [3:0]  S;
reg  [2:0]  i;              // which slot we're on
reg  [5:0]  p;              // which of the 64 pixels (or which of the 8 checks)
reg         sup;            // a girder is under the barrel
reg         hit_acc;        // hits found during this draw pass
reg  [15:0] lfsr;           // random numbers
reg  [7:0]  frame_cnt;
reg  [7:0]  spawn_timer;
reg         spawn_pending;  // time for a new barrel, waiting for a free slot
reg  [2:0]  seq;            // position in the group of 8 barrels

/* the slot we're working on right now */
wire [7:0] cx    = b_x[i];
wire [7:0] cy    = b_y[i];
wire [1:0] cst   = b_st[i];
wire       cdir  = b_dir[i];
wire [3:0] cbnc  = b_bnc[i];
wire [4:0] cfall = b_fall[i];
wire [7:0] ctgt  = b_tgt[i];
wire [1:0] ctype = b_type[i];

/* ---------------- LOOKUPS AND ADDRESSES ---------------- */
/* pixel p of the current barrel (same order as Mario: column = p[5:3], row = p[2:0]) */
wire [7:0] pix_gx = cx + p[5:3];
wire [7:0] pix_gy = cy + p[2:0];

/* D_CHECK looks at the row under the barrel; otherwise we look up the pixel itself */
assign q_gx = (S == D_CHECK) ? (cx + p[2:0]) : pix_gx;
assign q_gy = (S == D_CHECK) ? (cy + 8'd8)   : pix_gy;

/* game -> memory address (must match girders.v and the top module) */
wire [7:0]  pix_mx   = ROTATE_CW ? pix_gy : (8'd159 - pix_gy);
wire [6:0]  pix_my   = ROTATE_CW ? (7'd119 - pix_gx[6:0]) : pix_gx[6:0];
wire [14:0] pix_addr = pix_mx * 15'd120 + pix_my;

/* the barrel picture; while rolling it's flipped upside-down every 4 frames so it looks like it spins */
wire        spin = frame_cnt[2] && (cst == ROLL);
wire [23:0] img_color;
wire        img_clear;

barrel_side_image img(
	.row(spin ? (3'd7 - p[2:0]) : p[2:0]),
	.col(spin ? (3'd7 - p[5:3]) : p[5:3]),
	.color(img_color),
	.transparent(img_clear)
);

/* ---------------- ONE PHYSICS STEP FOR THE CURRENT BARREL ----------------
   Inputs: the current slot, sup (girder under it?), a random number, Mario's y.
   Outputs: the slot's next values (n...). D_UPDATE copies them into the slot. */
reg  [7:0] nx, ny, ntgt;
reg  [1:0] nst;
reg        ndir, non;
reg  [3:0] nbnc;
reg  [4:0] nfall;

wire [7:0] step_x     = cdir ? (cx + 8'd1) : (cx - 8'd1);
wire [7:0] lbot       = lad_bot_at(cx, cy);
wire [8:0] below_line = {1'b0, mario_y} + BELOW_GAP;
wire [7:0] cy_plus1   = cy + 8'd1;

always @(*)
begin
	/* default: nothing changes */
	nx = cx; ny = cy; nst = cst; ndir = cdir; nbnc = cbnc; nfall = cfall; ntgt = ctgt; non = 1'b1;

	case (cst)
		ROLL:
			if (cbnc != 4'd0)
			begin
				/* bouncing after a landing: y moves by [-1,0,0,-1,0,0,0,0,0,+1,0,0,+1] */
				if (cbnc == 4'd1 || cbnc == 4'd4)
					ny = cy - 8'd1;
				else if (cbnc == 4'd10 || cbnc == 4'd13)
					ny = cy + 8'd1;
				nx   = step_x;
				nbnc = (cbnc == 4'd13) ? 4'd0 : (cbnc + 4'd1);
			end
			else if (!sup)
			begin
				/* rolled off an edge (or onto a lower slope step) */
				nst   = FALL;
				ny    = cy_plus1;
				nfall = 5'd1;
			end
			else if (lbot != 8'd0 && lfsr[1:0] == 2'b00)
			begin
				/* at a ladder top and the dice say go down (1 in 4) */
				nst  = LADDER;
				ntgt = lbot;
				ny   = cy_plus1;
			end
			else if ((!cdir && cx == 8'd0) || (cdir && cx == 8'd112))
				non = 1'b0;            // reached the edge of the screen (the oil drum at the bottom left)
			else
				nx = step_x;           // keep rolling

		FALL:
			if (sup)
			begin
				nfall = 5'd0;
				if (cfall >= BIG_FALL)
				begin
					/* a real landing on a new girder */
					if (ctype != T4 && {1'b0, cy} > below_line)
					begin
						nst = DROP;      // landed too far below Mario: drop off the screen
						ny  = cy_plus1;
					end
					else
					begin
						nst  = ROLL;
						ndir = ~cdir;    // next girder slopes the other way
						nbnc = 4'd1;     // start the bounce
					end
				end
				else
					nst = ROLL;          // just a 1-pixel slope step: keep rolling
			end
			else
			begin
				ny = cy_plus1;
				if (cfall != 5'd31)
					nfall = cfall + 5'd1;
			end

		LADDER:
		begin
			ny = cy_plus1;             // straight down, through the girders
			if (cy_plus1 == ctgt)
			begin
				/* reached the girder below */
				if (ctype != T4 && {1'b0, cy_plus1} > below_line)
					nst = DROP;
				else
				begin
					nst  = ROLL;
					ndir = ~cdir;
				end
			end
		end

		DROP:
			if (ctype == T1 && cy >= 8'd144)
			begin
				/* type 1 hit the bottom girder: bounce, then roll left to the oil drum */
				nst  = ROLL;
				ndir = 1'b0;
				nbnc = 4'd1;
			end
			else if (cy >= 8'd151)
				non = 1'b0;            // fell off the bottom of the screen
			else
				ny = cy_plus1;
	endcase
end

/* does the barrel's new spot touch Mario? (boxes closer than 5 pixels both ways,
   a little smaller than 8 so a jump can clear a barrel) */
wire [7:0] hdx    = (nx > mario_x) ? (nx - mario_x) : (mario_x - nx);
wire [7:0] hdy    = (ny > mario_y) ? (ny - mario_y) : (mario_y - ny);
wire       hit_now = non && (hdx < 8'd5) && (hdy < 8'd5);

/* JUMPING OVER A BARREL = 10 points:
   while Mario is in the air, mark the barrel when it's right under him
   (within 3 pixels sideways, up to 16 rows below his y). When he lands, every
   marked barrel that isn't touching him scores. Scoring on the landing means
   a jump that ends on top of the barrel (a hit) gives nothing. */
wire       cunder    = b_under[i];
wire       under_now = non && mario_air && (hdx < 8'd4) && (ny > mario_y) && ((ny - mario_y) <= 8'd16);
wire       score_now = non && !mario_air && cunder && !hit_now;

/* HAMMER: with the hammer, a barrel that touches the hammer's box (closer than
   7 pixels both ways) OR touches Mario gets smashed instead of hurting him. */
wire [7:0] adx       = (nx > ham_x) ? (nx - ham_x) : (ham_x - nx);
wire [7:0] ady       = (ny > ham_y) ? (ny - ham_y) : (ham_y - ny);
wire       smash_now = non && ham_on && (((adx < 8'd7) && (ady < 8'd7)) || hit_now);

/* type of the next barrel in the group of 8 */
wire [1:0] new_type = (seq == 3'd0) ? ((lfsr[2:0] == 3'd0) ? T1 : T4)
                                    : ((lfsr[3:0] == 4'd0) ? T4 : T2);

/* ---------------- MAIN FSM ---------------- */
integer k;

always @(posedge clk or negedge rst)
begin
	if (rst == 1'b0)
	begin
		for (k = 0; k < 6; k = k + 1)
			b_on[k] <= 1'b0;
		S             <= S_IDLE;
		i             <= 3'd0;
		p             <= 6'd0;
		sup           <= 1'b0;
		hit           <= 1'b0;
		hit_acc       <= 1'b0;
		erase_done    <= 1'b0;
		draw_done     <= 1'b0;
		wr_addr       <= 15'd0;
		wr_data       <= 24'd0;
		wr_en         <= 1'b0;
		lfsr          <= 16'hACE1;   // any non-zero start
		frame_cnt     <= 8'd0;
		spawn_timer   <= 8'd0;
		spawn_pending <= 1'b0;
		seq           <= 3'd0;
		score_tick    <= 1'b0;
		smash_tick    <= 1'b0;
	end
	else
	begin
		/* random numbers: 16-bit LFSR, steps every clock */
		lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};

		erase_done <= 1'b0;   // done signals are 1-clock pulses
		draw_done  <= 1'b0;
		score_tick <= 1'b0;
		smash_tick <= 1'b0;

		case (S)
			S_IDLE:
			begin
				wr_en <= 1'b0;
				if (erase_go)
				begin
					i <= 3'd0;
					S <= E_NEXT;
				end
				else if (draw_go && clear)
				begin
					/* Mario was hit (or game over): the barrels were already erased
					   this frame, so just empty every slot and restart DK's timer */
					for (k = 0; k < 6; k = k + 1)
						b_on[k] <= 1'b0;
					spawn_timer   <= 8'd0;
					spawn_pending <= 1'b0;
					seq           <= 3'd0;
					hit           <= 1'b0;
					draw_done     <= 1'b1;
				end
				else if (draw_go)
				begin
					i         <= 3'd0;
					hit_acc   <= 1'b0;
					frame_cnt <= frame_cnt + 8'd1;
					/* spawn timer: one tick per frame */
					if (!spawn_pending)
					begin
						if (spawn_timer >= SPAWN_GAP)
						begin
							spawn_pending <= 1'b1;
							spawn_timer   <= {2'b00, lfsr[5:0]};   // next gap is 117..180 frames
						end
						else
							spawn_timer <= spawn_timer + 8'd1;
					end
					S <= D_NEXT;
				end
			end

			/* -------- ERASE: repaint the background under every barrel -------- */
			E_NEXT:
				if (i == NB)
				begin
					erase_done <= 1'b1;
					S <= S_IDLE;
				end
				else if (b_on[i])
				begin
					p <= 6'd0;
					S <= E_PIX;
				end
				else
					i <= i + 3'd1;

			E_PIX:
			begin
				wr_addr <= pix_addr;
				wr_data <= q_color;        // what's behind the barrel at this pixel
				wr_en   <= 1'b1;
				p <= p + 6'd1;
				if (p == 6'd63)
					S <= E_END;
			end

			E_END:
			begin
				wr_en <= 1'b0;             // (the last pixel's write lands this clock)
				i <= i + 3'd1;
				S <= E_NEXT;
			end

			/* -------- DRAW: move each barrel one step and draw it -------- */
			D_NEXT:
				if (i == NB)
				begin
					hit       <= hit_acc;
					draw_done <= 1'b1;
					S <= S_IDLE;
				end
				else if (b_on[i])
				begin
					p   <= 6'd0;
					sup <= 1'b0;
					S   <= D_CHECK;
				end
				else if (spawn_pending)
				begin
					/* DK throws a new barrel into this empty slot (it's handled next clock) */
					b_on[i]   <= 1'b1;
					b_type[i] <= new_type;
					b_x[i]    <= (new_type == T1) ? T1_X : SPAWN_X;
					b_y[i]    <= SPAWN_Y;
					b_st[i]   <= (new_type == T1) ? DROP : ROLL;
					b_dir[i]  <= 1'b1;         // rolls right, away from DK
					b_bnc[i]  <= 4'd0;
					b_fall[i] <= 5'd0;
					b_tgt[i]  <= 8'd0;
					b_under[i] <= 1'b0;
					spawn_pending <= 1'b0;
					seq <= seq + 3'd1;
				end
				else
					i <= i + 3'd1;

			D_CHECK:
			begin
				/* 8 clocks: is any pixel in the row under the barrel a girder? */
				sup <= sup | q_hit;
				p <= p + 6'd1;
				if (p[2:0] == 3'd7)
					S <= D_UPDATE;
			end

			D_UPDATE:
			begin
				b_x[i]    <= nx;
				b_y[i]    <= ny;
				b_st[i]   <= nst;
				b_dir[i]  <= ndir;
				b_bnc[i]  <= nbnc;
				b_fall[i] <= nfall;
				b_tgt[i]  <= ntgt;
				b_on[i]   <= non && !smash_now;   // smashed barrels are gone (already erased this frame)
				if (smash_now)
					smash_tick <= 1'b1;            // +100
				else if (hit_now)
					hit_acc <= 1'b1;               // no hammer: Mario loses a heart
				/* jump-over scoring */
				if (under_now)
					b_under[i] <= 1'b1;
				else if (!mario_air)
					b_under[i] <= 1'b0;   // Mario is down: forget the mark (after scoring it)
				if (score_now && !smash_now)
					score_tick <= 1'b1;
				p <= 6'd0;
				S <= (non && !smash_now) ? D_PIX : D_END;   // gone or smashed: don't draw it
			end

			D_PIX:
			begin
				wr_addr <= pix_addr;
				wr_data <= img_color;
				wr_en   <= !img_clear;     // see-through pixels: don't write (background is already there)
				p <= p + 6'd1;
				if (p == 6'd63)
					S <= D_END;
			end

			D_END:
			begin
				wr_en <= 1'b0;
				i <= i + 3'd1;
				S <= D_NEXT;
			end

			default: S <= S_IDLE;
		endcase
	end
end

endmodule