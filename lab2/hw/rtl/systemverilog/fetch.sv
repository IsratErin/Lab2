import riscv_lib::*;

// Fetch stage: owns the program counter and reads the instruction port of
// the scratchpad. Branches are predicted not taken, so the PC simply advances
// by 4 until the execute stage redirects it. While the pipeline is stalled
// (load-use hazard or external memory wait) the PC and the IF/ID packet
// are held.
module fetch
  #( parameter int BaseAddress = 0 )          // reset PC
   ( input  logic       clk,
     input  logic       reset,
     input  logic       run,
     input  logic       stall,                // pipeline holds (hazard or memory wait)
     input  Redirect    redirect,
     output Word        pc,                   // fetch address to the SRAM
     output FetchPacket fetched );

  Word  ProgramCounter = Word'(BaseAddress);
  logic [0:1] issue;

  // TODO (Assignment 1.3): present the program counter on the instruction
  // port of the scratchpad.                                     ---------------DONE!
  assign pc = ProgramCounter;

  // TODO (Assignment 1.3): a fetch is issued when the core runs, the
  // pipeline is not held and the execute stage is not redirecting us (the
  // current PC is then wrong).                                   ---------------DONE!
  assign issue = (run && !stall && !redirect.taken) ? {!ProgramCounter[2], 1'b1}
                                                    : {1'b0, 1'b0};

  always_ff @(posedge clk) begin
    // TODO (Assignment 1.3): on reset load BaseAddress into the program
    // counter and mark the packet invalid. Otherwise, unless the pipeline
    // stalls, emit the FetchPacket (the PC and valid = issue) and update
    // the program counter: the redirect target when a redirect arrives,
    // else + 4 when a fetch was issued.                          ---------------DONE!
    if (reset) begin
      ProgramCounter <= Word'(BaseAddress);
      fetched.valid <= {1'b0, 1'b0};
    end
    else begin 
      fetched.valid <= issue;  // mark instruction valid if a fetch was issued
      fetched.pc <= ProgramCounter & 32'hFFFFFFF8; // Propogate current PC to the reg
      ProgramCounter <= (redirect.taken)? (redirect.target) : (issue[1] ? (ProgramCounter & 32'hFFFFFFF8) + 8 : ProgramCounter );  // update PC
  end
  end 
endmodule