// Copyright zeroRISC Inc.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Reset-safe sequencer for alert and escalation channels.
//
// Monitor-fed requests describe activity from one reset epoch. Flushing them
// with stop_sequences() prevents a responder created after reset from acting
// on a request that the reset has already destroyed in the DUT.
class alert_esc_rst_safe_sequencer extends alert_esc_sequencer;
  `uvm_component_utils(alert_esc_rst_safe_sequencer)
  `uvm_component_new

  // Sequence delays use the endpoint clock without sampling pins or owning another reset.
  delay_sequencer protocol_delay_sequencer_h;

  virtual function void stop_sequences();
    super.stop_sequences();
    if (req_analysis_fifo != null) req_analysis_fifo.flush();
    if (rsp_analysis_fifo != null) rsp_analysis_fifo.flush();
  endfunction : stop_sequences
endclass : alert_esc_rst_safe_sequencer
