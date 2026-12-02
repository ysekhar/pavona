// Copyright zeroRISC Inc.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Submit one physical command. To hold native escalation, send EscAssert, run a delay
// sequence, then send EscRelease. No sequence accesses the escalation interface directly.
class esc_sender_rst_safe_seq extends alert_esc_rst_safe_base_seq;
  `uvm_object_utils(esc_sender_rst_safe_seq)
  `uvm_object_new

  esc_command_e command = EscRelease;

  virtual task body();
    req = alert_esc_seq_item::type_id::create("req");
    req.esc_command = command;
    start_item(req);
    finish_item(req);
    get_response(rsp);
  endtask : body
endclass : esc_sender_rst_safe_seq
