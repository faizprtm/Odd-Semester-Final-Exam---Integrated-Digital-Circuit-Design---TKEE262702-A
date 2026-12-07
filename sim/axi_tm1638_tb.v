`timescale 1ns/1ps

module axi_tm1638_tb;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    always #5 clk = ~clk;

    reg [31:0] awaddr = 32'b0;
    reg awvalid = 1'b0;
    wire awready;
    reg [31:0] wdata = 32'b0;
    reg [3:0] wstrb = 4'b0;
    reg wvalid = 1'b0;
    wire wready;
    wire [1:0] bresp;
    wire bvalid;
    reg bready = 1'b0;
    reg [31:0] araddr = 32'b0;
    reg arvalid = 1'b0;
    wire arready;
    wire [31:0] rdata;
    wire [1:0] rresp;
    wire rvalid;
    reg rready = 1'b0;
    wire tm_stb;
    wire tm_clk;
    tri1 tm_dio;

    axi_tm1638 #(.CLK_DIV(2)) dut (
        .clk(clk), .rst_n(rst_n),
        .axi_awaddr(awaddr), .axi_awvalid(awvalid), .axi_awready(awready),
        .axi_wdata(wdata), .axi_wstrb(wstrb), .axi_wvalid(wvalid),
        .axi_wready(wready), .axi_bresp(bresp), .axi_bvalid(bvalid),
        .axi_bready(bready), .axi_araddr(araddr), .axi_arvalid(arvalid),
        .axi_arready(arready), .axi_rdata(rdata), .axi_rresp(rresp),
        .axi_rvalid(rvalid), .axi_rready(rready), .tm_stb(tm_stb),
        .tm_clk(tm_clk), .tm_dio(tm_dio)
    );

    integer bit_count = 0;
    integer byte_count = 0;
    integer frame_count = 0;
    reg [7:0] rx_byte = 8'b0;
    reg [7:0] wanted_byte;
    reg [7:0] led_expected = 8'h00;
    reg frame0_done = 1'b0;
    reg frame1_done = 1'b0;
    reg waiting_next_frame = 1'b0;

    function [7:0] expected_byte(input integer index);
        integer digit;
        begin
            case (index)
                0: expected_byte = 8'h40;
                1: expected_byte = 8'hC0;
                18: expected_byte = 8'h8F;
                19: expected_byte = 8'h42;
                default: begin
                    digit = (index - 2) / 2;
                    if (((index - 2) % 2) != 0)
                        expected_byte = led_expected[digit] ? 8'h01 : 8'h00;
                    else begin
                        case (digit)
                            0: expected_byte = 8'h40; // left minus sign
                            1: expected_byte = 8'h6D; // 5
                            2: expected_byte = 8'h3F; // 0
                            3: expected_byte = 8'h3F; // 0
                            4: expected_byte = 8'h4F; // 3
                            5: expected_byte = 8'h6D; // 5
                            6: expected_byte = 8'h6D; // 5
                            default: expected_byte = 8'h40; // right minus sign
                        endcase
                    end
                end
            endcase
        end
    endfunction

    always @(posedge tm_stb) begin
        if (rst_n)
            waiting_next_frame = 1'b0;
    end

    always @(posedge tm_clk) begin
        if (rst_n && !tm_stb && !waiting_next_frame && byte_count < 20) begin
            rx_byte[bit_count] = tm_dio;
            bit_count = bit_count + 1;
            if (bit_count == 8) begin
                wanted_byte = expected_byte(byte_count);
                if (rx_byte !== wanted_byte)
                    $fatal(1, "TM1638 byte %0d: got %02x, expected %02x",
                           byte_count, rx_byte, wanted_byte);
                byte_count = byte_count + 1;
                bit_count = 0;
                rx_byte = 8'b0;
                if (byte_count == 20) begin
                    byte_count = 0;
                    waiting_next_frame = 1'b1;
                    frame_count = frame_count + 1;
                    if (frame_count == 1)
                        frame0_done = 1'b1;
                    else if (frame_count == 2)
                        frame1_done = 1'b1;
                    else if (frame_count == 3) begin
                        $display("PASS: display is -500355- and all module LEDs blink on/off");
                        $finish;
                    end
                end
            end
        end
    end

    initial begin
        repeat (3) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        // Set DISPLAY to packed digits -500355- over AXI4-Lite.
        write_reg(32'h00000000, 32'hA500355A);
        wait (frame0_done);

        // All module LEDs on, then off. Check the serial data in each
        // subsequent display refresh frame.
        led_expected = 8'hFF;
        write_reg(32'h00000004, 32'h000000FF);
        wait (frame1_done);
        led_expected = 8'h00;
        write_reg(32'h00000004, 32'h00000000);
    end

    task write_reg;
        input [31:0] addr;
        input [31:0] data;
        begin
        @(negedge clk);
        awaddr = addr;
        awvalid = 1'b1;
        wdata = data;
        wstrb = 4'hF;
        wvalid = 1'b1;
        do @(posedge clk); while (!(awready && wready));
        @(negedge clk);
        awvalid = 1'b0;
        wvalid = 1'b0;
        wait (bvalid);
        @(negedge clk);
        bready = 1'b1;
        @(negedge clk);
        bready = 1'b0;
        end
    endtask

    initial begin
        #50000;
        $fatal(1, "Timed out waiting for the TM1638 display refresh");
    end
endmodule
