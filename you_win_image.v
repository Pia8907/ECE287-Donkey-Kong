////////////////////////////////////////////////////////////////////////////////////
// you_win_image.v - the full-screen "YOU WIN!" picture (120 x 160), as a ROM.
//
// The picture has only 5 colors, so each pixel is stored as a 3-bit color
// number (19,200 x 3 bits ~ 58 Kbits of on-chip memory) instead of 24-bit RGB.
// The numbers are in you_win.hex - put that file in your Quartus project folder.
//
// The pixels are stored in the SAME order as the frame memory
// (address = mem_x * 120 + mem_y, monitor turned clockwise, ROTATE_CW = 1),
// so the top module can copy address 0, 1, 2, ... straight into the frame.
//
// Like the frame memory, the read takes 1 clock: give addr, get color next clock.
/////////////////////////////////////////////////////////////////////////////////////

module you_win_image(
	input             clk,
	input      [14:0] addr,    // 0..19199
	output reg [23:0] color
);

reg [2:0] rom [0:19199];
initial $readmemh("you_win.hex", rom);

reg [2:0] idx;
always @(posedge clk)
	idx <= rom[addr];

/* color number -> RGB */
always @(*)
begin
	case (idx)
		3'd0:    color = 24'h804325;   // brown background
		3'd1:    color = 24'hF3B830;   // gold
		3'd2:    color = 24'h000000;   // black
		3'd3:    color = 24'hA02121;   // red
		3'd4:    color = 24'hFFFFFF;   // white
		default: color = 24'h000000;
	endcase
end

endmodule