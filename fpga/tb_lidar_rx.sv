`timescale 1ns/1ps

module tb_lidar_rx;

    // Timing parameters (100 MHz clock, 460,800 baud)
    localparam int CLK_FREQ = 100_000_000;
    localparam int BAUD     = 460_800;
    localparam real BIT_PERIOD = 1_000_000_000.0 / BAUD; // ~2170.14 ns

    // UUT Signals
    logic        clk;
    logic        rst;
    logic        rx;
    logic        pt_valid;
    logic [15:0] pt_angle;
    logic [15:0] pt_dist;
    logic        pkt_ok;
    logic        pkt_bad;

    // Instantiate UUT
    lidar_rx #(.CLK_FREQ(CLK_FREQ), .BAUD(BAUD)) uut (
        .clk(clk), .rst(rst), .rx(rx),
        .pt_valid(pt_valid), .pt_angle(pt_angle), .pt_dist(pt_dist),
        .pkt_ok(pkt_ok), .pkt_bad(pkt_bad)
    );

    // 100 MHz Clock Generator
    always #5 clk = ~clk;

    // Task to send a single UART byte (8N1, LSB first)
    task send_uart_byte(input logic [7:0] data);
        integer i;
        begin
            rx = 1'b0; // Start bit
            #(BIT_PERIOD);
            for (i = 0; i < 8; i++) begin
                rx = data[i]; // Data bits
                #(BIT_PERIOD);
            end
            rx = 1'b1; // Stop bit
            #(BIT_PERIOD);
        end
    endtask

    // Task to transmit a complete 5-byte RPLidar C1 node
    task send_c1_node(
        input logic       sync,       // 1 = start of revolution
        input logic [14:0] raw_angle,  // q6 format angle
        input logic [15:0] dist_mm     // mm distance
    );
        logic [7:0] b0, b1, b2, b3, b4;
        logic [15:0] raw_dist;
        begin
            raw_dist = dist_mm << 2; // q2 format
            
            // Byte 0: [quality (6-bit) | sync (1-bit) | ~sync (1-bit)]
            b0 = {6'b011111, sync, ~sync};
            // Byte 1: angle_q6[7:0] with check bit set in LSB
            b1 = {raw_angle[6:0], 1'b1};
            // Byte 2: angle_q6[14:7]
            b2 = raw_angle[14:7];
            // Bytes 3 & 4: distance_q2 (little endian)
            b3 = raw_dist[7:0];
            b4 = raw_dist[15:8];

            send_uart_byte(b0);
            send_uart_byte(b1);
            send_uart_byte(b2);
            send_uart_byte(b3);
            send_uart_byte(b4);
        end
    endtask

    initial begin
        // Initialize
        clk = 0;
        rst = 1;
        rx  = 1;

        #100;
        rst = 0;
        #100;

        $display("--- Starting RPLidar C1 Node Parsing Test ---");

        // Node 1: Start of revolution node (sync = 1), Angle = 0°, Dist = 1500 mm
        send_c1_node(1'b1, 15'd0, 16'd1500);
        #500;

        // Node 2: Mid-scan node (sync = 0), Angle = 90° (raw_angle = 90 * 64 = 5760), Dist = 2300 mm
        send_c1_node(1'b0, 15'd5760, 16'd2300);
        #500;

        // Node 3: Corrupt byte framing test (triggers pkt_bad)
        send_uart_byte(8'h00);
        #500;

        $display("--- Test Completed ---");
        $finish;
    end

    // Monitor point valid pulses
    always @(posedge clk) begin
        if (pt_valid) begin
            $display("[TIME %0t ns] POINT VALID: Angle = %0d.%02d deg, Dist = %0d mm", 
                     $time, pt_angle/100, pt_angle%100, pt_dist);
        end
        if (pkt_ok)  $display("[TIME %0t ns] SYNC PULSE: Start of Revolution Detected", $time);
        if (pkt_bad) $display("[TIME %0t ns] ERROR: Invalid Node Framing Detected", $time);
    end

endmodule
