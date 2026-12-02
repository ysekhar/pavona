// Copyright zeroRISC Inc.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Keep timing choices in named constraints rather than randomizing inside pin-driving code.
// All delays count receiver clocks. cfg supplies build-time limits only; no handshake state
// is written back to it. A sequence can specialize these constraints through the factory.
class esc_alert_rst_safe_config_params extends uvm_object;
  `uvm_object_utils(esc_alert_rst_safe_config_params)
  `uvm_object_new

  alert_esc_agent_cfg cfg;
  rand int unsigned init_assert_delay;
  rand int unsigned init_release_delay;
  rand int unsigned ack_delay;
  rand int unsigned ack_stable;
  rand int unsigned ping_delay;
  rand int unsigned receiver_clock_mhz;

  constraint initialization_c {
    init_assert_delay inside {[1:10]};
    init_release_delay inside {[1:10]};
  }

  constraint acknowledgement_c {
    if (cfg.fast_rcvr) {
      ack_delay == cfg.ack_delay_min;
      ack_stable == cfg.ack_stable_min;
    } else {
      if (cfg.use_seq_item_ack_delay) {
        ack_delay dist {0 :/ 5, [1:10] :/ 5};
      } else {
        ack_delay inside {[cfg.ack_delay_min:cfg.ack_delay_max]};
      }
      if (cfg.use_seq_item_ack_stable) {
        ack_stable dist {1 :/ 5, [2:10] :/ 5};
      } else {
        ack_stable inside {[cfg.ack_stable_min:cfg.ack_stable_max]};
      }
    }
  }

  constraint ping_c {
    if (cfg.use_seq_item_ping_delay) {
      ping_delay inside {[10000:20000]};
    } else {
      ping_delay inside {[cfg.ping_delay_min:cfg.ping_delay_max]};
    }
  }

  // Preserve the remote-clock range for asynchronous alert reception. The selected clock
  // remains fixed after build; it is not a runtime communication channel.
  constraint receiver_clock_c {
    if (cfg.clk_freq_mhz > 0) {
      receiver_clock_mhz inside {[1:cfg.clk_freq_mhz * 10]};
      receiver_clock_mhz >= cfg.clk_freq_mhz / 10;
    } else {
      receiver_clock_mhz inside {[10:240]};
    }
  }
endclass : esc_alert_rst_safe_config_params
