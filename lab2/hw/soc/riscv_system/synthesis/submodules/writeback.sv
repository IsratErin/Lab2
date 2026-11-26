import riscv_lib::*;

// Writeback stage: selects between the ALU result and (extended) load data
// and hands the result to the register file in the decode stage.
//
// SRAM load data is only present on 'readdata' in the first writeback
// cycle. If the pipeline then holds (external access in the memory stage)
// the data is kept in a local register so the result stays stable.
module writeback
   ( input  logic           clk,
     input  logic           hold,
     input  WritebackPacket wb,        // slot 0: loads, ALU, everything
     input  WritebackPacket wb1,        // slot 1: ALU result only, never loads
     input  Word            readdata,
     output RegWrite   regwrite,
     output RegWrite regwrite1 );

  Word  data_q;            // readdata captured while holding
  logic holding = 1'b0;
  Word  raw;               // load data as read
  Word  shifted;           // load data aligned to bit 0
  Word  loaded;            // load data extended to 32 bits

  always_ff @(posedge clk) begin
    if (!holding)
      data_q <= readdata;
    holding <= hold;
  end

  // TODO (Assignment 1.6): the raw load data is wb.data for an external
  // load (wb.ext), the saved copy data_q while holding, else readdata.   ---------- DONE!
  assign raw = wb.ext? wb.data : holding? data_q : readdata;

  // TODO (Assignment 1.6): shift the addressed byte or halfword down to
  // bit 0 using the two low address bits still in wb.result.              ---------- DONE!
  assign shifted = raw >> (8 * wb.result[1:0]); 

  // TODO (Assignment 1.6): sign- or zero-extend according to wb.funct3
  // (lb 000, lh 001, lbu 100, lhu 101, lw 010).                           ---------- DONE!
  always_comb begin
    case (wb.funct3)
      3'b000: loaded = {{24{shifted[7]}}, shifted[7:0]};  // lb
      3'b001: loaded = {{16{shifted[15]}}, shifted[15:0]}; // lh
      3'b100: loaded = {{24{1'b0}}, shifted[7:0]};     // lbu
      3'b101: loaded = {{16{1'b0}}, shifted[15:0]};    // lhu
      3'b010: loaded = {{8{shifted[31]}}, shifted[31:0]}; // lw
      default: loaded = '0;
    endcase
  end

  always_comb begin
    // TODO (Assignment 1.6): a load writes the extended load data, every
    // other instruction its ALU result.                                     ---------- DONE!


      regwrite.rd   = wb.rd;
      regwrite.data = wb.mem_rd ? loaded : wb.result;  

    

      regwrite1.rd = wb1.rd;
      regwrite1.data = wb1.result;
 

  end

endmodule
