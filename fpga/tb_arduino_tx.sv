`timescale 1ns/1ps

module tb_arduino_tx;

    localparam int CLK_FREQ = 100_000_000;
    localparam int BAUD     = 115_200;
    localparam real BIT_PERIOD = 1_000_000_000.0 / BAUD; // ~8680.55 ns

    // UUT Signals
    logic        clk;
    logic        rst;
    logic        in_valid;
    logic        in_ready;
    logic [5:0]  in_sector;
    logic [15:0] in_min;
    logic [15:0] in_max;
    logic [15:0] in_avg;
    logic [15:0] in_cnt;
    logic        tx;

    // Instantiate UUT
    arduino_tx #(.CLK_FREQ(CLK_FREQ), .BAUD(BAUD)) uut (
        .clk(clk), .rst(rst),
        .in_valid(in_valid), .in_ready(in_ready),
        .in_sector(in_sector), .in_min(in_min),
        .in_max(in_max), .in_avg(in_avg), .in_cnt(in_cnt),
        .tx(tx)
    );

    // Clock
    always #5 clk = ~clk;

    // Helper task to receive 1 UART byte from 'tx' pin
    task receive_uart_byte(output logic [7:0] rx_data);
        integer i;
        begin
            @(negedge tx); // Wait for start bit
            #(BIT_PERIOD / 2.0); // Sample at middle of start bit
            
            for (i = 0; i < 8; i++) begin
                #(BIT_PERIOD);
                rx_data[i] = tx; // Sample data bit
            end
            #(BIT_PERIOD); // Stop bit
        end
    endtask

    logic [7:0] rx_frame [11];
    logic [7:0] calculated_chk;
    integer b;

    initial begin
        clk       = 0;
        rst       = 1;
        in_valid  = 0;
        in_sector = 0;
        in_min    = 0;
        in_max    = 0;
        in_avg    = 0;
        in_cnt    = 0;

        #100;
        rst = 0;
        #100;

        $display("--- Starting Telemetry Frame Transmission Test ---");

        // Send Test Record: Sector 5, Min=250mm, Max=1200mm, Avg=825mm, Cnt=18 points
        @(posedge clk);
        while (!in_ready) @(posedge clk);

        in_sector = 6'd5;
        in_min    = 16'd250;
        in_max    = 16'd1200;
        in_avg    = 16'd825;
        in_cnt    = 16'd18;
        in_valid  = 1'b1;

        @(posedge clk);
        in_valid = 1'b0;

        // Capture 11-byte frame from UART line
        for (b = 0; b < 11; b++) begin
            receive_uart_byte(rx_frame[b]);
            $display("[TX Frame] Byte %0d = 0x%02X", b, rx_frame[b]);
        end

        // Check frame integrity
        if (rx_frame[0] == 8'hAA) begin
            $display("SUCCESS: Header 0xAA received.");
        end else begin
            $display("ERROR: Invalid Header 0x%02X", rx_frame[0]);
        end

        // Verify Checksum
        calculated_chk = rx_frame[1] ^ rx_frame[2] ^ rx_frame[3] ^ 
                         rx_frame[4] ^ rx_frame[5] ^ rx_frame[6] ^ 
                         rx_frame[7] ^ rx_frame[8] ^ rx_frame[9];

        if (rx_frame[10] == calculated_chk) begin
            $display("SUCCESS: XOR Checksum verified (0x%02X).", calculated_chk);
        end else begin
            $display("ERROR: Checksum mismatch! Expected 0x%02X, got 0x%02X", 
                     calculated_chk, rx_frame[10]);
        end

        #500;
        $finish;
    end

endmodule
