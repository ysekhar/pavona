// Copyright zeroRISC Inc.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Drive an escalation input of the DUT. Native escalation is a held level: completing
// the assert command does not release it. The owner sends a separate release command.
// A ping is a one-clock pulse. Reset releases either form through the base driver.
class esc_sender_rst_safe_driver extends alert_esc_rst_safe_base_driver;
  `uvm_component_utils(esc_sender_rst_safe_driver)
  `uvm_component_new

  virtual function void reset_interface_and_driver();
    cfg.vif.esc_tx_int <= ESC_TX_DEFAULT;
  endfunction : reset_interface_and_driver

  virtual task get_and_drive();
    alert_esc_seq_item command;
    alert_esc_seq_item response;
    forever begin
      get_next_item(command);
      @(posedge cfg.vif.clk);
      case (command.esc_command)
        EscAssert: cfg.vif.esc_tx_int <= '{esc_p: 1'b1, esc_n: 1'b0};
        EscRelease: cfg.vif.esc_tx_int <= ESC_TX_DEFAULT;
        EscPing: begin
          cfg.vif.esc_tx_int <= '{esc_p: 1'b1, esc_n: 1'b0};
          @(posedge cfg.vif.clk);
          cfg.vif.esc_tx_int <= ESC_TX_DEFAULT;
        end
        default: `uvm_fatal(`gfn, "Unknown escalation sender command")
      endcase
      response = alert_esc_seq_item::type_id::create("response");
      response.copy(command);
      response.set_id_info(command);
      item_done(response);
    end
  endtask : get_and_drive
endclass : esc_sender_rst_safe_driver
