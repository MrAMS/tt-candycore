// SPDX-License-Identifier: Apache-2.0
`default_nettype none
module tt_um_yqj_candycore (
    input wire [7:0] ui_in, output reg [7:0] uo_out,
    input wire [7:0] uio_in, output wire [7:0] uio_out, uio_oe,
    input wire ena, clk, rst_n
);
    wire write = ena && uio_in[0];
    wire [2:0] op = uio_in[3:1];
    reg [3:0] index;
    reg [15:0] loaded;
    reg [7:0] exponent;
    reg [5:0] pending;
    reg half_full, initialized, done, error_flag;
    reg [1:0] countdown;
    wire busy = |countdown;
    wire accept = write && !busy;
    wire store = accept && op == 3 && half_full;
    wire issue = accept && op == 4 && (&loaded) && !half_full &&
                 (initialized || ui_in[0]);

    function [2:0] round_magnitude(input [2:0] magnitude, input [2:0] scale);
        reg [3:0] wide;
        begin
            wide = {1'b0, magnitude};
            case (scale)
                0, 1: round_magnitude = magnitude;
                2: begin wide = wide + 1'b1; round_magnitude = wide[3:1]; end
                3: begin wide = wide + 4'd2; round_magnitude = {1'b0, wide[3:2]}; end
                default: round_magnitude = 0;
            endcase
        end
    endfunction

    wire [207:0] entries;
    genvar k;
    generate for (k = 0; k < 16; k = k + 1) begin : slots
        reg [12:0] entry;
        always @(posedge clk) begin
            if (!rst_n) entry <= 0;
            else if (store && index == k) entry <= {ui_in[6:0], pending};
        end
        assign entries[13*k +: 13] = entry;
    end endgenerate

    always @(posedge clk) begin
        if (!rst_n) begin
            index <= 0;
            loaded <= 0;
            exponent <= 0;
            pending <= 0;
            half_full <= 0;
            initialized <= 0;
            done <= 0;
            error_flag <= 0;
            countdown <= 0;
        end else begin
            if (busy) begin
                countdown <= countdown - 1'b1;
                if (countdown == 1) done <= 1;
            end
            if (write) begin
                if (op == 5) begin
                    done <= 0;
                    error_flag <= 0;
                end else if (busy) begin
                    error_flag <= 1;
                end else case (op)
                    0: begin index <= ui_in[3:0]; half_full <= 0; end
                    1: exponent <= ui_in;
                    2: begin
                        pending <= {ui_in[7], ui_in[6:4] == 0, ui_in[3],
                                    round_magnitude(ui_in[2:0], ui_in[6:4])};
                        half_full <= 1;
                    end
                    3: if (half_full) begin
                        loaded[index] <= 1;
                        index <= index + 1'b1;
                        half_full <= 0;
                    end else error_flag <= 1;
                    4: if (issue) begin
                        countdown <= 3;
                        initialized <= 1;
                        done <= 0;
                    end else error_flag <= 1;
                    default: error_flag <= 1;
                endcase
            end
        end
    end

    wire [23:0] result0, result1;
    wire [7:0] result_exp;
    dot_core core (.clk(clk), .rst_n(rst_n), .issue(issue),
        .clear_acc(ui_in[0]), .snapshot(ui_in[1]), .block_exp(exponent),
        .entries(entries), .result0(result0), .result1(result1), .result_exp(result_exp));

    assign uio_oe = 0;
    assign uio_out = 0;
    always @* begin
        case (uio_in[7:4])
            0: uo_out = {2'b00, ena, half_full, error_flag, done, &loaded, busy};
            1: uo_out = result_exp;
            2: uo_out = result0[7:0];
            3: uo_out = result0[15:8];
            4: uo_out = result0[23:16];
            5: uo_out = result1[7:0];
            6: uo_out = result1[15:8];
            7: uo_out = result1[23:16];
            8: uo_out = 8'hcf;
            9: uo_out = 1;
            10: uo_out = 16;
            11: uo_out = loaded[7:0];
            12: uo_out = loaded[15:8];
            13: uo_out = {4'd0, index};
            default: uo_out = 0;
        endcase
    end
endmodule
`default_nettype wire
