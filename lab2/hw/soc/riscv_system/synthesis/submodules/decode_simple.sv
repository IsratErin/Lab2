import riscv_lib::*;

// Decode stage: register file, immediate generation and instruction
// decoding into an ExecPacket for the execute stage.
//
// The register file is written at the clock edge by the writeback stage and
// is read-through (a value written in this cycle is visible to the
// instruction being decoded). The registers the instruction reads are
// reported to the hazard unit, which may stall this stage for one cycle
// (a bubble goes to EX). While the memory stage waits for an external
// access the whole pipeline holds, including the ID/EX register.
//
// The stage also owns the two performance counters of the RISC-V
// unprivileged ISA, cycle and instret (64 bits each), readable with
// rdcycle, rdcycleh, rdinstret and rdinstreth. A counter read is turned
// into "rd = 0 + counter", the same path LUI uses. The value is sampled
// when the read is decoded, so the difference of two rdinstret reads is
// the number of instructions between them plus one (the first read).
module decode_simple
   ( input  logic       clk,
     input  logic       reset,

     input  logic       flush,
     input  logic       stall,       // load-use: hold IF/ID, bubble into EX
     input  logic       hold,        // memory wait: hold everything
    
     input  IssuePacket issued,
     input  Word         rf_rs1_val,
     input  Word         rf_rs2_val,
    

     output  RegNr        rf_rs1,
     output  RegNr        rf_rs2,

     output ExecPacket  decoded,
     output RegNr       id_rs1,      // registers read by this instruction
     output RegNr       id_rs2 );    // (0 = not used)

  


  
  Word  cur;                         // instruction being decoded

  // Instruction fields
  Opcode opc;
  RegNr  rd, rs1, rs2;
  Funct3 funct3;

  Word       imm_i, imm_u;
 
  logic      uses_rs1, uses_rs2;
  ExecPacket ex;                     // = decoded

             

  assign cur     =  issued.instr[63:32];
  assign decoded = ex;

  assign opc    = cur[6:0];
  assign rd     = cur[11:7];
  assign rs1    = cur[19:15];
  assign rs2    = cur[24:20];
  assign funct3 = cur[14:12];
 

  assign rf_rs1    = cur[19:15];
  assign rf_rs2    = cur[24:20];



  //---------------------------- Immediates ----------------------------------
  assign imm_i = {{20{cur[31]}}, cur[31:20]};
  assign imm_u = {cur[31:12], 12'h000};
  
  
  //---------------------------- Registers read (to the hazard unit) ---------
  // TODO (Assignment 4.1): the custom-0 instruction reads rs1 and rs2 too -------------------DONE!
  assign uses_rs1 = ( opc == opIMM || opc == opREG || opc == opCUSTOM0);
  assign uses_rs2 = ( opc == opREG || opc == opCUSTOM0);

  assign id_rs1 = (issued.valid[1] && uses_rs1) ? rs1 : '0;
  assign id_rs2 = (issued.valid[1] && uses_rs2) ? rs2 : '0;

 

  //---------------------------- Decode --------------------------------------
  always_ff @(posedge clk) begin

    if (reset)
      ex <= NOP_Exec;
    else if (hold)
      ;                                // ID/EX register holds
    // TODO (Assignment 1.4): an invalid instruction, a flush or a stall
    // must send a bubble (NOP_Exec) into the execute stage.    -------------DONE!
    else if (!issued.valid[1] || flush || stall) begin
      ex <= NOP_Exec;
    end
    else begin
      ex        <= NOP_Exec;
      ex.valid  <= issued.valid[1];
      ex.pc     <= issued.pc + 4;
      ex.rs1    <= rf_rs1_val;
      ex.rs2    <= rf_rs2_val;
      ex.funct3 <= {1'b0, funct3};
      if (uses_rs1) ex.rs1_nr <= rs1;
      if (uses_rs2) ex.rs2_nr <= rs2;

      case (opc)
        opLUI: begin                   // rd = imm
          ex.op1_src <= OP1_ZERO;
          ex.op2_src <= OP2_IMM;
          ex.imm     <= imm_u;
          ex.rd      <= rd;
        end

        opAUIPC: begin                 // rd = pc + imm
          ex.op1_src <= OP1_PC;
          ex.op2_src <= OP2_IMM;
          ex.imm     <= imm_u;
          ex.rd      <= rd;
        end

        opJAL: begin                   // rd = pc + 4, pc = pc + imm
           ex        <= NOP_Exec;
        end

        

        // TODO (Assignment 4.1): decode the custom-0 opcode (selb, R-type,
        // funct3 = 0): operands rs1 and rs2, ALU operation aluSELB, writes rd.   -----------------DONE!

        opCUSTOM0: begin
          ex.op1_src <= OP1_RS1;
          ex.op2_src <= OP2_RS2;
          ex.alu_op  <= {1'b1, funct3};  // aluOP = 1000
          ex.alu_alt <=  1'b0;
          ex.rd      <= rd;


        end
        opJALR: begin
           ex        <= NOP_Exec;
        end

        opBRANCH: begin
            ex        <= NOP_Exec;
        end

        opLOAD: begin
            ex        <= NOP_Exec;
        end

        opSTORE: begin
            ex        <= NOP_Exec;
        end

        opIMM: begin
          ex.op1_src <= OP1_RS1;
          ex.op2_src <= OP2_IMM;
          ex.imm     <= imm_i;
          ex.alu_op  <= {1'b0, funct3};
          ex.alu_alt <= (funct3 == 3'b101) ? cur[30] : 1'b0;  // SRAI is the only with alt = 1, SUBI is not a valid instruction (we just add a negative number!)
          ex.rd      <= rd;
        end

        opREG: begin
          ex.op1_src <= OP1_RS1;
          ex.op2_src <= OP2_RS2;
          ex.alu_op  <= {1'b0, funct3};
          ex.alu_alt <=  cur[30];
          ex.rd      <= rd;
        end

        opSYSTEM: begin
            ex        <= NOP_Exec;                         // ECALL and other CSR instructions: nop
        end

        opFENCE: begin
           ex        <= NOP_Exec;                      // FENCE: nop
        end

        default: ;                     // unknown: nop
      endcase
    end
  end

endmodule
