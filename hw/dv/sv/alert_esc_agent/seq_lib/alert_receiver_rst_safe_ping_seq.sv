// Copyright zeroRISC Inc.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Produce pings without holding the alert driver during the inter-ping delay. The ACK
// responder runs independently and serves both native alerts and responses to these pings.
// The owning sequence stops this producer before stopping that responder at normal shutdown.
class alert_receiver_rst_safe_ping_seq extends alert_esc_rst_safe_base_seq;
  `uvm_object_utils(alert_receiver_rst_safe_ping_seq)
  `uvm_object_new

  delay_sequencer delay_sequencer_h;
  esc_alert_rst_safe_config_params config_params;
  bit started;
  protected bit stop_requested;
  protected bit stopped;

  function void request_stop();
    stop_requested = 1;
  endfunction : request_stop

  task wait_for_stop();
    wait (stopped);
  endtask : wait_for_stop

  virtual task body();
    alert_esc_seq_item observation;
    delay_seq delay;
    `DV_CHECK_FATAL(delay_sequencer_h != null,
                    "Ping generation needs a receiver-clock delay agent")
    config_params = esc_alert_rst_safe_config_params::type_id::create("config_params");
    config_params.cfg = cfg;
    stop_requested = 0;
    stopped = 0;
    started = 1;

    // The independent FIFO retains initialization even when this sequence starts later.
    // The monitor emits a new readiness observation after every destructive reset.
    do begin
      p_sequencer.rsp_analysis_fifo.get(observation);
    end while (observation.observation_kind != AlertEscObsAlertInitComplete);

    while (!stop_requested) begin
      longint unsigned ping_edge;
      `DV_CHECK_RANDOMIZE_FATAL(config_params)
      delay = delay_seq::type_id::create("delay");
      delay.delay_time_steps = config_params.ping_delay;
      delay.start(delay_sequencer_h, this);
      if (stop_requested) break;

      // Only this producer owns this subscription. Old native completions must not finish
      // the next ping. START requests in the responder's separate FIFO are not affected.
      while (p_sequencer.rsp_analysis_fifo.try_get(observation)) begin end
      drive_alert_action(AlertPingToggle);

      do begin
        p_sequencer.rsp_analysis_fifo.get(observation);
      end while (observation.observation_kind != AlertEscObsAlertPingStart);
      ping_edge = observation.observation_ref_edge;
      // A native alert may already be in flight when PING changes. Its completion is not
      // the response to this ping. Wait for a new physical START before its completion.
      do begin
        p_sequencer.rsp_analysis_fifo.get(observation);
      end while (observation.observation_kind != AlertEscObsAlertHandshakeStart ||
                 observation.start_ref_edge < ping_edge);
      // Silence cannot be converted to completion here. Reset cancels this wait; normal
      // shutdown still requires the exchange to finish. A bounded missing-response check
      // belongs to the separately planned checker, not to a synthetic monitor transaction.
      do begin
        p_sequencer.rsp_analysis_fifo.get(observation);
      end while (observation.observation_kind != AlertEscObsAlertHandshakeComplete ||
                 observation.observation_ref_edge < ping_edge);
      // This gates stimulus only. The scoreboard must reconcile native and ping obligations
      // independently; the physical exchange does not reveal the sender's internal cause.
    end
    stopped = 1;
  endtask : body
endclass : alert_receiver_rst_safe_ping_seq
