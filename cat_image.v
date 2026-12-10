// cat_image.v - 8x8 cat (made from your GIF)
// address = {row, col}; color is {R,G,B}; transparent = 1 -> draw what's behind
module cat_image(
	input      [2:0] row,
	input      [2:0] col,
	output reg [23:0] color,
	output reg        transparent
);
always @(*)
begin
	color = 24'h000000;
	transparent = 1'b1;
	case ({row, col})
		6'd1:  begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 0 col 1
		6'd5:  begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 0 col 5
		6'd8:  begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 1 col 0
		6'd9:  begin color = 24'hF59B9B; transparent = 1'b0; end  // row 1 col 1
		6'd10: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 1 col 2
		6'd12: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 1 col 4
		6'd13: begin color = 24'hF59B9B; transparent = 1'b0; end  // row 1 col 5
		6'd14: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 1 col 6
		6'd16: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 2 col 0
		6'd17: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 2 col 1
		6'd18: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 2 col 2
		6'd19: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 2 col 3
		6'd20: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 2 col 4
		6'd21: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 2 col 5
		6'd22: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 2 col 6
		6'd25: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 3 col 1
		6'd26: begin color = 24'hF2B81D; transparent = 1'b0; end  // row 3 col 2
		6'd27: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 3 col 3
		6'd28: begin color = 24'hF2B81D; transparent = 1'b0; end  // row 3 col 4
		6'd29: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 3 col 5
		6'd32: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 4 col 0
		6'd33: begin color = 24'hFFFFFF; transparent = 1'b0; end  // row 4 col 1
		6'd34: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 4 col 2
		6'd35: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 4 col 3
		6'd36: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 4 col 4
		6'd37: begin color = 24'hFFFFFF; transparent = 1'b0; end  // row 4 col 5
		6'd38: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 4 col 6
		6'd40: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 5 col 0
		6'd41: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 5 col 1
		6'd42: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 5 col 2
		6'd43: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 5 col 3
		6'd44: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 5 col 4
		6'd45: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 5 col 5
		6'd50: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 6 col 2
		6'd51: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 6 col 3
		6'd52: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 6 col 4
		6'd53: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 6 col 5
		6'd54: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 6 col 6
		6'd58: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 7 col 2
		6'd59: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 7 col 3
		6'd60: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 7 col 4
		6'd61: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 7 col 5
		6'd62: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 7 col 6
		6'd63: begin color = 24'h2B2B2B; transparent = 1'b0; end  // row 7 col 7
		default: ;
	endcase
end
endmodule