// Copyright zeroRISC Inc.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// One agent serves either endpoint of alert or escalation interfaces. The protocol and role
// select only the driver; the passive monitor publishes the same evidence for either endpoint.
// Sequences own protocol activity. The agent owns component construction and reset cleanup.
class alert_esc_rst_safe_agent extends dv_rst_safe_base_agent #(
  .CFG_T      (alert_esc_agent_cfg),
  .DRIVER_T   (alert_esc_rst_safe_base_driver),
  .SEQUENCER_T(alert_esc_rst_safe_sequencer),
  .MONITOR_T  (alert_esc_rst_safe_monitor),
  .COV_T      (dv_base_agent_cov #(alert_esc_agent_cfg))
);
  `uvm_component_utils(alert_esc_rst_safe_agent)
  `uvm_component_new

  delay_agent protocol_delay_agent;
  clk_rst_agent_cfg protocol_delay_cfg;

  virtual function void build_phase(uvm_phase phase);
    esc_alert_rst_safe_config_params config_params;
    // The base construction selects by Host/Device alone. This agent also selects by
    // protocol, so construct these components here without a global driver type override.
    // The inherited connection and reset lifecycle still apply to the selected components.
    if (!uvm_config_db#(alert_esc_agent_cfg)::get(this, "", "cfg", cfg)) begin
      `uvm_fatal(`gfn, "Failed to get alert_esc_agent_cfg")
    end
    if (!uvm_config_db#(virtual alert_esc_if)::get(this, "", "vif", cfg.vif)) begin
      `uvm_fatal(`gfn, "Failed to get alert_esc_if")
    end
    `DV_CHECK_FATAL(!cfg.is_active || cfg.has_driver,
                    "An active protocol agent needs its driver")
    cfg.has_req_fifo = cfg.is_alert || cfg.if_mode == Device;
    cfg.has_rsp_fifo = cfg.is_alert && cfg.if_mode == Device;
    cfg.start_default_rsp_seq = 0;
    cfg.vif.is_async = cfg.is_async;
    cfg.vif.is_alert = cfg.is_alert;
    cfg.vif.is_active = cfg.is_active;
    cfg.vif.if_mode = cfg.if_mode;

    // Coverage belongs to the consuming environment. Do not construct unsampled agent
    // covergroups, whose type bins would otherwise contribute to merged reports.
    monitor = alert_esc_rst_safe_monitor::type_id::create("monitor", this);
    monitor.cfg = cfg;
    if (!cfg.is_active) return;
    // Keep default FIFO arbitration. Each alert command finishes its local action without waiting
    // for the peer, so a PING command cannot hold the driver while ACK is needed.
    sequencer = alert_esc_rst_safe_sequencer::type_id::create("sequencer", this);
    sequencer.cfg = cfg;
    if (cfg.is_alert && cfg.if_mode == Host) begin
      driver = alert_sender_rst_safe_driver::type_id::create("driver", this);
    end else if (cfg.is_alert) begin
      driver = alert_receiver_rst_safe_driver::type_id::create("driver", this);
    end else if (cfg.if_mode == Host) begin
      driver = esc_sender_rst_safe_driver::type_id::create("driver", this);
    end else begin
      driver = esc_receiver_rst_safe_driver::type_id::create("driver", this);
    end
    driver.cfg = cfg;

    if (!cfg.is_alert) return;
    if (cfg.is_async) begin
      int unsigned clock_mhz;
      clock_mhz = cfg.clk_freq_mhz;
      if (cfg.if_mode == Device) begin
        config_params = esc_alert_rst_safe_config_params::type_id::create("config_params");
        config_params.cfg = cfg;
        `DV_CHECK_RANDOMIZE_FATAL(config_params)
        clock_mhz = config_params.receiver_clock_mhz;
      end
      cfg.vif.clk_rst_async_if.set_active(.drive_rst_n_val(0));
      cfg.vif.clk_rst_async_if.set_freq_mhz(clock_mhz);
    end

    // Delays count endpoint clocks. This view uses the existing reset pin and does not
    // drive a second reset.
    protocol_delay_cfg = clk_rst_agent_cfg::type_id::create("protocol_delay_cfg");
    protocol_delay_cfg.reset_domain = dv_rst_domain::type_id::create("reset_domain");
    protocol_delay_cfg.reset_domain.clk_rst_vif = cfg.vif.clk_rst_async_if;
    uvm_config_db#(clk_rst_agent_cfg)::set(this, "protocol_delay_agent", "cfg",
                                        protocol_delay_cfg);
    protocol_delay_agent = delay_agent::type_id::create("protocol_delay_agent", this);
  endfunction : build_phase

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    if (cfg.is_active && cfg.is_alert) begin
      sequencer.protocol_delay_sequencer_h = protocol_delay_agent.sequencer;
    end
  endfunction : connect_phase

  // The primary sequence has already stopped its ping producer before it returns.
  // TODO: Remove this compatibility method with the common test's producer cleanup hook.
  virtual task stop_default_ping_sequence();
  endtask : stop_default_ping_sequence

  virtual task run_phase(uvm_phase phase);
    if (cfg.is_active) super.run_phase(phase);
  endtask : run_phase
endclass : alert_esc_rst_safe_agent
