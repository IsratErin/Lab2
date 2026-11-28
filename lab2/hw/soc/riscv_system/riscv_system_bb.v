
module riscv_system (
	button1_export,
	clk_clk,
	clk_sdram_clk,
	hex0_ext_export,
	hex1_ext_export,
	hex2_ext_export,
	hex3_ext_export,
	hex4_ext_export,
	hex5_ext_export,
	led_out_export,
	pll_areset_export,
	pll_lock_export,
	reset_reset_n,
	sdram_wire_addr,
	sdram_wire_ba,
	sdram_wire_cas_n,
	sdram_wire_cke,
	sdram_wire_cs_n,
	sdram_wire_dq,
	sdram_wire_dqm,
	sdram_wire_ras_n,
	sdram_wire_we_n,
	switches_out_export,
	vga_output_CLK,
	vga_output_HS,
	vga_output_VS,
	vga_output_BLANK,
	vga_output_SYNC,
	vga_output_R,
	vga_output_G,
	vga_output_B);	

	input	[7:0]	button1_export;
	input		clk_clk;
	output		clk_sdram_clk;
	output	[7:0]	hex0_ext_export;
	output	[7:0]	hex1_ext_export;
	output	[7:0]	hex2_ext_export;
	output	[7:0]	hex3_ext_export;
	output	[7:0]	hex4_ext_export;
	output	[7:0]	hex5_ext_export;
	output	[9:0]	led_out_export;
	input		pll_areset_export;
	output		pll_lock_export;
	input		reset_reset_n;
	output	[12:0]	sdram_wire_addr;
	output	[1:0]	sdram_wire_ba;
	output		sdram_wire_cas_n;
	output		sdram_wire_cke;
	output		sdram_wire_cs_n;
	inout	[15:0]	sdram_wire_dq;
	output	[1:0]	sdram_wire_dqm;
	output		sdram_wire_ras_n;
	output		sdram_wire_we_n;
	input	[9:0]	switches_out_export;
	output		vga_output_CLK;
	output		vga_output_HS;
	output		vga_output_VS;
	output		vga_output_BLANK;
	output		vga_output_SYNC;
	output	[3:0]	vga_output_R;
	output	[3:0]	vga_output_G;
	output	[3:0]	vga_output_B;
endmodule
