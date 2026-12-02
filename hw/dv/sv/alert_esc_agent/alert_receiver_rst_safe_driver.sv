// Copyright zeroRISC Inc.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Drive one local ACK or PING action. Initialization and acknowledgement waits belong to
// the sequence. Reset cancels an owned command and restores both output pairs to idle.
class alert_receiver_rst_safe_driver extends alert_esc_rst_safe_base_driver;
  `uvm_component_utils(alert_receiver_rst_safe_driver)
  `uvm_component_new

  virtual function void reset_interface_and_driver();
    cfg.vif.alert_rx_int <= ALERT_RX_DEFAULT;
  endfunction : reset_interface_and_driver

  virtual task get_and_drive();
    forever begin
      alert_esc_seq_item command;
      alert_esc_seq_item response;
      get_next_item(command);
      // ACK and PING share a driver but each action changes only its own pair. No command
      // waits for a response, so a PING cannot prevent the sequence from issuing ACK.
      @(posedge cfg.vif.async_clk);
      case (command.alert_command)
        AlertAckAssert: begin
          cfg.vif.alert_rx_int.ack_p <= 1'b1;
          cfg.vif.alert_rx_int.ack_n <= 1'b0;
        end
        AlertAckRelease: begin
          cfg.vif.alert_rx_int.ack_p <= 1'b0;
          cfg.vif.alert_rx_int.ack_n <= 1'b1;
        end
        AlertInitRequest: begin
          cfg.vif.alert_rx_int.ack_p <= 1'b0;
          cfg.vif.alert_rx_int.ack_n <= 1'b0;
        end
        AlertPingToggle: begin
          cfg.vif.alert_rx_int.ping_p <= !cfg.vif.alert_rx_int.ping_p;
          cfg.vif.alert_rx_int.ping_n <= !cfg.vif.alert_rx_int.ping_n;
        end
        default: `uvm_fatal(`gfn, "Command does not belong to the alert receiver")
      endcase
      response = alert_esc_seq_item::type_id::create("response");
      response.copy(command);
      response.set_id_info(command);
      item_done(response);
    end
  endtask : get_and_drive
endclass : alert_receiver_rst_safe_driver
