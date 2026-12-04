// SPDX-License-Identifier: Apache-2.0
`default_nettype none

module dot_core (
    input  wire         clk, rst_n,
    input  wire         issue, clear_acc, snapshot,
    input  wire [7:0]   block_exp,
    input  wire [207:0] entries,
    output wire [23:0]  result0, result1,
    output reg  [7:0]   result_exp
);
    wire [63:0] weights, codes0, codes1;
    wire [95:0] triples;
    wire [15:0] signs;
    genvar k;
    generate
        for (k = 0; k < 16; k = k + 1) begin : unpack
            wire [12:0] entry = entries[13*k +: 13];
            wire [3:0] w = entry[4] ? {entry[2:0], 1'b0} : {1'b0, entry[2:0]};
            assign weights[4*k +: 4] = w;
            assign triples[6*k +: 6] = {1'b0, w, 1'b0} + {2'b0, w};
            assign signs[k] = entry[3];
            assign codes0[4*k +: 4] = entry[8:5];
            assign codes1[4*k +: 4] = entry[12:9];
        end
    endgenerate

    reg valid1, clear1, save1, valid2, clear2, save2;
    reg [7:0] exp1, work_exp, exp2;
    reg shift_work2, discard2;
    reg [3:0] distance2;

    wire signed [8:0] difference = $signed({exp1[7], exp1}) -
                                   $signed({work_exp[7], work_exp});
    wire [8:0] distance = difference[8] ? -difference : difference;
    wire use_new_exp = clear1 || difference > 9'sd0;
    wire [7:0] next_exp = use_new_exp ? exp1 : work_exp;

    always @(posedge clk) begin
        exp1 <= block_exp;
        if (!rst_n) begin
            valid1 <= 0;
            clear1 <= 0;
            save1 <= 0;
            valid2 <= 0;
            clear2 <= 0;
            save2 <= 0;
            exp2 <= 0;
            work_exp <= 0;
            result_exp <= 0;
            shift_work2 <= 0;
            distance2 <= 0;
            discard2 <= 0;
        end else begin
            valid1 <= issue;
            clear1 <= clear_acc;
            save1 <= snapshot;
            valid2 <= valid1;
            clear2 <= clear1;
            save2 <= save1;
            exp2 <= next_exp;
            shift_work2 <= use_new_exp;
            distance2 <= distance >= 9'd15 ? 4'd15 : distance[3:0];
            discard2 <= distance >= 9'd20;
            if (valid1) work_exp <= next_exp;
            if (valid2 && save2) result_exp <= exp2;
        end
    end

    genvar lane;
    generate
        for (lane = 0; lane < 2; lane = lane + 1) begin : lanes
            wire [63:0] codes = lane == 0 ? codes0 : codes1;
            wire signed [11:0] total;
            dot_sum16 u_sum (.weights(weights), .triples(triples), .signs(signs),
                             .codes(codes), .sum(total));
            reg signed [11:0] sample;
            reg signed [23:0] work;
            reg [23:0] saved;
            wire signed [23:0] term = {{8{sample[11]}}, sample, 4'b0000};
            wire signed [23:0] small_term = shift_work2 ? work : term;
            wire signed [23:0] large_term = shift_work2 ? term : work;
            wire signed [23:0] aligned = discard2 ? 24'sd0 : small_term >>> distance2;
            wire signed [23:0] next_work = clear2 ? term : large_term + aligned;

            always @(posedge clk) begin
                if (!rst_n) begin
                    sample <= 0;
                    work <= 0;
                    saved <= 0;
                end else begin
                    sample <= total;
                    if (valid2) begin
                        work <= next_work;
                        if (save2) saved <= next_work;
                    end
                end
            end
            if (lane == 0) begin : first_output
                assign result0 = saved;
            end else begin : second_output
                assign result1 = saved;
            end
        end
    endgenerate
endmodule

module dot_sum16 (
    input  wire [63:0] weights, codes,
    input  wire [95:0] triples,
    input  wire [15:0] signs,
    output wire signed [11:0] sum
);
    wire signed [7:0] terms [0:15];
    wire [15:0] neg;
    wire signed [8:0] pairs [0:7];
    wire signed [9:0] quads [0:3];
    wire signed [10:0] octets [0:1];
    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : decode
            wire [3:0] code = codes[4*i +: 4];
            wire [3:0] w = weights[4*i +: 4];
            wire [5:0] triple = triples[6*i +: 6];
            reg [6:0] magnitude;
            always @* begin
                case (code[2:0])
                    3'd0: magnitude = {3'b0, w};
                    3'd1: magnitude = {2'b0, w, 1'b0};
                    3'd2: magnitude = {1'b0, w, 2'b0};
                    3'd3: magnitude = {w, 3'b0};
                    3'd4: magnitude = {1'b0, triple};
                    3'd5: magnitude = {triple, 1'b0};
                    default: magnitude = 7'd0;
                endcase
            end
            assign neg[i] = signs[i] ^ code[3];
            wire signed [7:0] inverted = {1'b0, magnitude} ^ {8{neg[i]}};
            if (i == 15) begin : last_term
                assign terms[i] = inverted + $signed({7'b0, neg[i]});
            end else begin : other_term
                assign terms[i] = inverted;
            end
        end

        // Each adder takes one pending sign correction as its carry-in.
        for (i = 0; i < 8; i = i + 1) begin : pair
            assign pairs[i] = terms[2*i] + terms[2*i+1] + $signed({8'b0, neg[2*i]});
        end
        for (i = 0; i < 4; i = i + 1) begin : quad
            assign quads[i] = pairs[2*i] + pairs[2*i+1] + $signed({9'b0, neg[4*i+1]});
        end
        for (i = 0; i < 2; i = i + 1) begin : octet
            assign octets[i] = quads[2*i] + quads[2*i+1] + $signed({10'b0, neg[8*i+3]});
        end
    endgenerate
    assign sum = octets[0] + octets[1] + $signed({11'b0, neg[7]});
endmodule

`default_nettype wire
