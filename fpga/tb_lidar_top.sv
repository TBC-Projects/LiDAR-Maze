`timescale 1ns/1ps

module tb_lidar_top;

    localparam int CLK_FREQ   = 100_000_000;
    localparam int LIDAR_BAUD = 460_800;
    localparam int ARD_BAUD   = 115_200;
    localparam real LIDAR_BIT_PERIOD = 1_000_000_000.0 / LIDAR_BAUD;

    // Top-Level Signals
    logic clk;
    logic rst;
    logic lidar_rx_pin;
    logic arduino_tx_pin;
    logic pkt_ok;
    logic pkt_bad;
    logic overflow;

    // Instantiate Top Module
    lidar_top #(
        .CLK_FREQ(CLK_FREQ),
        .LIDAR_BAUD(LIDAR_BAUD),
        .ARD_BAUD(ARD_BAUD)
    ) uut (
        .clk(clk),
        .rst(rst),
        .lidar_rx_pin(lidar_rx_pin),
        .arduino_tx_pin(arduino_tx_pin),
        .pkt_ok(pkt_ok),
        .pkt_bad(pkt_bad),
        .overflow(overflow)
    );

    // 100 MHz Clock Generator
    always #5 clk = ~clk;

    // Send single UART byte to LiDAR pin
    task send_lidar_byte(input logic [7:0] data);
        integer i;
        begin
            lidar_rx_pin = 1'b0;
            #(LIDAR_BIT_PERIOD);
            for (i = 0; i < 8; i++) begin
                lidar_rx_pin = data[i];
                #(LIDAR_BIT_PERIOD);
            end
            lidar_rx_pin = 1'b1;
            #(LIDAR_BIT_PERIOD);
        end
    endtask

    // Send RPLidar C1 node
    task send_c1_node(input logic sync, input logic [14:0] raw_angle, input logic [15:0] dist_mm);
        logic [15:0] raw_dist;
        begin
            raw_dist = dist_mm << 2;
            send_lidar_byte({6'b011111, sync, ~sync});
            send_lidar_byte({raw_angle[6:0], 1'b1});
            send_lidar_byte(raw_angle[14:7]);
            send_lidar_byte(raw_dist[7:0]);
            send_lidar_byte(raw_dist[15:8]);
        end
    endtask

    integer s;

    initial begin
        clk          = 0;
        rst          = 1;
        lidar_rx_pin = 1;

        #200;
        rst = 0;
        #200;

        $display("--- Starting Top-Level Integration Test ---");

        // --- REVOLUTION 1 (Partial scan, discarded by sector_stats) ---
        send_c1_node(1'b1, 15'd0, 16'd1000); // Angle 0°, start wrap
        send_c1_node(1'b0, 15'd5760, 16'd1200); // Angle 90°

        // --- REVOLUTION 2 (Full valid scan, snapshots to FIFO 2) ---
        // Revolution 2 Start
        send_c1_node(1'b1, 15'd0, 16'd1500); // Wrap trigger (>180° drop from previous)

        // Populate Sector 0 (0°..10°) with points
        send_c1_node(1'b0, 15'd128, 16'd500);  // 2°
        send_c1_node(1'b0, 15'd320, 16'd1500); // 5°

        // Populate Sector 18 (180°..190°)
        send_c1_node(1'b0, 15'd11520, 16'd800); // 180°

        // --- REVOLUTION 3 (Triggers computation & serial streaming of Rev 2) ---
        send_c1_node(1'b1, 15'd0, 16'd1000); // Wrap trigger

        #2_000_000; // Allow serial divider & arduino_tx time to stream frames out

        $display("--- Integration Test Finished ---");
        $finish;
    end

    // Monitor Status Flags
    always @(posedge clk) begin
        if (overflow) $display("[TIME %0t ns] WARNING: FIFO 1 Buffer Overflow!", $time);
        if (pkt_bad)  $display("[TIME %0t ns] ERROR: Corrupt LiDAR Node Stream Received!", $time);
    end

endmodule
