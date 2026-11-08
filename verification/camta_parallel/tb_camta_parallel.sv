`timescale 1ns/1ps
module tb_camta_parallel;
  logic clk=0;
  always #5 clk=~clk;
  logic rst_n=0;
  localparam int N=160;
  logic [238:0] cfg;
  logic [1:0] issue_valid, wb_gnt;
  wire [1:0] issue_ready, wb_req, done_valid, idle;
  wire [63:0] wb_data[2];
  wire [3:0] wb_id[2];
  wire [11:0] wb_addr[2];
  wire [7:0] wb_be[2];
  logic [63:0] words[2];
  logic [3:0] masks[2];
  int sent[2], received[2], cycle;
  logic [31:0] rng=32'h5da3204b;
  logic [1:0] mode;
  logic [63:0] observed[2][N];

  function automatic logic [238:0] mk_cfg(input logic [1:0] m, input logic [2:0] sym);
    return {sym,-16'sd2048,16'sd2048,
            2'd1,2'd1,2'd1, m,m,m,
            16'sd0,16'sd0,16'sd0,16'sd1234,
            16'sd0,16'sd0,16'sd0,16'sd1234,
            16'sd0,16'sd0,16'sd0,16'sd1234};
  endfunction
  function automatic logic [63:0] input_word(input int n);
    logic [63:0] w;
    for(int i=0;i<4;i++) w[16*i+:16] = 16'(n*127 + i*739 - 27000);
    return w;
  endfunction
  function automatic logic [3:0] mask_word(input int n);
    return 4'((n*13) ^ (n>>3));
  endfunction
  function automatic logic [63:0] expected_word(input int n, input logic [1:0] m);
    logic [63:0] w;
    logic [63:0] original;
    logic [3:0] mask;
    original=input_word(n);
    mask=mask_word(n);
    w=original;
    for (int k=0;k<4;k++) begin
      if (mask[k]) begin
        case (m)
          2'd3: w[16*k+:16] = original[16*k+:16];
          2'd2: w[16*k+:16] = '0;
          2'd1: w[16*k+:16] = 16'd1234;
          default: $fatal(1,"Unsupported test mode");
        endcase
      end
    end
    return w;
  endfunction
  for (genvar g=0;g<2;g++) begin : gen_dut
    camta_vfu #(.ID_W(4),.ADDR_W(12),.CAMTA_PARALLEL(g==1)) dut (
      .clk_i(clk), .rst_ni(rst_n),
      .issue_valid_i(issue_valid[g]),.issue_ready_o(issue_ready[g]),
      .issue_data_i(words[g]),.issue_mask_i(masks[g]),
      .issue_id_i(4'd3),.issue_addr_i(12'(sent[g]*8)),
      .issue_be_i(8'hff),.issue_last_i(sent[g]==N-1),.cfg_i(cfg),
      .wb_req_o(wb_req[g]),.wb_gnt_i(wb_gnt[g]),
      .wb_id_o(wb_id[g]),.wb_addr_o(wb_addr[g]),
      .wb_be_o(wb_be[g]),.wb_data_o(wb_data[g]),
      .done_id_o(),.done_valid_o(done_valid[g]),.idle_o(idle[g])
    );
  end

  // Stimulus only changes on falling edges; sampled handshakes on rising edges.
  always @(posedge clk) if (rst_n) begin
    cycle++;
    for (int g=0;g<2;g++) begin
      if (issue_valid[g] && issue_ready[g]) sent[g] <= sent[g] + 1;
      if (wb_req[g] && wb_gnt[g]) begin
        if (received[g] >= sent[g]) $fatal(1,"Unexpected result g=%0d",g);
        if (mode != 2'd0 && wb_data[g] !== expected_word(received[g],mode))
          $fatal(1,"Data mismatch impl=%0d index=%0d got=%h expected=%h",
                 g,received[g],wb_data[g],expected_word(received[g],mode));
        if (wb_addr[g] !== 12'(received[g]*8) || wb_id[g] != 4'd3 || wb_be[g] != 8'hff)
          $fatal(1,"Metadata mismatch impl=%0d index=%0d",g,received[g]);
        if (done_valid[g] !== (received[g] == N-1))
          $fatal(1,"Completion mismatch impl=%0d index=%0d",g,received[g]);
        observed[g][received[g]]=wb_data[g];
        received[g] <= received[g] + 1;
      end
    end
  end

  task automatic run_mode(input logic [1:0] m, input logic [2:0] sym);
    mode=m; cfg=mk_cfg(m,sym);
    for(int g=0;g<2;g++) begin sent[g]=0;received[g]=0;end
    for(int t=0;t<15000;t++) begin
      @(negedge clk);
      rng ^= rng<<13; rng ^= rng>>17; rng ^= rng<<5;
      for(int g=0;g<2;g++) begin
        issue_valid[g] = (sent[g]<N) && ((t%53)<46);
        words[g] = input_word(sent[g]);
        masks[g] = mask_word(sent[g]);
        wb_gnt[g] = ((t%79)>=26) && rng[g+4];
      end
      if (received[0] == N && received[1] == N && (&idle)) begin
        issue_valid='0; wb_gnt='0;
        for (int j=0;j<N;j++)
          if (observed[0][j] !== observed[1][j])
            $fatal(1,"Differential mismatch mode=%0d symmetry=%0d word=%0d serial=%h parallel=%h",
                   m,sym,j,observed[0][j],observed[1][j]);
        $display("PASS mode=%0d symmetry=%0d serial/parallel outputs=%0d",m,sym,N);
        return;
      end
    end
    $fatal(1,"Timeout mode=%0d sent=%0d/%0d recv=%0d/%0d",
           m,sent[0],sent[1],received[0],received[1]);
  endtask
  initial begin
    issue_valid='0; wb_gnt='0; cfg='0;
    words[0]='0;words[1]='0;masks[0]='0;masks[1]='0;
    sent[0]=0;sent[1]=0;received[0]=0;received[1]=0;cycle=0;mode=0;
    repeat(5) @(negedge clk);
    rst_n=1;
    run_mode(2'd3,3'd0);
    run_mode(2'd2,3'd0);
    run_mode(2'd1,3'd0);
    for (int sym=0;sym<=4;sym++) run_mode(2'd0,3'(sym));
    $display("PASS CAMTA four-way differential regression");
    $finish;
  end
endmodule
