// Copyright lowRISC contributors (OpenTitan project).
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// ---------------------------------------------
// Alert sender receiver sequence item
// ---------------------------------------------

class alert_esc_seq_item extends uvm_sequence_item;

  // prefix 's' for sender, 'r' for receiver
  rand bit s_alert_send;
  rand bit s_alert_ping_rsp; // sender response to ping using alert
  rand bit r_alert_rsp;      // receiver response to alert using ack
  rand bit r_alert_ping_send;
  rand bit r_esc_rsp;
  rand bit int_err;
  rand bit standalone_int_err;
  rand bit ping_timeout;
  rand alert_sig_int_err_e alert_int_err_type;

  // for monitor only
  rand alert_esc_trans_type_e alert_esc_type;
  rand alert_handshake_e      alert_handshake_sta;
  rand esc_handshake_e        esc_handshake_sta;
  rand int                    sig_cycle_cnt;

  // Reset-safe monitor metadata. A START observation is never modified into a
  // completion observation; completion is published as a separate item that
  // carries the original start edge.
  alert_esc_observation_e observation_kind = AlertEscObsNone;
  longint unsigned       start_ref_edge;
  longint unsigned       observation_ref_edge;
  longint unsigned       observed_duration;

  // Physical samples retain both wires, including invalid encodings during initialization.
  // Commands and observations use separate objects; subscribers must not modify observations.
  alert_tx_t observed_alert_tx;
  alert_rx_t observed_alert_rx;
  esc_tx_t observed_esc_tx;
  esc_rx_t observed_esc_rx;
  alert_command_e alert_command = AlertRelease;

  // The owning sequence selects response policy before submitting the item.
  // Escalation response commands retain their protocol-clock delay and omission controls.
  int unsigned response_delay;
  bit          omit_response;
  bit          response_observed;

  // delays
  rand int unsigned ping_delay;
  rand int unsigned ack_delay;
  rand int unsigned ack_stable;
  rand int unsigned alert_delay;
  rand int unsigned int_err_cyc;
  // Explicit value driven onto both wires during a differential-integrity
  // operation. Keeping this choice in the item makes the driver deterministic;
  // the owning sequence or its immutable configuration selects the stimulus.
  rand bit          integrity_value;

  // The sequence selects an explicit escalation action instead of randomizing its meaning.
  esc_command_e esc_command = EscRelease;

  extern constraint delay_c;
  // if agent is alert mode, cannot send any esc_rsp signal
  // if agent is esc mode, cannot send any alert related signals
  extern constraint alert_esc_mode_c;
  // TODO: temp constraint, will support soon
  extern constraint sig_int_err_c;

  `uvm_object_utils_begin(alert_esc_seq_item)
    `uvm_field_int (s_alert_send,      UVM_DEFAULT)
    `uvm_field_int (s_alert_ping_rsp,  UVM_DEFAULT)
    `uvm_field_int (r_alert_rsp,       UVM_DEFAULT)
    `uvm_field_int (r_alert_ping_send, UVM_DEFAULT)
    `uvm_field_int (r_esc_rsp,         UVM_DEFAULT)
    `uvm_field_int (int_err,           UVM_DEFAULT)
    `uvm_field_int (standalone_int_err,UVM_DEFAULT)
    `uvm_field_int (ping_timeout,      UVM_DEFAULT)
    `uvm_field_int (ping_delay,        UVM_DEFAULT)
    `uvm_field_int (ack_delay,         UVM_DEFAULT)
    `uvm_field_int (ack_stable,        UVM_DEFAULT)
    `uvm_field_int (alert_delay,       UVM_DEFAULT)
    `uvm_field_int (int_err_cyc,       UVM_DEFAULT)
    `uvm_field_int (integrity_value,   UVM_DEFAULT)
    `uvm_field_int (sig_cycle_cnt,     UVM_DEFAULT)
    `uvm_field_enum(esc_command_e, esc_command, UVM_DEFAULT)
    `uvm_field_enum(alert_command_e, alert_command, UVM_DEFAULT)
    `uvm_field_int (observed_alert_tx, UVM_DEFAULT)
    `uvm_field_int (observed_alert_rx, UVM_DEFAULT)
    `uvm_field_int (observed_esc_tx, UVM_DEFAULT)
    `uvm_field_int (observed_esc_rx, UVM_DEFAULT)
    `uvm_field_enum(alert_esc_observation_e, observation_kind, UVM_DEFAULT)
    `uvm_field_int (start_ref_edge,       UVM_DEFAULT | UVM_NOCOMPARE)
    `uvm_field_int (observation_ref_edge, UVM_DEFAULT | UVM_NOCOMPARE)
    `uvm_field_int (observed_duration,    UVM_DEFAULT | UVM_NOCOMPARE)
    `uvm_field_int (response_delay,       UVM_DEFAULT)
    `uvm_field_int (omit_response,        UVM_DEFAULT)
    `uvm_field_int (response_observed,     UVM_DEFAULT)
    `uvm_field_enum(alert_sig_int_err_e,    alert_int_err_type,  UVM_DEFAULT)
    `uvm_field_enum(alert_esc_trans_type_e, alert_esc_type,      UVM_DEFAULT)
    `uvm_field_enum(alert_handshake_e,      alert_handshake_sta, UVM_DEFAULT)
    `uvm_field_enum(esc_handshake_e,        esc_handshake_sta,   UVM_DEFAULT)
  `uvm_object_utils_end

  extern function new (string name = "");

endclass : alert_esc_seq_item

constraint alert_esc_seq_item::delay_c {
  soft ping_delay  dist {0 :/ 5, [1:10] :/ 5};
  soft ack_delay   dist {0 :/ 5, [1:10] :/ 5};
  soft alert_delay dist {0 :/ 5, [1:10] :/ 5};
  soft ack_stable  dist {1 :/ 5, [2:10] :/ 5};
  soft int_err_cyc dist {1 :/ 5, [2:10] :/ 5};
}

constraint alert_esc_seq_item::alert_esc_mode_c {
  r_esc_rsp == 1 -> (!s_alert_send && !r_alert_rsp && !r_alert_ping_send && !s_alert_ping_rsp);
  (s_alert_send || r_alert_rsp || r_alert_ping_send || s_alert_ping_rsp) -> !r_esc_rsp;
}

constraint alert_esc_seq_item::sig_int_err_c {
  alert_int_err_type == NoAlertBeforeAfterIntFail;
}

function alert_esc_seq_item::new (string name = "");
  super.new(name);
endfunction : new
