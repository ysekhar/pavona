// Copyright zeroRISC Inc.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// One sender owns native ALERT actions and responses to PING and initialization. Configure
// the workload before starting this sequence; do not start a competing alert responder on
// the same sequencer. A finite workload returns after its observed exchanges complete.
class alert_esc_rst_safe_alert_seq extends alert_esc_rst_safe_base_seq;
  `uvm_object_utils(alert_esc_rst_safe_alert_seq)
  `uvm_object_new

  int unsigned num_alerts = 1;
  int unsigned response_delay;
  bit omit_response;
  bit started;
  protected bit ping_pending;

  virtual task body();
    run_sender(num_alerts, 0);
  endtask : body

  protected virtual task run_sender(int unsigned native_count, bit respond_forever);
    alert_esc_seq_item observation;
    started = 1;
    ping_pending = 0;

    // Handle any queued initialization request before generating stimulus. Do not require
    // another startup receipt when a finite sequence is started on an initialized channel.
    // A request which arrives during native stimulus is handled by send_handshake().
    forever begin
      bit completed;
      // Requests observed before the next generated native alert are serviced first.
      // This is stimulus ordering, not a prediction of the DUT's internal collision priority.
      while (p_sequencer.req_analysis_fifo.try_get(observation)) begin
        accept_request(observation);
      end
      if (ping_pending) begin
        ping_pending = 0;
        if (!omit_response) begin
          wait_protocol_clks(response_delay);
          send_handshake(completed);
        end
        continue;
      end
      if (native_count != 0) begin
        wait_protocol_clks(response_delay);
        send_handshake(completed);
        // In-band initialization is not destructive reset. Retry the pending native work
        // after that exchange, without reporting the interrupted handshake as complete.
        if (completed) native_count--;
        continue;
      end
      if (!respond_forever) return;
      p_sequencer.req_analysis_fifo.get(observation);
      accept_request(observation);
    end
  endtask : run_sender

  protected virtual task accept_request(alert_esc_seq_item observation);
    case (observation.observation_kind)
      AlertEscObsAlertPingStart: ping_pending = 1;
      AlertEscObsAlertInitRequest: respond_to_initialization();
      default: ;
    endcase
  endtask : accept_request

  protected virtual task respond_to_initialization();
    alert_esc_seq_item observation;
    drive_alert_action(AlertInitResponse);
    do begin
      p_sequencer.req_analysis_fifo.get(observation);
    end while (observation.observation_kind != AlertEscObsAlertPins ||
               {observation.observed_alert_rx.ack_p,
                observation.observed_alert_rx.ack_n} !== 2'b01);
    drive_alert_action(AlertRelease);
    do begin
      p_sequencer.req_analysis_fifo.get(observation);
    end while (observation.observation_kind != AlertEscObsAlertInitComplete);
  endtask : respond_to_initialization

  protected virtual task send_handshake(output bit completed);
    alert_esc_seq_item observation;
    completed = 0;
    drive_alert_action(AlertAssert);
    forever begin
      p_sequencer.req_analysis_fifo.get(observation);
      if (observation.observation_kind == AlertEscObsAlertInitRequest) begin
        respond_to_initialization();
        return;
      end
      if (observation.observation_kind == AlertEscObsAlertPingStart) ping_pending = 1;
      if (observation.observation_kind == AlertEscObsAlertPins &&
          {observation.observed_alert_rx.ack_p, observation.observed_alert_rx.ack_n} === 2'b10)
        break;
    end
    drive_alert_action(AlertRelease);
    forever begin
      p_sequencer.req_analysis_fifo.get(observation);
      if (observation.observation_kind == AlertEscObsAlertInitRequest) begin
        respond_to_initialization();
        return;
      end
      if (observation.observation_kind == AlertEscObsAlertPingStart) ping_pending = 1;
      if (observation.observation_kind == AlertEscObsAlertHandshakeComplete) break;
    end
    // The sender must leave two protocol clocks between complete handshakes.
    wait_protocol_clks(2);
    completed = 1;
  endtask : send_handshake
endclass : alert_esc_rst_safe_alert_seq
