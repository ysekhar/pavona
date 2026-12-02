// Copyright zeroRISC Inc.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Response-only entry point. Alert responses use the same sender protocol flow as native
// stimulus. Escalation responses retain their request-relative command and delay policy.
// Do not start this beside a native alert sender on the same sequencer.
class alert_esc_rst_safe_response_seq extends alert_esc_rst_safe_alert_seq;
  `uvm_object_utils(alert_esc_rst_safe_response_seq)
  `uvm_object_new

  virtual task body();
    if (cfg.is_alert) begin
      run_sender(0, 1);
      return;
    end
    started = 1;
    forever begin
      alert_esc_seq_item observation;
      p_sequencer.req_analysis_fifo.get(observation);
      if (observation.observation_kind != AlertEscObsEscInterfaceRequest) continue;

      // Copy the request metadata into a separate command. The monitor item remains
      // immutable for every other subscriber, including the scoreboard.
      req = alert_esc_seq_item::type_id::create("req");
      req.copy(observation);
      req.r_esc_rsp = 1;
      req.response_delay = response_delay;
      req.omit_response = omit_response;
      start_item(req);
      finish_item(req);
      get_response(rsp);
    end
  endtask : body
endclass : alert_esc_rst_safe_response_seq
