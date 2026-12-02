// Copyright zeroRISC Inc.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Exercise the software alert-test path without enabling block-specific sources. This standalone
// workload has no random-reset injection. Its stimulus and checks still belong to main_thread().
class cip_rst_safe_alert_test_seq_parameters extends dv_test_seq_parameters;
  `uvm_object_utils(cip_rst_safe_alert_test_seq_parameters)

  constraint reset_enable_c {
    reset_testing == DISABLE;
  }

  constraint reset_loops_c {
    num_reset_loops == 1;
  }

  constraint num_trans_c {
    num_trans == 1;
  }

  function new(string name = "");
    super.new(name);
    do_dut_init = 1'b0;
    do_dut_shutdown = 1'b0;
  endfunction : new
endclass : cip_rst_safe_alert_test_seq_parameters

// Choose complete write scenarios before starting traffic. A set rewrite flag means a second
// write to a pending channel, or a later write to a channel absent from the initial mask.
// All delays below count primary-clock cycles, not nanoseconds or alert receiver clock cycles.
class cip_rst_safe_alert_config_parameters extends dv_config_parameters;
  `uvm_object_utils(cip_rst_safe_alert_config_parameters)
  `uvm_object_new

  // The environment supplies the channel count before randomization. It is not runtime state.
  uint num_alerts;
  rand uint num_writes;
  rand bit [BUS_DW-1:0] alert_req;
  rand bit rewrite_alert[];
  rand uint idle_delay_clks[];
  rand uint final_quiet_clks;

  uint alert_wait_clks = 4;
  uint added_alert_wait_clks = 2;
  uint settle_clks = 2;

  constraint num_writes_c {
    num_writes inside {[num_alerts:num_alerts * 10]};
  }

  constraint alert_req_c {
    (alert_req >> num_alerts) == 0;
  }

  constraint rewrite_alert_c {
    rewrite_alert.size() == num_alerts;
    foreach (rewrite_alert[i]) rewrite_alert[i] dist {0 := 9, 1 := 1};
  }

  constraint idle_delay_clks_c {
    idle_delay_clks.size() == num_alerts;
    foreach (idle_delay_clks[i]) idle_delay_clks[i] inside {[0:3]};
  }

  constraint final_quiet_clks_c {
    // Watch for an unwanted repeat after completion. This retains the standard test's
    // 200 to 600 cycle quiet interval without a signal-level post_start() worker.
    final_quiet_clks inside {[200:600]};
  }
endclass : cip_rst_safe_alert_config_parameters

// Verify ALERT_TEST wiring, handshake completion, and writes made before acknowledgement.
// A software test pulse is not a sticky fatal source, even when the channel reports fatal faults.
// It must complete without continued alert requests and does not require a recovery reset.
//
// The sequence controls acknowledgement so a pending-handshake rewrite cannot lose its window
// to an automatic responder. A fresh semaphore gives this test control of each ACK command.
// Drivers own the pins; independent monitor FIFOs supply start and completion evidence.
// Keep all waits, responses, and quiet checks below main_thread() so reset can terminate them.
class cip_rst_safe_alert_test_vseq #(
  type RAL_T               = dv_base_reg_block,
  type CFG_T               = cip_base_env_cfg,
  type COV_T               = cip_base_env_cov,
  type VIRTUAL_SEQUENCER_T = cip_base_virtual_sequencer
) extends cip_rand_rst_safe_base_vseq #(
    .RAL_T(RAL_T),
    .CFG_T(CFG_T),
    .COV_T(COV_T),
    .VIRTUAL_SEQUENCER_T(VIRTUAL_SEQUENCER_T),
    .TEST_PARAMS_T(cip_rst_safe_alert_test_seq_parameters),
    .CONFIG_PARAMS_T(cip_rst_safe_alert_config_parameters)
  );
  `uvm_object_param_utils(cip_rst_safe_alert_test_vseq #(RAL_T, CFG_T, COV_T, VIRTUAL_SEQUENCER_T))
  `uvm_object_new

  extern virtual task body();
  virtual function bit enable_alert_pings();
    // Unsolicited pings would consume the permissions reserved for software test writes.
    return 0;
  endfunction : enable_alert_pings
  extern virtual task main_thread();
  extern virtual task post_start();
  extern protected task wait_delay_clks(uint count);
  extern protected task wait_alert_start(string alert_name, uint max_wait_clks);
  extern protected task expect_alert_observation(string alert_name,
                                                alert_handshake_e expected_status);
  extern protected task acknowledge_alert(string alert_name);
  extern protected function void check_no_alert_observations(string alert_name);
endclass : cip_rst_safe_alert_test_vseq

task cip_rst_safe_alert_test_vseq::body();
  if (test_params == null) begin
    test_params = cip_rst_safe_alert_test_seq_parameters::type_id::create("test_params");
  end
  if (config_params == null) begin
    config_params = cip_rst_safe_alert_config_parameters::type_id::create("config_params");
  end
  config_params.num_alerts = cfg.list_of_alerts.size();
  `DV_CHECK_GT_FATAL(config_params.num_alerts, 0, "No alert channels are configured")
  `DV_CHECK_LE_FATAL(config_params.num_alerts, BUS_DW)
  foreach (cfg.list_of_alerts[i]) begin
    string alert_name = cfg.list_of_alerts[i];
    `DV_CHECK_FATAL(p_sequencer.alert_observation_fifos.exists(alert_name),
                    "The software alert test needs an independent monitor subscription")
  end
  super.body();
endtask : body

task cip_rst_safe_alert_test_vseq::main_thread();
  dv_base_reg alert_test_csr = ral.get_dv_base_reg_by_name("alert_test");
  uint batches = 0;
  uint writes = 0;
  uint requested = 0;
  uint completed = 0;
  uint rewrites = 0;
  uint added_alerts = 0;
  uint idle_checks = 0;

  `DV_CHECK_FATAL(alert_test_csr != null, "No ALERT_TEST register is present")
  disable_coverage_sample_for_csr_test();
  foreach (cfg.list_of_alerts[i]) begin
    string alert_name = cfg.list_of_alerts[i];
    wait (alert_responders.exists(alert_name));
    // The permission and the worker belong to this epoch. A reset cancels both; it must
    // never manufacture a permission to release a pre-reset acknowledgement.
    alert_responders[alert_name].ack_permission = new(0);
  end
  alerts_ready();
  foreach (cfg.list_of_alerts[i]) check_no_alert_observations(cfg.list_of_alerts[i]);

  for (uint iteration = 0; iteration < test_params.num_trans; iteration++) begin
    uint writes_this_iteration;
    `DV_CHECK_RANDOMIZE_FATAL(config_params)
    // Fix this iteration's length before the loop. Later randomizations select complete write
    // scenarios but must not change the number of batches that this iteration will execute.
    writes_this_iteration = config_params.num_writes;
    for (uint batch = 0; batch < writes_this_iteration; batch++) begin
      if (batch != 0) begin
        `DV_CHECK_RANDOMIZE_FATAL(config_params)
      end
      `uvm_info(`gfn, $sformatf(
          "Alert test iteration %0d/%0d batch %0d/%0d: mask=0x%0h",
          iteration + 1, test_params.num_trans, batch + 1, writes_this_iteration,
          config_params.alert_req), UVM_LOW)
      csr_wr(.ptr(alert_test_csr), .value(config_params.alert_req), .blocking(1));
      writes++;
      batches++;

      foreach (cfg.list_of_alerts[i]) begin
        string alert_name = cfg.list_of_alerts[i];
        bit [BUS_DW-1:0] channel_mask = BUS_DW'(1) << i;

        if (config_params.alert_req[i]) begin
          requested++;
          wait_alert_start(alert_name, config_params.alert_wait_clks);
          if (config_params.rewrite_alert[i]) begin
            // ACK has not been sent. This write must not queue a second software alert after
            // the current handshake completes. The later empty-FIFO check detects a repeat.
            csr_wr(.ptr(alert_test_csr), .value(channel_mask), .blocking(1));
            writes++;
            rewrites++;
            `uvm_info(`gfn, $sformatf("Rewrote pending software alert: %s", alert_name), UVM_LOW)
          end
          acknowledge_alert(alert_name);
          completed++;
        end else begin
          // These are mutually exclusive cases: rewrite a pending selected channel above,
          // or trigger an idle channel here. Do not retrigger a just-acknowledged channel with
          // the idle-channel deadline; the sender can still be in its inter-handshake pause.
          wait_delay_clks(config_params.idle_delay_clks[i]);
          check_no_alert_observations(alert_name);
          idle_checks++;
          if (config_params.rewrite_alert[i]) begin
            // Other selected channels can still await ACK while this new request is processed.
            csr_wr(.ptr(alert_test_csr), .value(channel_mask), .blocking(1));
            writes++;
            requested++;
            added_alerts++;
            `uvm_info(`gfn, $sformatf("Added software alert on unselected channel: %s", alert_name),
                      UVM_LOW)
            wait_alert_start(alert_name, config_params.added_alert_wait_clks);
            acknowledge_alert(alert_name);
            completed++;
          end
        end
      end

      // Let the monitor report any repeat after the handshake before the next write mask can
      // create an expectation on the same channel. This does not wait for an expected value.
      wait_delay_clks(config_params.settle_clks);
      foreach (cfg.list_of_alerts[i]) begin
        check_no_alert_observations(cfg.list_of_alerts[i]);
        idle_checks++;
      end
    end
  end

  // A fatal channel must not turn a software test pulse into a latched fault. Keep observing
  // all channels after the last response; no native alert is expected during this interval.
  wait_delay_clks(config_params.final_quiet_clks);
  foreach (cfg.list_of_alerts[i]) begin
    check_no_alert_observations(cfg.list_of_alerts[i]);
    idle_checks++;
  end
  `DV_CHECK_EQ(requested, completed)
  `uvm_info(`gfn, $sformatf(
      {"Alert test completed: iterations=%0d batches=%0d writes=%0d requested=%0d ",
       "completed=%0d rewrites=%0d added_alerts=%0d idle_checks=%0d quiet_clks=%0d"},
      test_params.num_trans, batches, writes, requested, completed, rewrites, added_alerts,
      idle_checks, config_params.final_quiet_clks), UVM_LOW)
endtask : main_thread

task cip_rst_safe_alert_test_vseq::wait_delay_clks(uint count);
  delay_seq delay;
  if (count == 0) return;
  delay = delay_seq::type_id::create("delay");
  delay.delay_time_steps = count;
  delay.start(p_sequencer.delay_sequencer_h, this);
endtask : wait_delay_clks

task cip_rst_safe_alert_test_vseq::wait_alert_start(string alert_name, uint max_wait_clks);
  bit received = 1'b0;

  // Keep the standard test's four-cycle start limit, or two cycles for a later single-field
  // trigger. Both branches finish before returning so a delay response cannot outlive its
  // sequence. The full interval elapses even if the start item was already queued; ACK remains
  // under sequence control throughout. Reset can terminate both branches with main_thread().
  fork
    begin
      expect_alert_observation(alert_name, AlertReceived);
      received = 1'b1;
    end
    begin
      wait_delay_clks(max_wait_clks);
      `DV_CHECK_EQ_FATAL(received, 1,
                         $sformatf("No alert start on %s within %0d primary clocks",
                                   alert_name, max_wait_clks))
    end
  join
endtask : wait_alert_start

task cip_rst_safe_alert_test_vseq::expect_alert_observation(string alert_name,
                                                         alert_handshake_e expected_status);
  alert_esc_seq_item item;
  // Intermediate pin changes serve protocol consumers. This software test retains its
  // START/COMPLETE checks and must not mistake an ACK pin update for another alert.
  `DV_SPINWAIT(
      do begin
        p_sequencer.alert_observation_fifos[alert_name].get(item);
      end while (item.observation_kind == AlertEscObsAlertPins);,
               $sformatf("Timed out waiting for %s on %s", expected_status.name(), alert_name))
  `DV_CHECK_EQ_FATAL(item.alert_esc_type, AlertEscSigTrans,
                     $sformatf("Unexpected observation type on %s", alert_name))
  `DV_CHECK_EQ_FATAL(item.ping_timeout, 0)
  `DV_CHECK_EQ_FATAL(item.alert_handshake_sta, expected_status,
                     $sformatf("Expected %s on %s", expected_status.name(), alert_name))
  `uvm_info(`gfn, $sformatf("Software alert checked: %s %s", alert_name, expected_status.name()),
            UVM_MEDIUM)
endtask : expect_alert_observation

task cip_rst_safe_alert_test_vseq::acknowledge_alert(string alert_name);
  // The monitor-triggered responder creates the driver command after this permission.
  // A permission is not completion evidence; the independent monitor must see the exchange.
  alert_responders[alert_name].ack_permission.put(1);
  expect_alert_observation(alert_name, AlertAckComplete);
endtask : acknowledge_alert

function void cip_rst_safe_alert_test_vseq::check_no_alert_observations(string alert_name);
  alert_esc_seq_item item;

  // All expected boundaries have explicit consumers. Intermediate pin changes are not new
  // alert requests; unexpected boundaries still fail rather than being silently flushed.
  while (p_sequencer.alert_observation_fifos[alert_name].try_get(item)) begin
    if (item.observation_kind == AlertEscObsAlertPins) continue;
    `DV_CHECK_FATAL(0, $sformatf("Unexpected alert observation on %s: type=%s status=%s",
                                alert_name, item.alert_esc_type.name(),
                                item.alert_handshake_sta.name()))
  end
endfunction : check_no_alert_observations

task cip_rst_safe_alert_test_vseq::post_start();
  // All handshake and quiet checks run in main_thread(). Do not start the inherited pin waits
  // or interrupt cleanup after the reset-owned workload has returned.
endtask : post_start
