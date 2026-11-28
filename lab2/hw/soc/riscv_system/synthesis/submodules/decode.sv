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
module decode
#( parameter int HartId = 0 )
   ( input  logic       clk,
     input  logic       reset,

     input  logic       flush,
     input  logic       stall,       // load-use: hold IF/ID, bubble into EX
     input  logic       hold,        // memory wait: hold everything
    
     input  IssuePacket issued,
     input  Word         rf_rs1_val,
     input  Word         rf_rs2_val,
     input  logic        ex1_valid,

     output  RegNr        rf_rs1,
     output  RegNr        rf_rs2,

     output ExecPacket  decoded,
     output RegNr       id_rs1,      // registers read by this instruction
     output RegNr       id_rs2 );    // (0 = not used)

  

  // The SRAM output register (instr) cannot be held, so the instruction is
  // saved here during a stall cycle.
  
  logic held = 1'b0;
  Word  cur;                         // instruction being decoded

  // Instruction fields
  Opcode opc;
  RegNr  rd, rs1, rs2;
  Funct3 funct3;

  Word       imm_i, imm_s, imm_b, imm_u, imm_j;
 
  logic      uses_rs1, uses_rs2;
  ExecPacket ex;                     // = decoded

  // Performance counters (CSRs 0xC00/0xC80 cycle, 0xC02/0xC82 instret)
  logic [11:0] csr;
  logic [63:0] cycle_cnt   = '0;
  logic [63:0] instret_cnt = '0;
  logic [63:0] instret_cnt_new;
  Word         csr_value;
  logic [1:0]  csr_sel;              // high half, instret

  assign cur     =  issued.instr[31:0];
  assign decoded = ex;

  assign opc    = cur[6:0];
  assign rd     = cur[11:7];
  assign rs1    = cur[19:15];
  assign rs2    = cur[24:20];
  assign funct3 = cur[14:12];
  assign csr    = cur[31:20];

  assign rf_rs1    = cur[19:15];
  assign rf_rs2    = cur[24:20];



  //---------------------------- Immediates ----------------------------------
  assign imm_i = {{20{cur[31]}}, cur[31:20]};
  assign imm_u = {cur[31:12], 12'h000};
  // TODO (Assignment 1.4): the S, B and J immediates (see the instruction
  // formats in the lab text; imm_i and imm_u above show the two patterns).  -------------DONE!
  assign imm_s = {{20{cur[31]}}, cur[31:25], cur[11:7]};
  assign imm_b = {{20{cur[31]}}, cur[7],cur[30:25], cur[11:8], 1'b0};
  assign imm_j = {{12{cur[31]}}, cur[19:12], cur[20], cur[30:21], 1'b0};

  //---------------------------- Register file read --------------------------
  // TODO (Assignment 1.4): x0 must always read as zero, and a value being
  // written back in this cycle (regwrite) must be read through.            -------------DONE!
  

  //---------------------------- Counter selected by a CSR read -------------
  assign csr_sel = {csr[7], csr[1]};
  assign instret_cnt_new = instret_cnt + (ex.valid ? 1 : 0) + (ex1_valid ? 1 : 0);
  always_comb begin
    case (csr_sel)
      2'b00:   csr_value = cycle_cnt[31:0];       // cycle, time
      2'b01:   csr_value = instret_cnt_new[31:0];     // instret
      2'b10:   csr_value = cycle_cnt[63:32];      // cycleh, timeh
      default: csr_value = instret_cnt_new[63:32];    // instreth
    endcase
  end

  //---------------------------- Registers read (to the hazard unit) ---------
  // TODO (Assignment 4.1): the custom-0 instruction reads rs1 and rs2 too -------------------DONE!
  assign uses_rs1 = (opc == opJALR || opc == opBRANCH || opc == opLOAD ||
                     opc == opSTORE || opc == opIMM || opc == opREG || opc == opCUSTOM0);
  assign uses_rs2 = (opc == opBRANCH || opc == opSTORE || opc == opREG || opc == opCUSTOM0);

  assign id_rs1 = (issued.valid[0] && uses_rs1) ? rs1 : '0;
  assign id_rs2 = (issued.valid[0] && uses_rs2) ? rs2 : '0;

  //---------------------------- Register file write (from the writeback stage)
 

  //---------------------------- Decode --------------------------------------
  always_ff @(posedge clk) begin

    // Performance counters: every clock, and every instruction leaving EX
    cycle_cnt <= cycle_cnt + 1;
     if (!hold) begin
      if (ex.valid && ex1_valid) instret_cnt <= instret_cnt + 2;
      else if (ex.valid)         instret_cnt <= instret_cnt + 1;
      else if (ex1_valid)        instret_cnt <= instret_cnt + 1;   
    end


    // Keep the instruction while stalled
    held       <= (stall | hold) & ~reset;
   

    if (reset)
      ex <= NOP_Exec;
    else if (hold)
      ;                                // ID/EX register holds
    // TODO (Assignment 1.4): an invalid instruction, a flush or a stall
    // must send a bubble (NOP_Exec) into the execute stage.    -------------DONE!
    else if (!issued.valid[0] || flush || stall) begin
      ex <= NOP_Exec;
    end
    else begin
      ex        <= NOP_Exec;
      ex.valid  <= issued.valid[0];
      ex.pc     <= issued.pc;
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
          ex.op1_src <= OP1_PC;
          ex.op2_src <= OP2_FOUR;
          ex.imm     <= imm_j;
          ex.jump    <= J_JAL;
          ex.rd      <= rd;
        end

        // TODO (Assignment 1.4): decode opJALR (rd = pc + 4, pc = rs1 + imm),
        // opBRANCH (pc = pc + imm if condition), opLOAD (rd = mem[rs1 + imm]),
        // opSTORE (mem[rs1 + imm] = rs2), opIMM (rd = rs1 op imm; the ALU
        // operation is funct3, SRAI is selected by bit 30) and opREG
        // (rd = rs1 op rs2; the alternative operation is bit 30).  -------------DONE!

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
          ex.op1_src <= OP1_PC;
          ex.op2_src <= OP2_FOUR;
          ex.imm     <= imm_i;
          ex.jump    <= J_JALR;
          ex.rd      <= rd;
        end

        opBRANCH: begin
          ex.op1_src <= OP1_RS1;
          ex.op2_src <= OP2_RS2;
          ex.imm     <= imm_b;
          ex.jump    <= J_BRANCH;
        end

        opLOAD: begin
          ex.op1_src <= OP1_RS1;
          ex.op2_src <= OP2_IMM;
          ex.imm     <= imm_i;
          ex.mem_rd  <= 1'b1;
          ex.rd      <= rd;
        end

        opSTORE: begin
          ex.op1_src <= OP1_RS1;
          ex.op2_src <= OP2_IMM;
          ex.imm     <= imm_s;
          ex.mem_wr  <= 1'b1;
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
          if (funct3 == 3'b000 && cur[20]) begin      // EBREAK: stop the core
            ex.jump <= J_HALT;
            ex.imm  <= 32'd4;
          end else if (funct3 == 3'b010 && rs1 == 0 && csr[11:8] == 4'hC) begin
            ex.op1_src <= OP1_ZERO;    // rdcycle/rdinstret (csrrs rd, csr, x0):
            ex.op2_src <= OP2_IMM;     // rd = 0 + counter
            ex.imm     <= csr_value;
            ex.rd      <= rd;
          end                          // ECALL and other CSR instructions: nop
          else if (funct3 == 3'b010 && rs1 == 0 && csr[11:0] == 12'hF14) begin
            ex.op1_src <= OP1_ZERO;    // rdcycle/rdinstret (csrrs rd, csr, x0):
            ex.op2_src <= OP2_IMM;     // rd = 0 + counter
            ex.imm     <= HartId;
            ex.rd      <= rd;
          end 
        end

        opFENCE: begin
          if (funct3 == 3'b001) begin  // FENCE.I: refetch what follows, so
            ex.jump <= J_JAL;          // that stores to code are visible
            ex.imm  <= 32'd4;
          end                          // FENCE: nop
        end

        default: ;                     // unknown: nop
      endcase
    end
  end

endmodule
