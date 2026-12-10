`ifndef MYCPU_H
    `define MYCPU_H
    `define ES_TO_DS_BUS_WD 39
    // {load_pending, forward_valid, dest, forward_value}
    `define MS_TO_DS_BUS_WD 39

    // {delay_slot_paired, taken, target}; taken remains bit 32 for compatibility.
    `define BR_BUS_WD       34
    // {slot1_valid, slot1_inst, slot1_pc, slot0_inst, slot0_pc}
    `define FS_TO_DS_BUS_WD 130
// Branch metadata is carried across the ID/EX register:
// {branch_op[11:0], branch_target[31:0], predicted_taken,
//  delay_slot_paired, original_bus[154:0]}.
`define DS_TO_ES_BUS_WD 201
    `define ES_TO_MS_BUS_WD 141
    `define MS_TO_WS_BUS_WD 70
    `define WS_TO_RF_BUS_WD 38
`endif
