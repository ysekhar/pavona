// Copyright zeroRISC Inc.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Drive one local ALERT action. The sequence follows ACK and initialization through monitor
// observations, so the driver never holds an item while waiting for the opposite endpoint.
class alert_sender_rst_safe_driver extends alert_esc_rst_safe_base_driver;
  `uvm_component_utils(alert_sender_rst_safe_driver)
  `uvm_component_new

  virtual function void reset_interface_and_driver();
    cfg.vif.alert_tx_int <= ALERT_TX_DEFAULT;
  endfunction : reset_interface_and_driver

  virtual task get_and_drive();
    forever begin
      alert_esc_seq_item command;
      alert_esc_seq_item response;
      get_next_item(command);
      // Update after the edge sampled by the peer. Keep the driven level until another
      // command or reset changes it; command completion does not mean handshake completion.
      @(posedge cfg.vif.async_clk);
      case (command.alert_command)
        AlertAssert: cfg.vif.alert_tx_int <= '{alert_p: 1'b1, alert_n: 1'b0};
        AlertRelease: cfg.vif.alert_tx_int <= ALERT_TX_DEFAULT;
        AlertInitResponse: cfg.vif.alert_tx_int <= '0;
        AlertIntegrity: begin
          cfg.vif.alert_tx_int <= '{alert_p: command.integrity_value,
                                   alert_n: command.integrity_value};
        end
        default: `uvm_fatal(`gfn, "Command does not belong to the alert sender")
      endcase
      response = alert_esc_seq_item::type_id::create("response");
      response.copy(command);
      response.set_id_info(command);
      item_done(response);
    end
  endtask : get_and_drive
endclass : alert_sender_rst_safe_driver
