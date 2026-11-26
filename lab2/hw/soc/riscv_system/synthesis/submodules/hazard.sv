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
     input  RegNr      id_rs1,      // slot 0
     input  RegNr      id_rs2,
     input  RegNr      id1_rs1,     // slot 1
     input  RegNr      id1_rs2,
     // Instructions further down the pipeline
     input  ExecPacket ex,
     input  ExecPacket ex1,  // slot 1: ALU result only, never loads

     input  MemPacket  mem,
     input  MemPacket  mem1,  // slot 1: ALU result only, never loads

     input  RegWrite   wb,
     input  RegWrite   wb1,   // slot 1: ALU result only
     // Decisions
     output logic      stall,       // hold IF/ID, bubble into EX
     output Forward_t  fwd_rs1,     // operand sources for the instruction in EX
     output Forward_t  fwd_rs2, 

     output Forward_t  fwd1_rs1,     // operand sources for the instruction in EX);
     output Forward_t  fwd1_rs2
   );

  // TODO (Assignment 1.5): load-use stall. The instruction in EX is a load
  // whose destination (not x0) is read by the instruction in ID.
  assign stall = ex.mem_rd && ex.rd != 0 && (   ex.rd == id_rs1  || ex.rd == id_rs2 || ex.rd == id1_rs1 || ex.rd == id1_rs2);

  // TODO (Assignment 1.5): forwarding selects for the two operands of the
  // instruction in EX. The instruction in MEM wins over the one in WB, a
  // load in MEM is not forwarded, x0 is never forwarded.
  assign fwd_rs1 =
      (ex.rs1_nr == 0)                                                   ? FWD_NONE :
      (!mem1.mem_rd && mem1.rd == ex.rs1_nr)                              ? FWD_MEM1 :
      (!mem.mem_rd && mem.rd == ex.rs1_nr)              ? FWD_MEM  :
      (wb1.rd == ex.rs1_nr)                                              ? FWD_WB1  :
      (wb.rd == ex.rs1_nr)                                              ? FWD_WB   :
                                                                            FWD_NONE;

  // Slot 0, operand rs2
  assign fwd_rs2 =
      (ex.rs2_nr == 0)                                                   ? FWD_NONE :
      (!mem1.mem_rd && mem1.rd == ex.rs2_nr)                              ? FWD_MEM1 : 
      (!mem.mem_rd && mem.rd == ex.rs2_nr)              ? FWD_MEM  :
      (wb1.rd == ex.rs2_nr)                                              ? FWD_WB1  :
      (wb.rd == ex.rs2_nr)                                              ? FWD_WB   :
                                                                            FWD_NONE;

  // Slot 1, operand rs1
  assign fwd1_rs1 =
      (ex1.rs1_nr == 0)                                                   ? FWD_NONE :
      (!mem1.mem_rd && mem1.rd == ex1.rs1_nr)                              ? FWD_MEM1 :
      (!mem.mem_rd && mem.rd == ex1.rs1_nr)              ? FWD_MEM  :
      (wb1.rd == ex1.rs1_nr)                                              ? FWD_WB1  :
      (wb.rd == ex1.rs1_nr)                                              ? FWD_WB   :
                                                                            FWD_NONE;

  // Slot 1, operand rs2
  assign fwd1_rs2 =
      (ex1.rs2_nr == 0)                                                   ? FWD_NONE :
      (!mem1.mem_rd && mem1.rd == ex1.rs2_nr)                              ? FWD_MEM1 :
      (!mem.mem_rd && mem.rd == ex1.rs2_nr)              ? FWD_MEM  :
      (wb1.rd == ex1.rs2_nr)                                              ? FWD_WB1  :
      (wb.rd == ex1.rs2_nr)                                              ? FWD_WB   :
                                                                            FWD_NONE;

endmodule
