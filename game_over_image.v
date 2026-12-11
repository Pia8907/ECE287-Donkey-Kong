////////////////////////////////////////////////////////////////////////////////////
// game_over_image.v - the full-screen "GAME OVER" picture (120 x 160), as a ROM.
//
// Same idea as you_win_image.v. This picture has only 3 colors, so each pixel
// is a 2-bit color number (19,200 x 2 bits ~ 38 Kbits of on-chip memory).
// The numbers are in game_over.hex - put that file in your Quartus project
// folder (next to the .qpf), like you_win.hex.
//
// Pixels are in frame-memory order (address = mem_x * 120 + mem_y, ROTATE_CW = 1).
// The read takes 1 clock: give addr, get color next clock.
/////////////////////////////////////////////////////////////////////////////////////

module game_over_image(
	input             clk,
	input      [14:0] addr,    // 0..19199
	output reg [23:0] color
);

reg [1:0] rom [0:19199];
initial $readmemh("game_over.hex", rom);

reg [1:0] idx;
always @(posedge clk)
	idx <= rom[addr];

/* color number -> RGB */
always @(*)
begin
	case (idx)
		2'd0:    color = 24'h951C1C;   // red background
		2'd1:    color = 24'hFFFFFF;   // white letters
		2'd2:    color = 24'h000000;   // black (the sad face)
		default: color = 24'h000000;
	endcase
end

endmodule