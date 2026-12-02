# ALERT_ESC Agent

ALERT_ESC UVM Agent is extended from DV library agent classes.

## Description

This agent implements both alert(alert_rx, alert_tx) and escalation (esc_rx,
esc_tx) interface protocols, and can be configured to behave in both host and
device modes. For design documentation, please refer to [alert_handler
spec](../../../top_egret/ip_autogen/alert_handler/README.md).

### Alert Agent

Alert agent supports both synchronous and asynchronous modes.

#### Alert Device Agent

For IPs that send out alerts, it is recommended to attach alert device agents to
the block level testbench.
Please refer to [cip_lib documentation](../cip_lib/README.md)
regarding instructions to configure alert device agent in DV testbenches.

### Escalation Agent

## Reset safe agent roles

Use `alert_esc_rst_safe_agent` for either endpoint of an alert or escalation interface.
Select the protocol and testbench role before component construction.

| Configuration | Testbench role | Driven signals |
| --- | --- | --- |
| `is_alert = 1`, `if_mode = Host` | Alert sender | ALERT |
| `is_alert = 1`, `if_mode = Device` | Alert receiver | ACK and PING |
| `is_alert = 0`, `if_mode = Host` | Escalation sender | Escalation request |
| `is_alert = 0`, `if_mode = Device` | Escalation receiver | Escalation response |

Different instances can use different roles in the same environment.
The agent selects its driver locally, without a global driver override.
All roles use one passive monitor and the existing `alert_esc_seq_item` type.
The agent does not construct coverage groups.
Coverage belongs to the consuming environment.

Set `alert_esc_agent_cfg.reset_domain` and supply the interface through the `vif` configuration entry.
The agent starts no default sequence and raises no objection.
The primary sequence owns its stimulus and responders.
Reset cancels their work, restores driver outputs, and flushes monitor-fed FIFOs.

### Alert commands and observations

An alert command changes one local differential pair.
The driver returns after the pin action, not after the peer responds.
The sequence uses monitor observations to select its next action.
No sequence samples interface pins.

The normal exchange is ALERT assertion, ACK assertion, ALERT release, then ACK release.
Initialization uses an invalid ACK pair and an invalid ALERT response before both return to valid levels.
Startup and later initialization use the same commands.
The driver does not start initialization on its own.

The monitor publishes `AlertEscObsAlertPins` on the first sample after reset and on subsequent pin changes.
Each item contains the sampled ALERT, ACK, and PING pairs and reference-clock metadata.
It also publishes START, COMPLETE, PING, and initialization boundaries.
A normal completion requires an observed ACK; idle pins alone are insufficient.
These observations do not identify the internal cause of an alert or prove correct protocol timing.
The monitor does not create a timeout transaction from silence.

Monitor items are immutable.
A sequence creates a separate command item.
Each independent consumer must have its own FIFO subscription.

### Receive alerts and generate pings

Start one `alert_receiver_rst_safe_response_seq` on an alert-receiver sequencer.
It performs initialization, then handles native alerts and ping responses through the same ACK flow.
It owns `req_analysis_fifo`.
Peer waits remain in the sequence; only driver commands change ACK.

Leave `ack_permission` null for automatic acknowledgement.
For controlled acknowledgement, create a zero-token semaphore in each primary `main_thread()` execution.
Supply its handle before generating the first alert.
Release one token after the required CSR action.
The responder obtains permission before requesting the ACK command.
The driver has no semaphore handle.
Do not release a token to cancel a wait during reset.

When pings are required, also start `alert_receiver_rst_safe_ping_seq`.
Assign its `delay_sequencer_h` from `protocol_delay_agent.sequencer`.
It owns the separate `rsp_analysis_fifo`.
It waits for initialization, runs a delay sequence, and submits a PING toggle.
Both toggle directions request a ping.
The ACK responder remains available during the delay and response wait.
ACK and PING commands use the sequencer's default FIFO arbitration without explicit priorities.
Each command completes its local pin action without waiting for the peer.
Thus a PING command does not hold the driver for the full exchange or prevent ACK service.

At normal shutdown, call `request_stop()` on the ping producer and wait for `wait_for_stop()`.
Keep the ACK responder running until the pending exchange finishes.
Then stop the responder.
Destructive reset instead cancels both sequences through the reset-safe flow.
Bounded missing-response checking remains separate work.

### Send alerts

Start one sender protocol sequence per channel.
Use `alert_esc_rst_safe_alert_seq` for a finite native-alert workload.
Set `num_alerts` and `response_delay` before starting it.
The sequence also handles observed ping and initialization requests while it runs.
A finite sequence returns after its workload completes; it is not an idle background responder.

Use `alert_esc_rst_safe_response_seq` for a response-only service.
On an alert channel it uses the same sender protocol flow without generating native alerts.
Set `response_delay` and `omit_response` before starting it.
Do not run this service beside a native sender on the same sequencer.
Tests that previously used competing sender sequences must adapt their stimulus ownership.

A driver command does not indicate handshake completion.
A later CSR operation that depends on completion must use the sequence return or independent monitor evidence.
An initialization request interrupts the physical handshake without completing it.
Pending native stimulus resumes after initialization unless destructive reset cancels the sequence.
The exact simultaneous native-alert and ping priority remains a separate specification question.

### Escalation commands

Use `esc_sender_rst_safe_seq` for `EscAssert`, `EscRelease`, or `EscPing`.
`EscAssert` leaves the request asserted after the command returns.
Select its hold interval with a delay sequence, then issue `EscRelease`.
`EscPing` drives a one-clock pulse.

On an escalation-receiver channel, `alert_esc_rst_safe_response_seq` converts each monitored request into a separate response command.
The existing escalation driver retains its response timing and fault controls.
The common monitor records physical requests and response changes without using DUT state to suppress an observation.
Detailed response-pattern checking and sustained-escalation checking remain separate work.

### Timing controls

`esc_alert_rst_safe_config_params` contains named receiver timing constraints.
It retains the configured ACK ranges, fast-receiver setting, and ping intervals.
Initialization uses independent assertion and release delays.
Asynchronous receiver frequency is selected at build and then remains fixed.
The sender retains the configured reference frequency for its asynchronous clock.

`protocol_delay_agent` counts endpoint clocks and observes the existing reset pin.
It does not drive another reset.
Delay sequences and protocol sequences are terminated by the same destructive reset.

### CIP integration

`cip_rst_safe_base_env` constructs the consolidated agent for DUT alert outputs.
It connects independent observations to the scoreboard, functional sequence, and retained post-sequence check.
`cip_rand_rst_safe_base_vseq` owns ACK responders and ping producers.
Only the outer sequence starts these services; stress children reuse them.
Each reset starts a new execution with fresh sequence objects.

Call `alerts_ready()` before stimulus that requires initialization.
It uses observed initialization rather than mutable agent handshake fields.
Its receipt is cleared on reset and retained across stress-child handoffs.

Import `rst_safe_alert_test.hjson` and `rst_safe_alert_test_testplan.hjson` for the common software alert test.
The test name is `{name}_rst_safe_alert_test`.
It selects the block's common test and `cip_rst_safe_alert_test_vseq`, without a block-specific sequence shell.
This workload retains `+en_scb=0` and sequence-owned software checks.
It disables pings, controls ACK permission, and checks starts, pending writes, completions, and quiet intervals.
It does not prove block-specific alert sources or complete protocol checking.

The common checker retains its current native-alert policy.
Intermediate pin observations do not change that policy.
The separate CIP alert coverage set, missing-response checks, assertion design, and replacement of the post-sequence check remain deferred.
Use the service logs and workload counts to confirm that a regression executed the intended path.
