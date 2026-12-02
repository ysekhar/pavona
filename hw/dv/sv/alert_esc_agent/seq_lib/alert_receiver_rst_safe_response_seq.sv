// Copyright zeroRISC Inc.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Own initialization and ACK actions for one alert receiver. The monitor supplies all peer
// activity; command completion means only that the driver has performed the local action.
class alert_receiver_rst_safe_response_seq extends alert_esc_rst_safe_base_seq;
  `uvm_object_utils(alert_receiver_rst_safe_response_seq)
  `uvm_object_new

  // Null means automatic ACK. A controlled test supplies a fresh zero-token semaphore
  // from each main_thread() execution. Reset kills its old wait; no token is added at reset.
  semaphore ack_permission;
  esc_alert_rst_safe_config_params config_params;
  bit started;
  bit processing_request;

  virtual task body();
    config_params = esc_alert_rst_safe_config_params::type_id::create("config_params");
    config_params.cfg = cfg;
    started = 1;
    processing_request = 1;
    initialize_channel();
    processing_request = 0;
    forever begin
      alert_esc_seq_item observation;
      p_sequencer.req_analysis_fifo.get(observation);
      if (observation.observation_kind != AlertEscObsAlertHandshakeStart) continue;
      processing_request = 1;
      if (ack_permission != null) ack_permission.get(1);
      `DV_CHECK_RANDOMIZE_FATAL(config_params)
      `uvm_info(`gfn, $sformatf(
          "Responding to monitored alert: start_edge=%0d ack_delay=%0d ack_stable=%0d",
          observation.start_ref_edge, config_params.ack_delay, config_params.ack_stable),
          UVM_HIGH)
      wait_protocol_clks(config_params.ack_delay);
      drive_alert_action(AlertAckAssert);
      // A low ALERT is evidence from the peer, not from driver state or a completed command.
      do begin
        p_sequencer.req_analysis_fifo.get(observation);
      end while (observation.observation_kind != AlertEscObsAlertPins ||
                 observation.observed_alert_tx !== ALERT_TX_DEFAULT);
      wait_protocol_clks(config_params.ack_stable);
      drive_alert_action(AlertAckRelease);
      do begin
        p_sequencer.req_analysis_fifo.get(observation);
      end while (observation.observation_kind != AlertEscObsAlertHandshakeComplete);
      processing_request = 0;
    end
  endtask : body

  virtual task initialize_channel();
    alert_esc_seq_item observation;
    `DV_CHECK_RANDOMIZE_FATAL(config_params)
    wait_protocol_clks(config_params.init_assert_delay);
    drive_alert_action(AlertInitRequest);
    do begin
      p_sequencer.req_analysis_fifo.get(observation);
    end while (observation.observation_kind != AlertEscObsAlertPins ||
               !(observation.observed_alert_tx inside {2'b00, 2'b11}));
    wait_protocol_clks(config_params.init_release_delay);
    drive_alert_action(AlertAckRelease);
    do begin
      p_sequencer.req_analysis_fifo.get(observation);
    end while (observation.observation_kind != AlertEscObsAlertInitComplete);
    // Stop at readiness. A following START belongs to real traffic and stays in the FIFO.
  endtask : initialize_channel
endclass : alert_receiver_rst_safe_response_seq
