module vga_driver_to_frame_buf	(
    	//////////// ADC //////////
	//output		          		ADC_CONVST,
	//output		          		ADC_DIN,
	//input 		          		ADC_DOUT,
	//output		          		ADC_SCLK,

	//////////// Audio //////////
	//input 		          		AUD_ADCDAT,
	//inout 		          		AUD_ADCLRCK,
	//inout 		          		AUD_BCLK,
	//output		          		AUD_DACDAT,
	//inout 		          		AUD_DACLRCK,
	//output		          		AUD_XCK,

	//////////// CLOCK //////////
	//input 		          		CLOCK2_50,
	//input 		          		CLOCK3_50,
	//input 		          		CLOCK4_50,
	input 		          		CLOCK_50,

	//////////// SDRAM //////////
	//output		    [12:0]		DRAM_ADDR,
	//output		     [1:0]		DRAM_BA,
	//output		          		DRAM_CAS_N,
	//output		          		DRAM_CKE,
	//output		          		DRAM_CLK,
	//output		          		DRAM_CS_N,
	//inout 		    [15:0]		DRAM_DQ,
	//output		          		DRAM_LDQM,
	//output		          		DRAM_RAS_N,
	//output		          		DRAM_UDQM,
	//output		          		DRAM_WE_N,

	//////////// I2C for Audio and Video-In //////////
	//output		          		FPGA_I2C_SCLK,
	//inout 		          		FPGA_I2C_SDAT,

	//////////// SEG7 //////////
	output		     [6:0]		HEX0,
	output		     [6:0]		HEX1,
	output		     [6:0]		HEX2,
	output		     [6:0]		HEX3,
	//output		     [6:0]		HEX4,
	//output		     [6:0]		HEX5,

	//////////// IR //////////
	//input 		          		IRDA_RXD,
	//output		          		IRDA_TXD,

	//////////// KEY //////////
	input 		     [3:0]		KEY,

	//////////// LED //////////
	output		     [9:0]		LEDR,

	//////////// PS2 //////////
	//inout 		          		PS2_CLK,
	//inout 		          		PS2_CLK2,
	//inout 		          		PS2_DAT,
	//inout 		          		PS2_DAT2,

	//////////// SW //////////
	input 		     [9:0]		SW,

	//////////// Video-In //////////
	//input 		          		TD_CLK27,
	//input 		     [7:0]		TD_DATA,
	//input 		          		TD_HS,
	//output		          		TD_RESET_N,
	//input 		          		TD_VS,

	//////////// VGA //////////
	output		          		VGA_BLANK_N,
	output		     [7:0]		VGA_B,
	output		          		VGA_CLK,
	output		     [7:0]		VGA_G,
	output		          		VGA_HS,
	output		     [7:0]		VGA_R,
	output		          		VGA_SYNC_N,
	output		          		VGA_VS

	//////////// GPIO_0, GPIO_0 connect to GPIO Default //////////
	//inout 		    [35:0]		GPIO_0,

	//////////// GPIO_1, GPIO_1 connect to GPIO Default //////////
	//inout 		    [35:0]		GPIO_1

);

// HEX3..HEX0 show the score (see SCORE near the bottom).

// DONE STANDARD PORT DECLARATION ABOVE
/* HANDLE SIGNALS FOR CIRCUIT */
wire clk;
wire rst;

assign clk = CLOCK_50;
assign rst = SW[0];    // SW0 up = start / run, SW0 down = reset (rst is active low)

wire [9:0]SW_db;

debounce_switches db(
.clk(clk),
.rst(rst),
.SW(SW),
.SW_db(SW_db)
);

/* ---------------- SCREEN ORIENTATION / COLORS ---------------- */
/* 1 = monitor turned clockwise (old top edge on the right), 0 = counter-clockwise */
parameter ROTATE_CW = 1;
parameter [23:0] GIRDER_COLOR = 24'hFF1E64;
parameter [23:0] LADDER_COLOR = 24'h00D8FF;
parameter [23:0] BLACK        = 24'h000000;
parameter [23:0] WHITE        = 24'hFFFFFF;

// VGA DRIVER
wire active_pixels; // is on when we're in the active draw space
wire frame_done;
wire [9:0]x; // current x
wire [9:0]y; // current y - 10 bits = 1024 ... a little bit more than we need

/* the 3 signals to set to write to the picture (muxed below) */
wire [14:0] the_vga_draw_frame_write_mem_address;
wire [23:0] the_vga_draw_frame_write_mem_data;
wire the_vga_draw_frame_write_a_pixel;

/* This is the frame driver point that you can write to the draw_frame */
vga_frame_driver my_frame_driver(
	.clk(clk),
	.rst(rst),

	.active_pixels(active_pixels),
	.frame_done(frame_done),

	.x(x),
	.y(y),

	.VGA_BLANK_N(VGA_BLANK_N),
	.VGA_CLK(VGA_CLK),
	.VGA_HS(VGA_HS),
	.VGA_SYNC_N(VGA_SYNC_N),
	.VGA_VS(VGA_VS),
	.VGA_B(VGA_B),
	.VGA_G(VGA_G),
	.VGA_R(VGA_R),

	.the_vga_draw_frame_write_mem_address(the_vga_draw_frame_write_mem_address),
	.the_vga_draw_frame_write_mem_data(the_vga_draw_frame_write_mem_data),
	.the_vga_draw_frame_write_a_pixel(the_vga_draw_frame_write_a_pixel)
);

/* ---------------- BOX (game coordinates, portrait 120 x 160) ---------------- */
reg [7:0] bx;           // left edge of box, 0..112
reg [7:0] by;           // top edge of box,  0..152
reg [5:0] cnt;          // 0..63, which of the 64 pixels we are on
reg frame_done_prev;    // frame_done from one clock ago

/* game coordinate of the box pixel we're on right now */
wire [7:0] px_gx = bx + cnt[5:3];
wire [7:0] px_gy = by + cnt[2:0];

/* game -> memory coordinates (must match girders.v) */
wire [7:0] px_mx = ROTATE_CW ? px_gy : (8'd159 - px_gy);
wire [6:0] px_my = ROTATE_CW ? (7'd119 - px_gx[6:0]) : px_gx[6:0];
wire [14:0] px_addr = px_mx * 15'd120 + px_my;

/* ---------------- COLLISION CHECK ----------------
   CHECK_X looks at the column the box would step into (bx-1 or bx+8), 9 pixels:
     row by-1        -> "top"  (the spot above the box after a step up)
     rows by..by+6   -> "mid"  (the box's body)
     row by+7        -> "low"  (the box's feet)
   - nothing in mid or low          -> move sideways
   - only low hit (a 1-pixel step)  -> move sideways AND up 1 (step up the slope)
   - anything in mid                -> wall, don't move
   CHECK_Y looks at one row, 8 pixels wide:
     - row ABOVE the box (by-1) while jumping up   -> bump your head = stop rising
     - row BELOW the box (by+8) otherwise          -> GRAVITY: fall 1 pixel per
       frame unless a girder is under him (that also tells us he's "grounded")

   JUMP (KEY[2]): only from the ground. Rise 1 pixel/frame for JUMP_UP frames,
   float for JUMP_HANG frames, then gravity brings him down. Left/right still
   work in the air. Each press = one jump (holding it doesn't keep bouncing).

   LADDERS (KEY[3], girders.v tells us where they are):
   - Hold KEY[3] to climb, 1 pixel per frame, when Mario is lined up with a
     ladder (within 2 pixels - he snaps onto it).
   - Direction is picked when you PRESS it: at the bottom = up, at the top =
     down, in the middle of a ladder = the opposite of the last direction.
     Reaching an end while holding just stops him there.
   - While climbing he passes through girders (no collision check).
   - In the MIDDLE of a ladder there is no gravity and left/right/jump are
     ignored, so letting go of KEY[3] leaves him hanging there.
   - He can only get on a ladder from the ground (not in the middle of a jump). */
reg [7:0] S;
parameter WAIT_FRAME = 8'd0,   // wait for the screen to finish drawing
          ERASE      = 8'd1,   // repaint what was under the old box (girder, ladder or black)
          DRAW       = 8'd2,   // paint the new box (the Mario sprite)
          CHECK_X    = 8'd3,   // can the box move left/right?
          CHECK_Y    = 8'd4,   // can the box jump up / fall / climb?
          B_ERASE    = 8'd5,   // barrels.v erases every barrel (we wait)
          B_DRAW     = 8'd6,   // barrels.v moves + draws every barrel (we wait)
          HEARTS     = 8'd7,   // redraw the 3 heart slots (top right)
          HAM_ERASE  = 8'd8,   // erase the hammer where it was drawn last frame
          HAM_DRAW   = 8'd9,   // draw the hammer (floating on girder 3, or in Mario's hands)
          END_DRAW   = 8'd10,  // game ended: copy YOU WIN (reached the cat) or GAME OVER
                               // (no hearts left) over the whole screen
          END_HOLD   = 8'd11;  // ...and stay there until SW0 reset

parameter [4:0] JUMP_UP    = 5'd8;    // pixels Mario rises in a jump
parameter [4:0] JUMP_HANG  = 5'd6;    // frames he floats at the top of the jump
parameter [4:0] JUMP_TOTAL = JUMP_UP + JUMP_HANG;

reg move_l, move_r, move_u, move_d;   // moves wanted this frame (move_u = jump rise, move_d = gravity)
reg climb_u, climb_d;                 // climbing this frame
reg [7:0] climb_x;                    // ladder x to snap to while climbing
reg climb_dir;                        // 1 = climbing up, 0 = climbing down
reg on_lad;                           // Mario got on a ladder by climbing (not by jumping past it)
reg grounded;                         // a girder was right under Mario last frame
reg [4:0] jump_left;                  // jump frames left: > JUMP_HANG = rising, 1..JUMP_HANG = floating
reg key2_prev, key3_prev;             // last frame's buttons, to spot new presses
reg facing_left;                      // 1 = draw Mario mirrored (facing left)

/* ---------------- LIVES ----------------
   3 hearts at the top right. A barrel hit takes one heart, puts Mario back at
   the start and clears the barrels (like the arcade game). No hearts left =
   game over: everything stops until SW0 resets the game. */
reg  [1:0] lives;                     // 3, 2, 1, 0
reg        respawn;                   // 1 for the frame right after a hit
wire       game_over = (lives == 2'd0);
parameter [7:0] START_X = 8'd8;       // Mario's start spot
parameter [7:0] START_Y = 8'd144;
parameter [7:0] HEART_X = 8'd96;      // hearts at x 96..119 (3 x 8 wide), the very top right
parameter [7:0] HEART_Y = 8'd0;

/* ---------------- HAMMER ----------------
   Floats on the 3rd girder (G2) at Mario's height. Walk into it to pick it up.
   For HAMMER_FRAMES frames (~7 s) Mario swings it - over his head, then out
   in front, switching every 8 frames - and any barrel that touches Mario or the
   hammer is smashed (+100). While holding it he can't jump or climb (like the
   arcade game). A hit / reset puts the hammer back on its girder. */
parameter [7:0] HAM_X = 8'd32;          // hammer spot on girder 3 (x 32..39)
parameter [7:0] HAM_Y = 8'd100;         // rows 100..107; Mario stands there at y 104
/* ---------------- END SCREENS ----------------
   WIN: the cat sits on the very top girder (drawn by girders.v - keep these the
   same as CAT_X / CAT_Y there). When Mario touches it, the next frame copies
   the YOU WIN picture (you_win_image.v) over the whole screen.
   LOSE: when the last heart is gone, the next frame copies the GAME OVER
   picture (game_over_image.v) instead.
   Either way the game stops there; the score stays on HEX3..HEX0.
   SW0 down/up starts a new game. */
parameter [7:0] CAT_X = 8'd52;
parameter [7:0] CAT_Y = 8'd16;
reg        won;
reg [14:0] waddr;                       // END_DRAW: which of the 19,200 pixels
wire [23:0] win_color;
wire [23:0] lose_color;

you_win_image win_img(
	.clk(clk),
	.addr(waddr),
	.color(win_color)                   // arrives 1 clock after waddr
);

game_over_image lose_img(
	.clk(clk),
	.addr(waddr),
	.color(lose_color)
);

parameter [9:0] HAMMER_FRAMES = 10'd420;   // 420 frames = 7 seconds (60 frames per second)
reg        ham_present;                 // hammer is waiting on its girder
reg  [9:0] ham_time;                    // frames of hammer left (0 = not holding)
reg        ham_drawn;                   // hammer was drawn last frame at (hd_x, hd_y)
reg  [7:0] hd_x, hd_y;
reg  [7:0] fcount;                      // frame counter (for the swing)
wire       holding  = (ham_time != 10'd0);
wire       swing_up = fcount[3];        // toggles every 8 frames
wire       front_ok = facing_left ? (bx >= 8'd8) : (bx <= 8'd104);   // room in front of Mario?
wire       ham_front = holding && !swing_up && front_ok;               // hammer out in front
/* where the hammer is this frame */
wire [7:0] ham_x = !holding  ? HAM_X :
                   ham_front ? (facing_left ? bx - 8'd8 : bx + 8'd8) : bx;   // in front / overhead
wire [7:0] ham_y = !holding  ? HAM_Y :
                   ham_front ? by : (by - 8'd8);
wire       ham_visible = holding || ham_present;
reg  [7:0] hcnt;                      // HEARTS state: 0..191 = heart (hcnt[7:6]) and pixel (hcnt[5:0])
reg blocked;                          // CHECK_Y: saw a girder pixel
reg hit_top, hit_mid;                 // CHECK_X: girder above / in the body

wire [7:0] chk_gx = (S == CHECK_X) ? (move_r ? bx + 8'd8 : bx - 8'd1)   : (bx + cnt[2:0]);
wire [7:0] chk_gy = (S == CHECK_X) ? (by + cnt[3:0] - 8'd1)            :
                    (move_u ? by - 8'd1 : by + 8'd8);

/* the girder lookup port is shared: checks use it in CHECK_X/CHECK_Y, ERASE/DRAW use it otherwise */
wire checking = (S == CHECK_X) || (S == CHECK_Y);
wire barrel_turn = (S == B_ERASE) || (S == B_DRAW);   // barrels.v is using the lookup + write ports
wire [7:0] b_q_gx, b_q_gy;                            // barrels.v's lookup coordinates
/* HEARTS state: which heart pixel we're on (same pixel order as Mario) */
wire [7:0] h_gx = HEART_X + {3'b000, hcnt[7:6], 3'b000} + hcnt[5:3];   // heart k starts at HEART_X + 8k
wire [7:0] h_gy = HEART_Y + hcnt[2:0];
wire hearts_turn = (S == HEARTS);
/* hammer states: HAM_ERASE uses last frame's spot, HAM_DRAW the new one */
wire [7:0] hm_x  = (S == HAM_ERASE) ? hd_x : ham_x;
wire [7:0] hm_y  = (S == HAM_ERASE) ? hd_y : ham_y;
wire [7:0] hm_gx = hm_x + cnt[5:3];
wire [7:0] hm_gy = hm_y + cnt[2:0];
wire ham_turn = (S == HAM_ERASE) || (S == HAM_DRAW);
wire [7:0] q_gx = barrel_turn ? b_q_gx : (hearts_turn ? h_gx : (ham_turn ? hm_gx : (checking ? chk_gx : px_gx)));
wire [7:0] q_gy = barrel_turn ? b_q_gy : (hearts_turn ? h_gy : (ham_turn ? hm_gy : (checking ? chk_gy : px_gy)));
wire       q_hit;   // girder pixel (solid)
wire       q_lad;   // ladder pixel (just for repainting)

/* background color at the box pixel we're on (what's behind Mario) */
wire [23:0] q_color;   // from girders.v: DK, girder, ladder or black
wire [23:0] bg_color = q_color;

/* ladder info for where the box is now */
wire       lad_zone;
wire [7:0] lad_lx, lad_top, lad_bot;
wire       lad_mid;

/* ---------------- GIRDERS + LADDERS ---------------- */
wire [14:0] g_addr;
wire [23:0] g_data;
wire        g_wren;
wire        g_done;

girders #(
	.ROTATE_CW(ROTATE_CW),
	.GIRDER_COLOR(GIRDER_COLOR),
	.LADDER_COLOR(LADDER_COLOR),
	.BG_COLOR(BLACK)
) level (
	.clk(clk),
	.rst(rst),
	.wr_addr(g_addr),
	.wr_data(g_data),
	.wr_en(g_wren),
	.done(g_done),
	.q_gx(q_gx),
	.q_gy(q_gy),
	.q_hit(q_hit),
	.q_lad(q_lad),
	.q_color(q_color),
	.m_bx(bx),
	.m_by(by),
	.lad_zone(lad_zone),
	.lad_lx(lad_lx),
	.lad_top(lad_top),
	.lad_bot(lad_bot),
	.lad_mid(lad_mid)
);

/* ---------------- BUTTONS (active low: 0 = pressed) ---------------- */
wire key_r    = (KEY[0] == 1'b0);   // move right
wire key_l    = (KEY[1] == 1'b0);   // move left
wire key_jump = (KEY[2] == 1'b0);   // jump
wire key_lad  = (KEY[3] == 1'b0);   // climb (up or down)
wire jump_new = key_jump && !key2_prev;   // just pressed this frame
wire lad_new  = key_lad  && !key3_prev;

/* helpers for the ERASE decisions in the FSM below */
wire hanging  = on_lad && lad_mid;          // holding onto the middle of a ladder

/* climb direction: chosen when KEY3 is newly pressed while lined up with a ladder */
wire at_bot   = (by >= lad_bot);
wire pick_dir = on_lad ? ~climb_dir         // mid-ladder: reverse
                       : at_bot;            // at the bottom: up (1), at the top: down (0)
wire next_dir = (lad_new && lad_zone) ? pick_dir : climb_dir;

wire can_climb    = lad_zone && key_lad && (grounded || on_lad) && !holding;   // no climbing with the hammer
wire climb_up_now = can_climb &&  next_dir && (by > lad_top);
wire climb_dn_now = can_climb && !next_dir && (by < lad_bot);
wire climbing_now = climb_up_now || climb_dn_now;

wire       walk_ok     = !hanging && !climbing_now;   // on the ground or in the air, not on a ladder
wire [7:0] lad_x_or_bx = lad_zone ? lad_lx : bx;

/* jump: start one on a new press while standing on a girder */
wire       start_jump = jump_new && grounded && walk_ok && !holding;   // no jumping with the hammer
wire [4:0] jump_now   = start_jump ? JUMP_TOTAL : jump_left;
wire       rising     = (jump_now > JUMP_HANG);
 
/* ---------------- MARIO SPRITE ---------------- */
wire [23:0] spr_color;   // the sprite's color at this pixel
wire        spr_clear;   // 1 = see-through pixel

mario_sprite spr(
	.row(cnt[2:0]),      // which row of the 8x8 (same bits that go into px_gy)
	.col(facing_left ? (3'd7 - cnt[5:3]) : cnt[5:3]),   // which column; read backwards to mirror him
	.color(spr_color),
	.transparent(spr_clear)
);

/* ---------------- HEART IMAGE ---------------- */
wire [23:0] heart_color;
wire        heart_clear;

heart_image heart(
	.row(hcnt[2:0]),
	.col(hcnt[5:3]),
	.color(heart_color),
	.transparent(heart_clear)
);

/* heart k is shown while k < lives (lose one: the rightmost goes first) */
wire        heart_on = (hcnt[7:6] < lives);
wire [7:0]  h_mx     = ROTATE_CW ? h_gy : (8'd159 - h_gy);
wire [6:0]  h_my     = ROTATE_CW ? (7'd119 - h_gx[6:0]) : h_gx[6:0];
wire [14:0] h_addr   = h_mx * 15'd120 + h_my;

/* ---------------- HAMMER IMAGE ----------------
   Overhead: drawn as is (head up). Out in front: turned 90 degrees so the
   head points the way Mario faces. */
wire [2:0]  hm_row = !ham_front ? cnt[2:0] : (facing_left ? cnt[5:3] : (3'd7 - cnt[5:3]));
wire [2:0]  hm_col = !ham_front ? cnt[5:3] : (facing_left ? (3'd7 - cnt[2:0]) : cnt[2:0]);
wire [23:0] hammer_color;
wire        hammer_clear;

hammer_image hammer(
	.row(hm_row),
	.col(hm_col),
	.color(hammer_color),
	.transparent(hammer_clear)
);

wire [7:0]  hm_mx   = ROTATE_CW ? hm_gy : (8'd159 - hm_gy);
wire [6:0]  hm_my   = ROTATE_CW ? (7'd119 - hm_gx[6:0]) : hm_gx[6:0];
wire [14:0] hm_addr = hm_mx * 15'd120 + hm_my;

/* ---------------- BARRELS ----------------
   barrels.v keeps up to 6 barrels. Each frame the FSM below gives it two
   turns (B_ERASE and B_DRAW) and waits for its "done" pulse. */
reg         b_erase_go, b_draw_go;   // 1-clock "your turn" pulses
wire        b_erase_done, b_draw_done;
wire [14:0] b_addr;
wire [23:0] b_data;
wire        b_wren;
wire        barrel_hit;               // a barrel touched Mario last frame
wire        score_tick;               // 1-clock pulse: Mario jumped over a barrel (+10)
wire        smash_tick;               // 1-clock pulse: the hammer smashed a barrel (+100)

barrels #(
	.ROTATE_CW(ROTATE_CW)
) the_barrels (
	.clk(clk),
	.rst(rst),
	.erase_go(b_erase_go),
	.draw_go(b_draw_go),
	.clear(respawn || game_over),     // remove all barrels (after a hit / game over)
	.erase_done(b_erase_done),
	.draw_done(b_draw_done),
	.mario_x(bx),
	.mario_y(by),
	.hit(barrel_hit),
	.mario_air(!grounded && !on_lad),  // jumping or falling, not on a ladder
	.score_tick(score_tick),
	.ham_on(holding),
	.ham_x(ham_x),
	.ham_y(ham_y),
	.smash_tick(smash_tick),
	.q_gx(b_q_gx),
	.q_gy(b_q_gy),
	.q_hit(q_hit),
	.q_color(q_color),
	.wr_addr(b_addr),
	.wr_data(b_data),
	.wr_en(b_wren)
);

/* ---------------- WRITE PORT MUX ----------------
   After reset the girders module owns the write port until it has drawn the
   whole screen. Then Mario's FSM and barrels.v share it: they take turns
   (never both writing in the same clock), so whoever is writing wins. */
reg [14:0] box_addr;
reg [23:0] box_data;
reg        box_wren;

assign the_vga_draw_frame_write_mem_address = !g_done ? g_addr : (b_wren ? b_addr : box_addr);
assign the_vga_draw_frame_write_mem_data    = !g_done ? g_data : (b_wren ? b_data : box_data);
assign the_vga_draw_frame_write_a_pixel     = !g_done ? g_wren : (b_wren | box_wren);

// LEDR9 = a barrel is touching Mario, LEDR7..0 = Mario's x
assign LEDR = {barrel_hit, 1'b0, bx};

/* ---------------- BOX FSM ----------------
   KEY[0] = move right, KEY[1] = move left, KEY[2] = jump,
   KEY[3] = climb (bottom: up, top: down, mid-ladder: each new press reverses)
   SW[0]  = reset / start (up = start / run, down = reset)
   (KEYs are active low: 0 = pressed)
   Each frame: WAIT_FRAME -> ERASE (64) -> HAM_ERASE (64) -> B_ERASE -> CHECK_X (9)
               -> CHECK_Y (8) -> B_DRAW -> DRAW (64) -> HAM_DRAW (64) -> HEARTS (192)
   When the game ends (cat reached / no hearts):
               WAIT_FRAME -> END_DRAW (19,200) -> END_HOLD (until reset) */
always @(posedge clk or negedge rst)
begin
	if (rst == 1'b0)
	begin
		S <= WAIT_FRAME;
		bx <= START_X;   // start near the bottom-left, like Mario
		by <= START_Y;   // sitting on the bottom girder (its top is row 152)
		cnt <= 6'd0;
		frame_done_prev <= 1'b0;
		box_addr <= 15'd0;
		box_data <= 24'd0;
		box_wren <= 1'b0;
		move_l <= 1'b0;
		move_r <= 1'b0;
		move_u <= 1'b0;
		move_d <= 1'b0;
		climb_u <= 1'b0;
		climb_d <= 1'b0;
		climb_x <= 8'd0;
		climb_dir <= 1'b1;
		on_lad <= 1'b0;
		grounded <= 1'b1;   // starts standing on the bottom girder
		jump_left <= 5'd0;
		key2_prev <= 1'b0;
		key3_prev <= 1'b0;
		facing_left <= 1'b0;   // the image faces right
		b_erase_go <= 1'b0;
		b_draw_go <= 1'b0;
		lives <= 2'd3;
		respawn <= 1'b0;
		won <= 1'b0;
		waddr <= 15'd0;
		ham_present <= 1'b1;   // hammer starts on its girder
		ham_time <= 10'd0;
		ham_drawn <= 1'b0;
		hd_x <= 8'd0;
		hd_y <= 8'd0;
		fcount <= 8'd0;
		hcnt <= 8'd0;
		blocked <= 1'b0;
		hit_top <= 1'b0;
		hit_mid <= 1'b0;
	end
	else
	begin
		frame_done_prev <= frame_done;
		cnt <= cnt + 1'b1;
		box_addr <= px_addr;
		b_erase_go <= 1'b0;   // "go" signals are 1-clock pulses
		b_draw_go <= 1'b0;

		case (S)
			WAIT_FRAME:
			begin
				box_wren <= 1'b0;   // not writing
				cnt <= 6'd0;
				/* wait for girders to finish, then for the screen to finish a frame */
				if (g_done == 1'b1 && frame_done == 1'b1 && frame_done_prev == 1'b0)
				begin
					waddr <= 15'd0;
					S <= (won || game_over) ? END_DRAW : ERASE;   // game ended: show the end screen
				end
			end

			ERASE:
			begin
				box_data <= bg_color;   // put back what was there
				box_wren <= 1'b1;
				if (cnt == 6'd63)   // last pixel: grab the buttons, then decide this frame's moves
				begin
					/* ladder */
					climb_u   <= climb_up_now;
					climb_d   <= climb_dn_now;
					climb_x   <= lad_x_or_bx;
					climb_dir <= next_dir;
					on_lad    <= climbing_now || hanging;   // stays on until he's off the middle of the ladder

					/* walking, jumping and gravity only when NOT hanging on / climbing a ladder.
					   Pressing both directions = no move; stop at the screen edges. */
					move_l <= walk_ok && key_l && !key_r && (bx > 8'd0);
					move_r <= walk_ok && key_r && !key_l && (bx < 8'd112);
					move_u <= walk_ok && rising;                          // jump: going up
					move_d <= walk_ok && (jump_now == 5'd0) && (by < 8'd152);   // gravity (off while jumping)
					jump_left <= walk_ok ? jump_now : 5'd0;

					key2_prev <= key_jump;
					key3_prev <= key_lad;

					/* face the way he's walking (also in the air); keep the last
					   direction when standing still, on a ladder, or pressing both */
					if (walk_ok && key_l && !key_r)
						facing_left <= 1'b1;
					else if (walk_ok && key_r && !key_l)
						facing_left <= 1'b0;

					/* reached the cat? you win (shown from the next frame on) */
					if (!game_over &&
					    ((bx > CAT_X) ? (bx - CAT_X) : (CAT_X - bx)) < 8'd6 &&
					    ((by > CAT_Y) ? (by - CAT_Y) : (CAT_Y - by)) < 8'd6)
						won <= 1'b1;

					/* hammer: pick it up by walking into it, then count its time down */
					fcount <= fcount + 8'd1;
					if (ham_present &&
					    ((bx > HAM_X) ? (bx - HAM_X) : (HAM_X - bx)) < 8'd6 &&
					    ((by > HAM_Y) ? (by - HAM_Y) : (HAM_Y - by)) < 8'd6)
					begin
						ham_present <= 1'b0;
						ham_time    <= HAMMER_FRAMES;
					end
					else if (ham_time != 10'd0)
						ham_time <= ham_time - 10'd1;

					/* a barrel hit Mario last frame: lose a heart and start over.
					   (These come after the normal moves above, so they win.) */
					if (barrel_hit && !game_over)
					begin
						lives     <= lives - 2'd1;
						respawn   <= 1'b1;        // barrels.v clears the barrels this frame
						bx        <= START_X;     // ERASE just removed him from where he was hit
						by        <= START_Y;
						move_l    <= 1'b0;
						move_r    <= 1'b0;
						move_u    <= 1'b0;
						move_d    <= 1'b0;
						climb_u   <= 1'b0;
						climb_d   <= 1'b0;
						on_lad    <= 1'b0;
						jump_left <= 5'd0;
						grounded  <= 1'b1;
						climb_dir <= 1'b1;
						facing_left <= 1'b0;
						ham_present <= 1'b1;      // hammer goes back on its girder
						ham_time    <= 10'd0;
					end
					else
					begin
						respawn <= 1'b0;
						if (game_over)
						begin
							/* game over: Mario can't move */
							move_l    <= 1'b0;
							move_r    <= 1'b0;
							move_u    <= 1'b0;
							move_d    <= 1'b0;
							climb_u   <= 1'b0;
							climb_d   <= 1'b0;
							jump_left <= 5'd0;
							ham_time  <= 10'd0;
						end
					end

					blocked <= 1'b0;
					hit_top <= 1'b0;
					hit_mid <= 1'b0;
					cnt <= 6'd0;
					S <= HAM_ERASE;
				end
			end

			HAM_ERASE:
			begin
				/* repaint the background where the hammer was drawn last frame */
				box_addr <= hm_addr;
				box_data <= bg_color;
				box_wren <= ham_drawn;
				if (!ham_drawn || cnt == 6'd63)
				begin
					b_erase_go <= 1'b1;   // barrels: erase yourselves
					S <= B_ERASE;
				end
			end

			B_ERASE:
			begin
				box_wren <= 1'b0;   // (Mario's last erase write lands this clock)
				if (b_erase_done)
				begin
					cnt <= 6'd0;
					S <= CHECK_X;
				end
			end

			CHECK_X:
			begin
				box_wren <= 1'b0;                 // (the last erase write lands this cycle)

				if (cnt == 6'd0)
					hit_top <= q_hit;             // row by-1
				else if (cnt != 6'd8)
					hit_mid <= hit_mid | q_hit;   // rows by..by+6

				if (cnt == 6'd8)                  // row by+7 (feet): q_hit is "low" right now
				begin
					if (move_l || move_r)
					begin
						if (!hit_mid && !q_hit)
						begin
							/* clear path: just move sideways */
							if (move_l) bx <= bx - 1'b1;
							if (move_r) bx <= bx + 1'b1;
						end
						else if (!hit_mid && q_hit && !hit_top && by > 8'd0)
						begin
							/* 1-pixel step in the girder: step up onto it */
							if (move_l) bx <= bx - 1'b1;
							if (move_r) bx <= bx + 1'b1;
							by <= by - 1'b1;
						end
						/* otherwise it's a wall: don't move */
					end
					blocked <= 1'b0;
					cnt <= 6'd0;
					S <= CHECK_Y;
				end
			end

			CHECK_Y:
			begin
				blocked <= blocked | q_hit;
				if (cnt == 6'd7)
				begin
					if (climb_u)
					begin
						by <= by - 1'b1;      // climb up (girders don't block ladders)
						bx <= climb_x;        // snap onto the ladder
						grounded <= 1'b0;
					end
					else if (climb_d)
					begin
						by <= by + 1'b1;      // climb down
						bx <= climb_x;
						grounded <= 1'b0;
					end
					else if (move_u)
					begin
						/* jumping up: we checked the row ABOVE the box */
						if (!(blocked | q_hit) && by > 8'd0)
						begin
							by <= by - 1'b1;
							jump_left <= jump_left - 1'b1;
						end
						else
							jump_left <= 5'd0;   // bumped his head: start falling
						grounded <= 1'b0;
					end
					else
					begin
						/* we checked the row BELOW the box */
						if (jump_left != 5'd0)
							jump_left <= jump_left - 1'b1;   // floating at the top of a jump

						if (move_d && !(blocked | q_hit))
						begin
							by <= by + 1'b1;      // gravity: nothing under us, fall 1
							grounded <= 1'b0;
						end
						else
							grounded <= blocked | q_hit;   // standing on a girder?
					end
					b_draw_go <= 1'b1;   // barrels: move and draw yourselves
					S <= B_DRAW;
				end
			end

			B_DRAW:
				if (b_draw_done)
				begin
					cnt <= 6'd0;
					S <= DRAW;        // Mario last, so he's drawn on top
				end

			DRAW:
			begin
				box_data <= spr_clear ? bg_color : spr_color;   // Mario, with see-through pixels showing what's behind
				box_wren <= 1'b1;
				if (cnt == 6'd63)   // last pixel: Mario done, now the hammer
				begin
					cnt <= 6'd0;
					S <= HAM_DRAW;
				end
			end

			HAM_DRAW:
			begin
				/* draw the hammer at its new spot (see-through pixels: no write) */
				box_addr <= hm_addr;
				box_data <= hammer_color;
				box_wren <= ham_visible && !hammer_clear;
				if (!ham_visible || cnt == 6'd63)
				begin
					ham_drawn <= ham_visible;   // remember where it is, to erase it next frame
					hd_x <= ham_x;
					hd_y <= ham_y;
					hcnt <= 8'd0;
					S <= HEARTS;
				end
			end

			HEARTS:
			begin
				/* 3 hearts x 64 pixels: a heart if we still have that life, else background */
				box_addr <= h_addr;
				box_data <= (heart_on && !heart_clear) ? heart_color : bg_color;
				box_wren <= 1'b1;
				hcnt <= hcnt + 8'd1;
				if (hcnt == 8'd191)
					S <= WAIT_FRAME;   // (WAIT_FRAME turns box_wren off after this last write)
			end

			END_DRAW:
			begin
				/* copy the picture into the frame, one pixel per clock (19,200 clocks,
				   well inside one vertical blank). The ROM answers 1 clock late, so we
				   write the pixel we asked for last clock: address waddr-1.
				   Winning comes first: touching the cat with your last heart still wins. */
				box_addr <= waddr - 15'd1;
				box_data <= won ? win_color : lose_color;
				box_wren <= (waddr != 15'd0);   // nothing has come out of the ROM yet at 0
				if (waddr == 15'd19200)
					S <= END_HOLD;              // that was the last pixel (19199)
				else
					waddr <= waddr + 15'd1;
			end

			END_HOLD:
				box_wren <= 1'b0;               // game ended - wait for SW0 reset

			default: S <= WAIT_FRAME;
		endcase
	end
end

/* ---------------- SCORE ----------------
   +10 for each barrel Mario jumps over, +100 for each barrel smashed with the
   hammer, shown on HEX3..HEX0 as 0000..9990.
   Kept in BCD (one 4-bit digit per display) so there's no binary-to-decimal
   math: adding 10 = add 1 to the tens digit and carry. The ones digit is
   always 0. Stops at 9990. Reset (SW0) sets it back to 0000. */
reg [3:0] score_tens, score_hund, score_thou;

always @(posedge clk or negedge rst)
begin
	if (rst == 1'b0)
	begin
		score_tens <= 4'd0;
		score_hund <= 4'd0;
		score_thou <= 4'd0;
	end
	else if (smash_tick)
	begin
		/* +100: add 1 to the hundreds digit and carry */
		if (score_hund != 4'd9)
			score_hund <= score_hund + 4'd1;
		else if (score_thou != 4'd9)
		begin
			score_hund <= 4'd0;
			score_thou <= score_thou + 4'd1;
		end
		/* else: at 9900+ the hundreds can't go higher, stay there */
	end
	else if (score_tick)
	begin
		if (score_tens != 4'd9)
			score_tens <= score_tens + 4'd1;
		else if (score_hund != 4'd9)
		begin
			score_tens <= 4'd0;
			score_hund <= score_hund + 4'd1;
		end
		else if (score_thou != 4'd9)
		begin
			score_tens <= 4'd0;
			score_hund <= 4'd0;
			score_thou <= score_thou + 4'd1;
		end
		/* else: 9990 is the max, stay there */
	end
end

/* digit -> 7-segment pattern. Segments are active low (0 = lit),
   bit order {g, f, e, d, c, b, a} like the DE board's HEX pins. */
function [6:0] seg7;
	input [3:0] d;
	begin
		case (d)
			4'd0: seg7 = 7'b1000000;
			4'd1: seg7 = 7'b1111001;
			4'd2: seg7 = 7'b0100100;
			4'd3: seg7 = 7'b0110000;
			4'd4: seg7 = 7'b0011001;
			4'd5: seg7 = 7'b0010010;
			4'd6: seg7 = 7'b0000010;
			4'd7: seg7 = 7'b1111000;
			4'd8: seg7 = 7'b0000000;
			4'd9: seg7 = 7'b0010000;
			default: seg7 = 7'b1111111;   // blank
		endcase
	end
endfunction

assign HEX0 = seg7(4'd0);         // ones: always 0
assign HEX1 = seg7(score_tens);
assign HEX2 = seg7(score_hund);
assign HEX3 = seg7(score_thou);

endmodule