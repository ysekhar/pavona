// Copyright zeroRISC Inc.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Respond to monitored escalation requests through the receiver pins.
//
// The responder converts a passive-monitor request observation into one item,
// and this driver alone turns the item into response-pin activity. Native
// escalations and ping requests share this one serialized physical responder.
class esc_receiver_rst_safe_driver extends alert_esc_rst_safe_base_driver;
  `uvm_component_utils(esc_receiver_rst_safe_driver)
  `uvm_component_new

  extern virtual function void reset_interface_and_driver();
  extern virtual task get_and_drive();
  extern protected task drive_response_operation(alert_esc_seq_item item);
  extern protected task drive_response_cells(alert_esc_seq_item item, bit native_response);
  extern protected task drive_integrity_failure(alert_esc_seq_item item);
  extern protected function bit escalation_active();
  extern protected function void drive_response(bit active);
endclass : esc_receiver_rst_safe_driver


function void esc_receiver_rst_safe_driver::reset_interface_and_driver();
  cfg.vif.esc_rx_int.resp_p <= 1'b0;
  cfg.vif.esc_rx_int.resp_n <= 1'b1;
endfunction : reset_interface_and_driver


task esc_receiver_rst_safe_driver::get_and_drive();
  forever begin
    alert_esc_seq_item item;
    alert_esc_seq_item rsp;

    get_next_item(item);
    `downcast(rsp, item.clone())
    rsp.set_id_info(item);

    `DV_CHECK_FATAL(item.r_esc_rsp,
                    "Escalation receiver received an item with no response operation")
    `DV_CHECK_FATAL(!(item.int_err && item.standalone_int_err),
                    "An escalation item cannot be both request-relative and standalone")
    if (!item.standalone_int_err) begin
      `DV_CHECK_FATAL(item.observation_kind == AlertEscObsEscInterfaceRequest,
                      "A request-relative escalation response requires a monitored request")
    end

    `uvm_info("ESC_TRACE", $sformatf(
        "Driver received response item: start_edge=%0d delay=%0d omit_response=%0b",
        item.start_ref_edge, item.response_delay, item.omit_response), UVM_HIGH)
    if (item.int_err || item.standalone_int_err) drive_integrity_failure(item);
    else if (!item.omit_response) drive_response_operation(item);

    item_done();
    seq_item_port.put_response(rsp);
  end
endtask : get_and_drive


task esc_receiver_rst_safe_driver::drive_response_operation(alert_esc_seq_item item);
  // A raw edge guarantees that a requested delay advances to a new protocol
  // clock rather than consuming the clocking event that exposed the request.
  repeat (item.response_delay) @(posedge cfg.vif.clk);
  drive_response_cells(item, .native_response(1'b0));
endtask : drive_response_operation


task esc_receiver_rst_safe_driver::drive_response_cells(alert_esc_seq_item item,
                                                       bit native_response);
  bit response_active = 1'b1;
  int unsigned response_cycles = 0;

  `uvm_info("ESC_TRACE", $sformatf(
      "Driver starting response: start_edge=%0d delay=%0d",
      item.start_ref_edge, item.response_delay), UVM_HIGH)
  // Both protocols start with the same response cell. A one-cycle ping needs
  // the complete 1010 response, but a native escalation only needs toggling
  // while its request remains active. Forcing four cells onto a two-cycle
  // native request would assert a new response after completion and cause an
  // integrity failure at the sender.
  do begin
    `uvm_info("ESC_TRACE", $sformatf(
        "Driver response cell: start_edge=%0d cell=%0d value=%0b",
        item.start_ref_edge, response_cycles, response_active), UVM_HIGH)
    drive_response(response_active);
    response_active = !response_active;
    response_cycles++;
    @(posedge cfg.vif.clk);
    // At the edge after the first response cell, a still-active request has
    // occupied at least two clock cells and is therefore native escalation.
    // Remember that classification through its falling edge. A later request
    // during a ping response also takes precedence over the remaining ping.
    native_response |= escalation_active();
  end while (native_response ? escalation_active() : response_cycles < 4);
  drive_response(1'b0);
  `uvm_info("ESC_TRACE", $sformatf(
      "Driver completed response: start_edge=%0d cells=%0d",
      item.start_ref_edge, response_cycles), UVM_HIGH)
endtask : drive_response_cells


task esc_receiver_rst_safe_driver::drive_integrity_failure(alert_esc_seq_item item);
  `DV_CHECK_GT_FATAL(item.int_err_cyc, 0,
                     "An escalation integrity failure must occupy at least one interface cycle")

  repeat (item.response_delay) @(posedge cfg.vif.clk);
  cfg.vif.esc_rx_int.resp_p <= item.integrity_value;
  cfg.vif.esc_rx_int.resp_n <= item.integrity_value;
  repeat (item.int_err_cyc) @(posedge cfg.vif.clk);
  drive_response(1'b0);

  if (item.standalone_int_err) return;

  // A direct differential failure returns the sender FSM to Idle. Hold one
  // legal inactive response cell while the still-active native request is
  // admitted again, then complete the normal alternating response.
  @(posedge cfg.vif.clk);
  // This request has already persisted through corruption and recovery; it
  // is native escalation, even if only one response cell remains to be sent.
  if (escalation_active()) drive_response_cells(item, .native_response(1'b1));
endtask : drive_integrity_failure


function bit esc_receiver_rst_safe_driver::escalation_active();
  return cfg.vif.esc_tx.esc_p === 1'b1 && cfg.vif.esc_tx.esc_n === 1'b0;
endfunction : escalation_active


function void esc_receiver_rst_safe_driver::drive_response(bit active);
  cfg.vif.esc_rx_int.resp_p <= active;
  cfg.vif.esc_rx_int.resp_n <= !active;
endfunction : drive_response
