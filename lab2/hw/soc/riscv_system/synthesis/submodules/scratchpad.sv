import riscv_lib::*;

// Dual-port SRAM of MemBytes bytes plus the core status register.
//
// Port A is read-only and belongs to the fetch stage: an instruction every
// cycle, never stalled. Port B is shared by the memory stage and the
// Avalon-MM slave (host): the memory stage can never be stalled, so it has
// priority and the host is held off with waitrequest.
//
// Avalon word address map (relative to the base address of the core):
//   0 .. MemWords-1 : SRAM (read latency 1)
//   MemWords        : status register
//                       write: bit 0 = run, bit 1 = reset the core
//                       read:  bit 0 = run
module scratchpad
  #( parameter int MemBytes = 8192 )
   ( input  logic                          clk,
     input  logic                          reset,
     // Port A: instruction fetch (read only)
     input  Word                           i_addr,
     output InstrPair                           instr,        // one cycle after i_addr
     // Port B: data port from the memory stage (priority over the host)
     input  logic                          d_req,
     input  logic                          d_we,
     input  Word                           d_addr,
     input  Word                           d_wdata,
     input  logic [3:0]                    d_be,
     // Port B read data, one cycle after the request (memory stage / host)
     output Word                           readdata,
     // Core control (status register)
     output logic                          run,
     output logic                          soft_reset,
     input  logic                          halt,
     // Avalon-MM slave (read latency 1)
     input  logic [$clog2(MemBytes/4):0]   avs_address,
     input  logic                          avs_read,
     input  logic                          avs_write,
     input  logic [31:0]                   avs_writedata,
     input  logic [3:0]                    avs_byteenable,
     output logic [31:0]                   avs_readdata,
     output logic                          avs_waitrequest );

  localparam int MemWords    = MemBytes/4; 
  localparam int WordBits    = $clog2(MemWords);   // 11word address bits, number of bits needed to pick one word
  localparam int AvsAddrBits = WordBits+1;         // + status register select, host address bits: word bits + 1 bit to select the status register

  localparam int BankMemWords = MemBytes/8;
  localparam int BankWordBits    = $clog2(BankMemWords); // 10
  logic          bank;
  
  logic [9:0]    row;

  logic [31:0] q_i;            // port A read data, one cycle later
  logic [31:0] q_j;
  logic [31:0] q;              // port B read data, one cycle later
  logic [31:0] q_b0, q_b1;     // port B read data per bank

  // Selected port
  logic [BankWordBits-1:0] addr;   // word address
  
  logic                we;
  logic [3:0]          be;
  Word                 wdata;

  // Avalon decode
  logic avs_ram;               // SRAM access requested
  logic avs_status;            // status register selected

  // Status register
  logic        run_reg = 1'b0;
  logic [31:0] status_q;
  logic        status_sel;     // last Avalon read was the status register

  assign avs_status = avs_address[AvsAddrBits-1];
  assign avs_ram    = (avs_read | avs_write) & ~avs_status;

  //---------------------------- Port B arbitration --------------------------
  assign avs_waitrequest = avs_ram & d_req;

  // Only the low address bits index the SRAM (it repeats through the
  // address space), both for the core and for the host.
  
  assign addr  = d_req ? d_addr[BankWordBits+2:3] : avs_address[BankWordBits:1];
  assign we    = d_req ? d_we    : (avs_write & avs_ram);
  assign be    = d_req ? d_be    : avs_byteenable;
  assign wdata = d_req ? d_wdata : avs_writedata;
  assign row   = i_addr[BankWordBits+2:3];
  assign bank  =  d_req ? d_addr[2] : avs_address[0];


  //---------------------------- RAM -----------------------------------------
  // One true dual-port RAM per byte lane: port B reads and writes, port A
  // only reads. A fetch of a word being written in the same cycle returns
  // old data; the FENCE.I flush makes sure code never relies on that
  
    logic bank_q;
  always_ff @(posedge clk) bank_q <= bank;

  logic we0, we1;
  assign we0 = we & ~bank;
  assign we1 = we &  bank;

  genvar i;
  generate
    for (i = 0; i < 4; i = i + 1) begin : LANES
      logic [7:0] lane0 [0:BankMemWords-1] = '{default : '0};
      logic [7:0] lane1 [0:BankMemWords-1] = '{default : '0};

      // Port B: write + registered read, bank 0
      always @(posedge clk) begin : PORT_B0
        if (we0 && be[i]) lane0[addr] <= wdata[8*i +: 8];
        q_b0[8*i +: 8] <= lane0[addr];
      end
      // Port B: write + registered read, bank 1
      always @(posedge clk) begin : PORT_B1
        if (we1 && be[i]) lane1[addr] <= wdata[8*i +: 8];
        q_b1[8*i +: 8] <= lane1[addr];
      end
      // Port A: read only
      always @(posedge clk) begin : PORT_A0
        q_i[8*i +: 8] <= lane0[row];
      end
      always @(posedge clk) begin : PORT_A1
        q_j[8*i +: 8] <= lane1[row];
      end
    end
  endgenerate

  assign q        = bank_q ? q_b1 : q_b0;   // mux after the RAM registers (otherwise the synthesis tool fails to treat it as a RAM block)
  assign instr    = {q_j, q_i};
  assign readdata = q;

  //---------------------------- Status register -----------------------------
  always_ff @(posedge clk) begin
    soft_reset <= 1'b0;
    if (reset)
      run_reg <= 1'b0;
    else begin
      if (avs_write && avs_status) begin
        run_reg    <= avs_writedata[0];
        soft_reset <= avs_writedata[1];
      end
      if (halt)
        run_reg <= 1'b0;
    end

    // Registered status read (same latency as the SRAM)
    status_q   <= {31'b0, run_reg};
    status_sel <= avs_read & avs_status;
  end

  assign run = run_reg;

  assign avs_readdata = status_sel ? status_q : q;

endmodule