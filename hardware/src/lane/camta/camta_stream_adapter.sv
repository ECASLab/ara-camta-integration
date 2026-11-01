// CAMTA four-stage streaming adapter, standalone verification building block.
// NOT YET connected to Ara VALU; operand granularity is 16 bits.
// A credit is reserved on each input handshake; therefore the unstalled
// CAMTA core can always deposit an output even when downstream is blocked.
module camta_stream_adapter #(
  parameter int FIFO_DEPTH = 8, // power of two, >= 4
  parameter int PTR_W = $clog2(FIFO_DEPTH),
  parameter int CNT_W = $clog2(FIFO_DEPTH+1)
)(
  input  logic clk_i,
  input  logic rst_ni,
  input  logic in_valid_i,
  output logic in_ready_o,
  input  logic signed [15:0] in_data_i,
  output logic out_valid_o,
  input  logic out_ready_i,
  output logic signed [15:0] out_data_o,
  // 239-bit active function parameters; all instances can share these wires.
  // Layout MSB -> LSB: sym[2:0], L_left[15:0], L_right[15:0],
  // deg_r0..r2[1:0], mode_r0..r2[1:0],
  // a3,a2,a1,a0 for region 0, then region 1, then region 2.
  input logic [238:0] cfg_i,
  output logic idle_o
);
  initial begin
    assert (FIFO_DEPTH >= 4 && (FIFO_DEPTH & (FIFO_DEPTH-1)) == 0)
      else $fatal(1, "FIFO_DEPTH must be power of two and >=4");
  end
  wire [2:0] sym;
  wire signed [15:0] left_bound, right_bound;
  wire [1:0] deg0,deg1,deg2,mode0,mode1,mode2;
  wire signed [15:0] a30,a20,a10,a00,a31,a21,a11,a01,a32,a22,a12,a02;
  assign {sym,left_bound,right_bound,deg0,deg1,deg2,mode0,mode1,mode2,
          a30,a20,a10,a00,a31,a21,a11,a01,a32,a22,a12,a02} = cfg_i;

  localparam logic [CNT_W-1:0] FIFO_DEPTH_C = CNT_W'(FIFO_DEPTH);
  logic [CNT_W-1:0] reserved_q, count_q;
  logic [PTR_W-1:0] rd_q,wr_q;
  logic signed [15:0] fifo [0:FIFO_DEPTH-1];
  logic core_done, core_busy;
  wire signed [15:0] core_result;
  wire pop = out_valid_o && out_ready_i;
  wire accept = in_valid_i && in_ready_o;
  assign in_ready_o = reserved_q < FIFO_DEPTH_C || pop;
  assign out_valid_o = (count_q != 0);
  assign out_data_o = fifo[rd_q];
  assign idle_o = (reserved_q == 0) && !core_busy;

  camta_unit_core u_core (
    .clk(clk_i), .rst_n(rst_ni), .start(accept), .sym_mode(sym),
    .x_in(in_data_i), .L_left(left_bound), .L_right(right_bound),
    .deg_r0(deg0), .deg_r1(deg1), .deg_r2(deg2),
    .mode_r0(mode0), .mode_r1(mode1), .mode_r2(mode2),
    .a3_r0(a30), .a2_r0(a20), .a1_r0(a10), .a0_r0(a00),
    .a3_r1(a31), .a2_r1(a21), .a1_r1(a11), .a0_r1(a01),
    .a3_r2(a32), .a2_r2(a22), .a1_r2(a12), .a0_r2(a02),
    .busy(core_busy), .done(core_done), .y_out(core_result)
  );

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      reserved_q <= '0;
      count_q <= '0;
      rd_q <= '0;
      wr_q <= '0;
    end else begin
      if (accept && !pop) reserved_q <= reserved_q + 1'b1;
      if (!accept && pop) reserved_q <= reserved_q - 1'b1;
      if (core_done) begin
        fifo[wr_q] <= core_result;
        wr_q <= wr_q + 1'b1;
      end
      if (pop) rd_q <= rd_q + 1'b1;
      if (core_done && !pop) count_q <= count_q + 1'b1;
      if (!core_done && pop) count_q <= count_q - 1'b1;
      assert (!(core_done && count_q == FIFO_DEPTH_C && !pop))
        else $fatal(1, "CAMTA FIFO overflow");
      assert (!(pop && count_q == 0)) else $fatal(1, "CAMTA FIFO underflow");
      assert (reserved_q <= FIFO_DEPTH_C) else $fatal(1,"CAMTA credit overflow");
    end
  end
endmodule
