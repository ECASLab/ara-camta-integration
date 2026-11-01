// Stage 2.1: buffered 64-bit word interface around the verified single-word adapter.
// Each accepted word comprises four Q5.11 elements. Input and output FIFOs are
// separate; one CAMTA executes a word at a time. This improves decoupling and
// allows multiple outstanding words, NOT peak CAMTA computation throughput.
// cfg_i MUST remain stable while !idle_o; use the shared bank's global idle
// indication to commit new configurations. No per-word configuration copies.
module camta_lane64_buffered #(
  parameter int WORD_DEPTH = 4,
  parameter int ELEMENT_FIFO_DEPTH = 8,
  parameter int PTR_W = $clog2(WORD_DEPTH),
  parameter int CNT_W = $clog2(WORD_DEPTH+1)
)(
  input  logic clk_i,
  input  logic rst_ni,
  input  logic word_valid_i,
  output logic word_ready_o,
  input  logic [63:0] word_data_i,
  input  logic [3:0] word_mask_i,
  output logic result_valid_o,
  input  logic result_ready_i,
  output logic [63:0] result_data_o,
  input  logic [238:0] cfg_i,
  output logic idle_o
);
  initial begin
    assert (WORD_DEPTH >= 2 && ((WORD_DEPTH & (WORD_DEPTH-1)) == 0))
      else $fatal(1, "WORD_DEPTH must be power of two, >= 2");
  end
  localparam logic [CNT_W-1:0] DEPTH_C = CNT_W'(WORD_DEPTH);
  logic [63:0] input_data_q [0:WORD_DEPTH-1];
  logic [3:0] input_mask_q [0:WORD_DEPTH-1];
  logic [63:0] output_data_q [0:WORD_DEPTH-1];
  logic [PTR_W-1:0] in_rd_q, in_wr_q, out_rd_q, out_wr_q;
  logic [CNT_W-1:0] in_count_q, out_count_q;
  logic processing_q;
  logic core_word_valid, core_word_ready, core_result_valid;
  logic core_result_ready, core_idle;
  logic [63:0] core_result;
  logic accept_in, launch, finish, pop_out;

  assign result_valid_o = (out_count_q != '0);
  assign result_data_o = output_data_q[out_rd_q];
  assign pop_out = result_valid_o && result_ready_i;
  assign word_ready_o = (in_count_q < DEPTH_C);
  assign accept_in = word_valid_i && word_ready_o;

  // Reserve a result slot before starting a word. An active word can always
  // reach the output FIFO even if downstream deasserts result_ready_i.
  assign core_word_valid = !processing_q && (in_count_q != '0)
                            && (out_count_q < DEPTH_C);
  assign launch = core_word_valid && core_word_ready;
  assign core_result_ready = (out_count_q < DEPTH_C) || pop_out;
  assign finish = core_result_valid && core_result_ready;
  assign idle_o = (in_count_q == '0) && (out_count_q == '0)
                  && !processing_q && core_idle;

  camta_lane64_adapter #(.FIFO_DEPTH(ELEMENT_FIFO_DEPTH)) u_lane (
    .clk_i(clk_i), .rst_ni(rst_ni),
    .word_valid_i(core_word_valid), .word_ready_o(core_word_ready),
    .word_data_i(input_data_q[in_rd_q]),
    .word_mask_i(input_mask_q[in_rd_q]),
    .result_valid_o(core_result_valid), .result_ready_i(core_result_ready),
    .result_data_o(core_result), .cfg_i(cfg_i), .idle_o(core_idle)
  );

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      in_rd_q <= '0;
      in_wr_q <= '0;
      out_rd_q <= '0;
      out_wr_q <= '0;
      in_count_q <= '0;
      out_count_q <= '0;
      processing_q <= 1'b0;
    end else begin
      if (accept_in) begin
        input_data_q[in_wr_q] <= word_data_i;
        input_mask_q[in_wr_q] <= word_mask_i;
        in_wr_q <= in_wr_q + 1'b1;
      end
      if (launch) begin
        in_rd_q <= in_rd_q + 1'b1;
        processing_q <= 1'b1;
      end
      if (accept_in && !launch) in_count_q <= in_count_q + 1'b1;
      if (!accept_in && launch) in_count_q <= in_count_q - 1'b1;

      if (finish) begin
        output_data_q[out_wr_q] <= core_result;
        out_wr_q <= out_wr_q + 1'b1;
        processing_q <= 1'b0;
      end
      if (pop_out) out_rd_q <= out_rd_q + 1'b1;
      if (finish && !pop_out) out_count_q <= out_count_q + 1'b1;
      if (!finish && pop_out) out_count_q <= out_count_q - 1'b1;

      assert (in_count_q <= DEPTH_C && out_count_q <= DEPTH_C)
        else $fatal(1, "CAMTA word FIFO count violation");
      assert (!(finish && !processing_q))
        else $fatal(1, "CAMTA result without active word");
      assert (!(launch && processing_q))
        else $fatal(1, "CAMTA launched multiple active words");
      assert (!(finish && out_count_q == DEPTH_C && !pop_out))
        else $fatal(1, "CAMTA output word FIFO overflow");
    end
  end
endmodule
