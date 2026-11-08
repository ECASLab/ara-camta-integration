// Four-way word-pipelined CAMTA. Same external protocol as camta_lane64_buffered.
// A launch reserves an eventual output slot; four independent non-stallable
// pipelines accept and retire each word in lockstep. Configuration must remain
// stable until idle_o, including stalled results.
module camta_lane64_parallel #(
  parameter int INPUT_DEPTH = 4,
  parameter int OUTPUT_DEPTH = 8,
  parameter int ELEMENT_FIFO_DEPTH = 8,
  localparam int IN_PW = $clog2(INPUT_DEPTH),
  localparam int IN_CW = $clog2(INPUT_DEPTH+1),
  localparam int OUT_PW = $clog2(OUTPUT_DEPTH),
  localparam int OUT_CW = $clog2(OUTPUT_DEPTH+1)
)(
  input logic clk_i, rst_ni,
  input logic word_valid_i,
  output logic word_ready_o,
  input logic [63:0] word_data_i,
  input logic [3:0] word_mask_i,
  output logic result_valid_o,
  input logic result_ready_i,
  output logic [63:0] result_data_o,
  input logic [238:0] cfg_i,
  output logic idle_o
);
  initial begin
    assert (INPUT_DEPTH >= 2 && (INPUT_DEPTH & (INPUT_DEPTH-1)) == 0)
      else $fatal(1, "INPUT_DEPTH must be a power of two >=2");
    assert (OUTPUT_DEPTH >= 4 && (OUTPUT_DEPTH & (OUTPUT_DEPTH-1)) == 0)
      else $fatal(1, "OUTPUT_DEPTH must be a power of two >=4");
    assert (ELEMENT_FIFO_DEPTH >= OUTPUT_DEPTH)
      else $fatal(1, "Element FIFOs must cover outstanding word credits");
  end

  logic [63:0] in_data_q [0:INPUT_DEPTH-1];
  logic [3:0] in_mask_q [0:INPUT_DEPTH-1];
  logic [IN_PW-1:0] in_wr_q, in_rd_q;
  logic [IN_CW-1:0] in_count_q;

  // Context is popped at word assembly, not at VRF retirement.
  logic [63:0] context_data_q [0:OUTPUT_DEPTH-1];
  logic [3:0] context_mask_q [0:OUTPUT_DEPTH-1];
  logic [OUT_PW-1:0] ctx_wr_q, ctx_rd_q;
  logic [OUT_CW-1:0] ctx_count_q;

  logic [63:0] out_data_q [0:OUTPUT_DEPTH-1];
  logic [OUT_PW-1:0] out_wr_q, out_rd_q;
  logic [OUT_CW-1:0] out_count_q;
  // Includes in-flight, context, and assembled-but-unretired words.
  logic [OUT_CW-1:0] outstanding_q;

  logic [3:0] element_in_ready, element_out_valid, element_idle;
  logic signed [15:0] element_out_data [0:3];
  logic accept_in, launch, assemble, pop_out;
  logic [63:0] assembled_data;
  logic credit_available;

  assign word_ready_o = (in_count_q < IN_CW'(INPUT_DEPTH));
  assign accept_in = word_valid_i && word_ready_o;
  assign result_valid_o = (out_count_q != '0);
  assign result_data_o = out_data_q[out_rd_q];
  assign pop_out = result_valid_o && result_ready_i;
  assign credit_available = (outstanding_q < OUT_CW'(OUTPUT_DEPTH)) || pop_out;
  assign launch = (in_count_q != 0) && (&element_in_ready) &&
                  credit_available && (ctx_count_q < OUT_CW'(OUTPUT_DEPTH));
  // Four result FIFOs are drained atomically to maintain word ordering.
  assign assemble = (&element_out_valid) && (ctx_count_q != 0) &&
                    ((out_count_q < OUT_CW'(OUTPUT_DEPTH)) || pop_out);
  assign idle_o = (in_count_q == 0) && (ctx_count_q == 0) &&
                  (out_count_q == 0) && (outstanding_q == 0) &&
                  (&element_idle);

  for (genvar k = 0; k < 4; k++) begin : gen_element
    camta_stream_adapter #(.FIFO_DEPTH(ELEMENT_FIFO_DEPTH)) u_stream (
      .clk_i(clk_i), .rst_ni(rst_ni),
      .in_valid_i(launch), .in_ready_o(element_in_ready[k]),
      .in_data_i(in_data_q[in_rd_q][16*k +: 16]),
      .out_valid_o(element_out_valid[k]), .out_ready_i(assemble),
      .out_data_o(element_out_data[k]),
      .cfg_i(cfg_i), .idle_o(element_idle[k])
    );
    assign assembled_data[16*k +: 16] = context_mask_q[ctx_rd_q][k] ?
      element_out_data[k] : context_data_q[ctx_rd_q][16*k +: 16];
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      in_wr_q <= '0; in_rd_q <= '0; in_count_q <= '0;
      ctx_wr_q <= '0; ctx_rd_q <= '0; ctx_count_q <= '0;
      out_wr_q <= '0; out_rd_q <= '0; out_count_q <= '0;
      outstanding_q <= '0;
    end else begin
      if (accept_in) begin
        in_data_q[in_wr_q] <= word_data_i;
        in_mask_q[in_wr_q] <= word_mask_i;
        in_wr_q <= in_wr_q + 1'b1;
      end
      if (launch) begin
        context_data_q[ctx_wr_q] <= in_data_q[in_rd_q];
        context_mask_q[ctx_wr_q] <= in_mask_q[in_rd_q];
        in_rd_q <= in_rd_q + 1'b1;
        ctx_wr_q <= ctx_wr_q + 1'b1;
      end
      if (assemble) begin
        out_data_q[out_wr_q] <= assembled_data;
        out_wr_q <= out_wr_q + 1'b1;
        ctx_rd_q <= ctx_rd_q + 1'b1;
      end
      if (pop_out) out_rd_q <= out_rd_q + 1'b1;
      case ({accept_in, launch})
        2'b10: in_count_q <= in_count_q + 1'b1;
        2'b01: in_count_q <= in_count_q - 1'b1;
        default: ;
      endcase
      case ({launch, assemble})
        2'b10: ctx_count_q <= ctx_count_q + 1'b1;
        2'b01: ctx_count_q <= ctx_count_q - 1'b1;
        default: ;
      endcase
      case ({assemble, pop_out})
        2'b10: out_count_q <= out_count_q + 1'b1;
        2'b01: out_count_q <= out_count_q - 1'b1;
        default: ;
      endcase
      case ({launch, pop_out})
        2'b10: outstanding_q <= outstanding_q + 1'b1;
        2'b01: outstanding_q <= outstanding_q - 1'b1;
        default: ;
      endcase
      assert (in_count_q <= IN_CW'(INPUT_DEPTH));
      assert (ctx_count_q <= OUT_CW'(OUTPUT_DEPTH));
      assert (out_count_q <= OUT_CW'(OUTPUT_DEPTH));
      assert (outstanding_q <= OUT_CW'(OUTPUT_DEPTH));
      assert (OUT_CW'(outstanding_q) == OUT_CW'(ctx_count_q + out_count_q))
        else $fatal(1, "CAMTA parallel outstanding-credit mismatch");
      assert (!(assemble && !( &element_out_valid)))
        else $fatal(1, "CAMTA parallel partial word");
      assert (!(pop_out && !result_valid_o));
    end
  end
endmodule
