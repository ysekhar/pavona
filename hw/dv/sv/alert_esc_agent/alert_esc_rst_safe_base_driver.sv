// Copyright zeroRISC Inc.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Common reset and item-ownership contract for all four alert and escalation driver roles.
class alert_esc_rst_safe_base_driver extends dv_rst_safe_base_driver #(
  .ITEM_T(alert_esc_seq_item),
  .CFG_T (alert_esc_agent_cfg)
);
  `uvm_component_utils(alert_esc_rst_safe_base_driver)
  `uvm_component_new
endclass : alert_esc_rst_safe_base_driver
