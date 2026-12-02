// Copyright zeroRISC Inc.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Observe both endpoints without consulting the driver, responder policy, or DUT state.
// Pin-change items retain all differential pairs. Boundary items let existing consumers
// follow initialization and complete exchanges without reconstructing the intermediate pins.
// Neither kind is a protocol verdict. Reset discards a partially collected exchange.
class alert_esc_rst_safe_monitor extends dv_rst_safe_base_monitor #(
  .ITEM_T(alert_esc_seq_item),
  .CFG_T (alert_esc_agent_cfg),
  .COV_T (dv_base_agent_cov #(alert_esc_agent_cfg))
);
  `uvm_component_utils(alert_esc_rst_safe_monitor)
  `uvm_component_new

  protected alert_tx_t sampled_alert_tx;
  protected alert_rx_t sampled_alert_rx;
  protected esc_tx_t sampled_esc_tx;
  protected esc_rx_t sampled_esc_rx;

  virtual function void reset_monitor();
    sampled_alert_tx = ALERT_TX_DEFAULT;
    sampled_alert_rx = ALERT_RX_DEFAULT;
    sampled_esc_tx = ESC_TX_DEFAULT;
    sampled_esc_rx = ESC_RX_DEFAULT;
  endfunction : reset_monitor

  virtual task collect_trans();
    if (cfg.is_alert) collect_alert();
    else collect_escalation();
  endtask : collect_trans

  protected function void publish(alert_esc_observation_e kind, longint unsigned first_edge,
                                  longint unsigned observed_edge, bit response_seen = 0);
    alert_esc_seq_item item;
    item = alert_esc_seq_item::type_id::create("item");
    item.observation_kind = kind;
    item.start_ref_edge = first_edge;
    item.observation_ref_edge = observed_edge;
    item.observed_duration = observed_edge - first_edge;
    item.response_observed = response_seen;
    item.sig_cycle_cnt = int'(item.observed_duration);
    item.observed_alert_tx = sampled_alert_tx;
    item.observed_alert_rx = sampled_alert_rx;
    item.observed_esc_tx = sampled_esc_tx;
    item.observed_esc_rx = sampled_esc_rx;
    case (kind)
      AlertEscObsAlertPingStart, AlertEscObsEscPingStart, AlertEscObsEscPingComplete:
        item.alert_esc_type = AlertEscPingTrans;
      AlertEscObsAlertIntegrityFailure, AlertEscObsEscIntegrityFailure:
        item.alert_esc_type = AlertEscIntFail;
      default: item.alert_esc_type = AlertEscSigTrans;
    endcase
    case (kind)
      AlertEscObsAlertHandshakeStart: item.alert_handshake_sta = AlertReceived;
      AlertEscObsAlertHandshakeComplete: item.alert_handshake_sta = AlertAckComplete;
      default: item.alert_handshake_sta = AlertPingReceived;
    endcase
    `uvm_info(`gfn, $sformatf(
        "Observed %s start=%0d edge=%0d ALERT=%b ACK=%b PING=%b response=%0b",
        kind.name(), first_edge, observed_edge, sampled_alert_tx,
        {sampled_alert_rx.ack_p, sampled_alert_rx.ack_n},
        {sampled_alert_rx.ping_p, sampled_alert_rx.ping_n}, response_seen), UVM_HIGH)
    notify(item);
    // Alert sequences follow each peer change. The escalation responder still accepts one
    // request-relative command, so its request FIFO does not need every response cell.
    // The full observation stream remains available to each checker through analysis_port.
    if (cfg.is_alert || kind == AlertEscObsEscInterfaceRequest) req_analysis_port.write(item);
    if (cfg.is_alert) rsp_analysis_port.write(item);
  endfunction : publish

  protected task collect_alert();
    alert_tx_t previous_tx = ALERT_TX_DEFAULT;
    alert_rx_t previous_rx = ALERT_RX_DEFAULT;
    bit first_sample = 1;
    bit init_active = 0;
    bit init_response_seen = 0;
    bit handshake_active = 0;
    bit ack_seen = 0;
    bit alert_released = 0;
    bit invalid_alert = 0;
    longint unsigned start_edge = 0;
    longint unsigned init_edge = 0;

    forever begin
      longint unsigned reference_edge;
      bit alert_valid;
      bit ack_valid;
      @(posedge cfg.vif.clk);
      // Capture pins and metadata together. All items for this sample use these values,
      // not a later reread after another process has driven the interface.
      reference_edge = cfg.reset_domain.clk_rst_vif.posedge_count;
      sampled_alert_tx = cfg.vif.alert_tx;
      sampled_alert_rx = cfg.vif.alert_rx;
      alert_valid = (sampled_alert_tx.alert_p ^ sampled_alert_tx.alert_n) === 1'b1;
      ack_valid = (sampled_alert_rx.ack_p ^ sampled_alert_rx.ack_n) === 1'b1;
      if (first_sample || sampled_alert_tx !== previous_tx ||
          sampled_alert_rx !== previous_rx) begin
        publish(AlertEscObsAlertPins, reference_edge, reference_edge);
      end
      first_sample = 0;

      if ({sampled_alert_rx.ping_p, sampled_alert_rx.ping_n} inside {2'b01, 2'b10} &&
          sampled_alert_rx.ping_p != previous_rx.ping_p) begin
        publish(AlertEscObsAlertPingStart, reference_edge, reference_edge);
      end
      previous_tx = sampled_alert_tx;
      previous_rx = sampled_alert_rx;

      // Invalid ACK is observable at startup and during an active exchange. It cancels
      // collection of normal completion, but does not erase any already published START.
      if (!ack_valid && !init_active) begin
        init_active = 1;
        init_response_seen = 0;
        handshake_active = 0;
        init_edge = reference_edge;
        publish(AlertEscObsAlertInitRequest, init_edge, reference_edge);
      end
      if (init_active) begin
        if (!alert_valid) init_response_seen = 1;
        if (!init_response_seen || !alert_valid || !ack_valid || sampled_alert_rx.ack_p)
          continue;
        init_active = 0;
        invalid_alert = 0;
        publish(AlertEscObsAlertInitComplete, init_edge, reference_edge);
        // A legal active ALERT at initialization exit is traffic, not a frame to discard.
      end

      if (!alert_valid && !invalid_alert) begin
        publish(AlertEscObsAlertIntegrityFailure, reference_edge, reference_edge);
        handshake_active = 0;
      end
      invalid_alert = !alert_valid;
      if (!alert_valid) continue;

      if (sampled_alert_tx.alert_p && !handshake_active) begin
        handshake_active = 1;
        ack_seen = 0;
        alert_released = 0;
        start_edge = reference_edge;
        publish(AlertEscObsAlertHandshakeStart, start_edge, reference_edge);
      end
      if (!handshake_active) continue;
      if (ack_valid && sampled_alert_rx.ack_p) ack_seen = 1;
      if (!sampled_alert_tx.alert_p) alert_released = 1;
      if (ack_seen && alert_released && ack_valid && !sampled_alert_rx.ack_p) begin
        publish(AlertEscObsAlertHandshakeComplete, start_edge, reference_edge, ack_seen);
        handshake_active = 0;
      end
    end
  endtask : collect_alert

  protected task collect_escalation();
    esc_tx_t previous_tx = ESC_TX_DEFAULT;
    esc_rx_t previous_rx = ESC_RX_DEFAULT;
    bit first_sample = 1;
    bit request_active = 0;
    bit native_request = 0;
    bit ping_response_pending = 0;
    bit response_seen = 0;
    bit invalid_pair = 0;
    int unsigned response_changes = 0;
    longint unsigned start_edge = 0;

    forever begin
      longint unsigned reference_edge;
      bit request_valid;
      bit response_valid;
      bit active;
      @(posedge cfg.vif.clk);
      reference_edge = cfg.reset_domain.clk_rst_vif.posedge_count;
      sampled_esc_tx = cfg.vif.esc_tx;
      sampled_esc_rx = cfg.vif.esc_rx;
      request_valid = (sampled_esc_tx.esc_p ^ sampled_esc_tx.esc_n) === 1'b1;
      response_valid = (sampled_esc_rx.resp_p ^ sampled_esc_rx.resp_n) === 1'b1;
      active = request_valid && sampled_esc_tx.esc_p;
      if (first_sample || sampled_esc_tx !== previous_tx || sampled_esc_rx !== previous_rx) begin
        publish(AlertEscObsEscPins, reference_edge, reference_edge);
      end
      first_sample = 0;

      if ((!request_valid || !response_valid) && !invalid_pair) begin
        publish(AlertEscObsEscIntegrityFailure, reference_edge, reference_edge);
      end
      invalid_pair = !request_valid || !response_valid;
      if (active && !request_active) begin
        start_edge = reference_edge;
        request_active = 1;
        native_request = 0;
        ping_response_pending = 0;
        response_seen = 0;
        response_changes = 0;
        // Every physical request is published. A retained DUT state is not a reason to
        // suppress a request or assume that its response has already happened.
        publish(AlertEscObsEscInterfaceRequest, start_edge, reference_edge);
      end
      if (response_valid && sampled_esc_rx.resp_p != previous_rx.resp_p &&
          (request_active || ping_response_pending)) begin
        response_seen = 1;
        response_changes++;
      end
      if (active && reference_edge > start_edge && !native_request) begin
        native_request = 1;
        publish(AlertEscObsEscalationStart, start_edge, reference_edge, response_seen);
      end
      if (request_valid && !active && request_active) begin
        request_active = 0;
        if (native_request) begin
          publish(AlertEscObsEscalationComplete, start_edge, reference_edge, response_seen);
        end else begin
          ping_response_pending = 1;
          publish(AlertEscObsEscPingStart, start_edge, reference_edge);
        end
      end
      // Count observed response changes, without deciding whether their timing or pattern
      // is correct. Missing or malformed responses remain evidence for the checker.
      if (ping_response_pending && response_changes >= 4 &&
          response_valid && !sampled_esc_rx.resp_p) begin
        publish(AlertEscObsEscPingComplete, start_edge, reference_edge, response_seen);
        ping_response_pending = 0;
      end
      previous_tx = sampled_esc_tx;
      previous_rx = sampled_esc_rx;
    end
  endtask : collect_escalation
endclass : alert_esc_rst_safe_monitor
