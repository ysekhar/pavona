// Copyright zeroRISC Inc.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Common sequence boundary for the reset-safe alert/escalation agent. Derived
// sequences describe complete transaction-level operations; reset terminates
// them through the reset-safe sequencer and driver lifecycle.
class alert_esc_rst_safe_base_seq extends dv_base_seq #(
  .REQ        (alert_esc_seq_item),
  .CFG_T      (alert_esc_agent_cfg),
  .SEQUENCER_T(alert_esc_rst_safe_sequencer)
);
  `uvm_object_utils(alert_esc_rst_safe_base_seq)
  `uvm_object_new

  // These helpers submit work through sequencers only. They neither sample interface pins
  // nor interpret command completion as evidence that the peer completed its handshake.
  virtual task drive_alert_action(alert_command_e action, bit integrity_value = 0);
    req = alert_esc_seq_item::type_id::create("req");
    req.alert_command = action;
    req.integrity_value = integrity_value;
    start_item(req);
    finish_item(req);
    get_response(rsp);
  endtask : drive_alert_action

  virtual task wait_protocol_clks(int unsigned cycles);
    delay_seq delay;
    if (cycles == 0) return;
    `DV_CHECK_FATAL(p_sequencer.protocol_delay_sequencer_h != null,
                    "Alert sequence needs the endpoint-clock delay sequencer")
    delay = delay_seq::type_id::create("delay");
    delay.delay_time_steps = cycles;
    delay.start(p_sequencer.protocol_delay_sequencer_h, this);
  endtask : wait_protocol_clks
endclass : alert_esc_rst_safe_base_seq
