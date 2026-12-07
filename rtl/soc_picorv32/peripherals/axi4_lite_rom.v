module axi4_lite_rom #(
    parameter integer DATA_WIDTH = 32,
    parameter integer ADDR_WIDTH = 32,
    parameter integer MEM_DEPTH = 4096,
    parameter INIT_FILE = "firmware.hex"
    )
(
    input         clk,
    input         rst_n,

    /* AXI4-Lite Interface (Read-Only) */

    // Channel Read Address
    input  [31:0] axi_araddr,
    input         axi_arvalid,
    output        axi_arready,
    
    // Channel Read Data
    output [31:0] axi_rdata,
    output        axi_rvalid,
    input         axi_rready    
);

    // ===============================
    // ROM memory (4 KB)
    // ===============================
    reg [DATA_WIDTH-1:0] mem [0:MEM_DEPTH-1];

    // ===============================
    // ROM initialization
    // Initialize memory from the .hex file
    // ===============================
    // initial begin
    //     $readmemh("demo_led_berkedip_xcelium_v2.hex", mem);
    // end


    integer i;
    initial begin
        // for (i=0; i<MEM_DEPTH; i=i+1) mem[i] = {DATA_WIDTH{1'b0}};
        if (INIT_FILE != "") $readmemh(INIT_FILE, mem);
    end

    

    // ===============================
    // AXI Read logic
    // ===============================

    reg [31:0] rdata_r;              // registered read data -> infer BRAM
    reg        read_en;

    always @(posedge clk) begin
        if (!rst_n) begin
            read_en <= 1'b0;
        end
        else if (axi_arvalid && axi_arready) begin
            rdata_r <= mem[axi_araddr[13:2]]; // baca SINKRON (word aligned) -> BRAM
            read_en <= 1'b1;
        end
        else if (axi_rvalid && axi_rready) begin
            read_en <= 1'b0;
        end
    end

    assign axi_arready = ~read_en;
    assign axi_rvalid  = read_en;
    assign axi_rdata   = rdata_r;

endmodule
