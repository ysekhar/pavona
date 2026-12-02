// Copyright lowRISC contributors (OpenTitan project).
// Copyright zeroRISC Inc.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

class cip_base_virtual_sequencer #(type CFG_T = cip_base_env_cfg,
                                   type COV_T = cip_base_env_cov)
                                   extends dv_base_virtual_sequencer #(CFG_T, COV_T);
  `uvm_component_param_utils(cip_base_virtual_sequencer #(CFG_T, COV_T))

  // similar to (ral, ral_models) and (m_tl_agent_cfg, m_tl_agent_cfgs)
  // if the block supports only one RAL, just use tl_sequencer_h
  // if there are multiple RALs, `tl_sequencer_h` is the default one for RAL with type `RAL_T`
  tl_sequencer        tl_sequencer_h;
  tl_sequencer        tl_sequencer_hs[string];

  clk_rst_sequencer   clk_rst_sequencer_h;
  delay_sequencer     delay_sequencer_h;

  alert_esc_sequencer alert_esc_sequencer_h[string];
  // Each environment connects only the handles for its alert agent. Reset-safe services
  // use these handles and leave the phase-owned alert sequencer map unconnected.
  alert_esc_rst_safe_sequencer alert_rst_safe_sequencer_h[string];
  delay_sequencer alert_delay_sequencer_h[string];
  push_pull_sequencer#(.DeviceDataWidth(EDN_DATA_WIDTH)) edn_pull_sequencer_h;

  // Independent monitor subscriptions for sequence-level response and recovery checks.
  // A consumer must not take observations from the scoreboard or the responder request FIFO.
  // The reset-safe environment connects these ports; legacy connections stay unchanged.
  uvm_tlm_analysis_fifo #(alert_esc_seq_item) alert_observation_fifos[string];

  // The retained post-sequence alert check needs its own observation window. It must not
  // consume initialization or handshake evidence from a functional sequence's subscription.
  uvm_tlm_analysis_fifo #(alert_esc_seq_item) alert_post_check_fifos[string];

  // Record initialization once per channel and reset epoch. Stress children share this
  // receipt because they use the same responders and must not consume initialization twice.
  bit alert_init_observed[string];

  // The common interrupt test consumes its own immutable pin observations. It must not sample
  // the interface or consume a scoreboard subscription. The legacy environment leaves this
  // FIFO unconnected; the reset-safe environment supplies the baseline and subsequent changes.
  uvm_tlm_analysis_fifo #(cip_intr_item) intr_observation_fifo;

  `uvm_component_new

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    intr_observation_fifo = new("intr_observation_fifo", this);
    foreach (cfg.list_of_alerts[i]) begin
      string alert_name = cfg.list_of_alerts[i];
      alert_observation_fifos[alert_name] = new({"alert_observation_fifo_", alert_name}, this);
      alert_post_check_fifos[alert_name] = new({"alert_post_check_fifo_", alert_name}, this);
    end
  endfunction : build_phase

  virtual function void handle_reset_assertion();
    // No observation from an earlier reset epoch may satisfy a new response check.
    // Derived virtual sequencers must call this hook as well as flushing their local FIFOs.
    foreach (alert_observation_fifos[i]) alert_observation_fifos[i].flush();
    foreach (alert_post_check_fifos[i]) alert_post_check_fifos[i].flush();
    alert_init_observed.delete();
    intr_observation_fifo.flush();
  endfunction : handle_reset_assertion

endclass
