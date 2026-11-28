import riscv_lib::*;

// Hazard unit: detects data hazards between the instructions in the
// pipeline and decides how to resolve them.
//
//  * Forwarding: an operand of the instruction in EX that is produced by
//    the instruction in MEM (ALU result in the EX/MEM register) or in WB
//    (ALU or load result) is taken from there instead of from the register
//    file. Newest value wins. The instruction three ahead is already being
//    written into the register file, which decode reads through.
//
//  * Load-use: the instruction in EX is a load whose result the instruction
//    in ID needs. Load data only exists in WB, so the front end is stalled
//    one cycle; after that the WB forwarding path delivers the value.
module hazard
   ( // Registers read by the instruction in decode (0 = not used)
     input  RegNr      id_rs1,
     input  RegNr      id_rs2,
     input  RegNr      id1_rs1,
     input  RegNr      id1_rs2,
     // Instructions further down the pipeline
     input  ExecPacket ex,
     input  ExecPacket ex1,

     input  MemPacket  mem,
     input  RegWrite   wb,
     input  MemPacket  mem1,
     input  RegWrite   wb1,
     // Decisions
     output logic      stall,       // hold IF/ID, bubble into EX
     output Forward_t  fwd_rs1,     // operand sources for the instruction in EX
     output Forward_t  fwd_rs2,
     
     output Forward_t  fwd1_rs1,     // operand sources for the instruction in EX
     output Forward_t  fwd1_rs2 );

  // TODO (Assignment 1.5): load-use stall. The instruction in EX is a load
  // whose destination (not x0) is read by the instruction in ID.
  assign stall = (ex.mem_rd && ((ex.rd == id_rs1 && id_rs1 != 0) || (ex.rd == id_rs2 && id_rs2 != 0))) ||
                (ex.mem_rd && ((ex.rd == id1_rs1 && id1_rs1 != 0) || (ex.rd == id1_rs2 && id1_rs2 != 0)));

  // TODO (Assignment 1.5): forwarding selects for the two operands of the
  // instruction in EX. The instruction in MEM wins over the one in WB, a
  // load in MEM is not forwarded, x0 is never forwarded.

  //slot 0
  assign fwd_rs1 = (mem1.rd == ex.rs1_nr && mem1.rd != 0) ? FWD_MEM1 
                   : (!mem.mem_rd && (mem.rd == ex.rs1_nr && mem.rd != 0)) ? FWD_MEM
                   : ((wb1.rd == ex.rs1_nr && wb1.rd != 0)) ? FWD_WB1 
                   : ((wb.rd == ex.rs1_nr && wb.rd != 0)) ? FWD_WB
                   : FWD_NONE;


  assign fwd_rs2 = (mem1.rd == ex.rs2_nr && mem1.rd != 0) ? FWD_MEM1 
                   : (!mem.mem_rd && (mem.rd == ex.rs2_nr && mem.rd != 0)) ? FWD_MEM
                   : ((wb1.rd == ex.rs2_nr && wb1.rd != 0)) ? FWD_WB1 
                   : ((wb.rd == ex.rs2_nr && wb.rd != 0)) ? FWD_WB
                   : FWD_NONE;
//slot 1
  assign fwd1_rs1 = (mem1.rd == ex1.rs1_nr && mem1.rd != 0) ? FWD_MEM1 
                   : (!mem.mem_rd && (mem.rd == ex1.rs1_nr && mem.rd != 0)) ? FWD_MEM
                   : ((wb1.rd == ex1.rs1_nr && wb1.rd != 0)) ? FWD_WB1
                   : ((wb.rd == ex1.rs1_nr && wb.rd != 0)) ? FWD_WB
                   : FWD_NONE;

  assign fwd1_rs2 = (mem1.rd == ex1.rs2_nr && mem1.rd != 0) ? FWD_MEM1 
                   : (!mem.mem_rd && (mem.rd == ex1.rs2_nr && mem.rd != 0)) ? FWD_MEM
                   : ((wb1.rd == ex1.rs2_nr && wb1.rd != 0)) ? FWD_WB1
                   : ((wb.rd == ex1.rs2_nr && wb.rd != 0)) ? FWD_WB
                   : FWD_NONE;
endmodule