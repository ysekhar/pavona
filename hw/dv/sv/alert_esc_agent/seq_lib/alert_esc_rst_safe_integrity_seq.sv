// Copyright zeroRISC Inc.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// One explicit differential-integrity operation. The sequence describes the
// transaction; only the selected alert or escalation driver manipulates pins.
class alert_esc_rst_safe_integrity_seq extends alert_esc_rst_safe_base_seq;
  `uvm_object_utils(alert_esc_rst_safe_integrity_seq)
  `uvm_object_new

  bit          integrity_value;
  int unsigned integrity_cycles = 1;
  int unsigned response_delay;

  virtual task body();
    `DV_CHECK_GT_FATAL(integrity_cycles, 0,
                       "An integrity operation must occupy at least one interface cycle")

    if (cfg.is_alert) begin
      wait_protocol_clks(response_delay);
      drive_alert_action(AlertIntegrity, .integrity_value(integrity_value));
      wait_protocol_clks(integrity_cycles);
      drive_alert_action(AlertRelease);
      wait_protocol_clks(cfg.is_async ? 3 : 1);
      return;
    end

    req = alert_esc_seq_item::type_id::create("req");
    start_item(req);
    req.s_alert_send = cfg.is_alert;
    req.s_alert_ping_rsp = 1'b0;
    req.r_alert_rsp = 1'b0;
    req.r_alert_ping_send = 1'b0;
    req.r_esc_rsp = !cfg.is_alert;
    req.int_err = cfg.is_alert;
    req.standalone_int_err = !cfg.is_alert;
    req.ping_timeout = 1'b0;
    req.int_err_cyc = integrity_cycles;
    req.integrity_value = integrity_value;
    req.response_delay = response_delay;
    finish_item(req);
    get_response(rsp);
  endtask : body
endclass : alert_esc_rst_safe_integrity_seq
