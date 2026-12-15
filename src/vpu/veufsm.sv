///////////////////////////////////////////
// veufsm.sv
//
// Written: Rose Thompson rose@rosethompson.net
// Created: 10 Sept 2026
// Modified: 10 December 2026
//
// Purpose: Sequences the beats of a micro-op in a vector execution unit (integer, floating-point, load/store)
//
// Documentation: RISC-V System on Chip Design
//
// A component of the CORE-V-WALLY configurable RISC-V project.
// https://github.com/openhwgroup/cvw
//
// Copyright (C) 2021-23 Harvey Mudd College & Oklahoma State University
//
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
//
// Licensed under the Solderpad Hardware License v 2.1 (the “License”); you may not use this file
// except in compliance with the License, or, at your option, the Apache License version 2.0. You
// may obtain a copy of the License at
//
// https://solderpad.org/licenses/SHL-2.1/
//
// Unless required by applicable law or agreed to in writing, any work distributed under the
// License is distributed on an “AS IS” BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND,
// either express or implied. See the License for the specific language governing permissions
// and limitations under the License.
////////////////////////////////////////////////////////////////////////////////////////////////

// The EU is idle or busy with one micro-op, and BeatE counts beats 0 to LastBeatE.  The next micro-op is taken as the last
// beat leaves Execute, so back-to-back micro-ops have no bubble.
//
// ReadyD promises that the EU takes the micro-op at the next clock edge, so it is low during a stall.
// LastBeatE and BankLastBeatE must come from controls registered with the micro-op.
//
// A VRF bank holds n = BLEN/(SEW*lanes) beats.  BankBeatE counts the beats of the bank in Execute, 0 to BankLastBeatE = n-1.
// The EU loads its operand bank registers from the stream on BankLoadE: as it takes the micro-op and as each bank's last
// beat leaves.  HoldE stalls the VRF bank stream until the bank's last beat, so the next bank waits at the read ports.
// The stream is held only while a later bank of the micro-op is still to come: in the last bank the micro-op's request has
// left the banks, and the EU works from its bank registers while the stream serves the other EUs.
// An EU whose bank holds one beat ties BankLastBeatE to 0 and never holds.
//
// To pass a beat to Memory use BeatDoneE, which is high once per beat.  BeatValidE is high in every cycle of a stalled beat.

module veufsm #(parameter BEATBITS, BANKBEATBITS) (
  input  logic                    clk, reset,
  input  logic                    LocalStallE,               // stall Execute (hazards, a busy unit)
  input  logic                    ControllerValidD,          // controller has a micro-op for this EU
  input  logic [BEATBITS-1:0]     LastBeatE,                 // index of the micro-op's last beat
  input  logic [BANKBEATBITS-1:0] BankLastBeatE,             // index of the last beat in a VRF bank, n-1
  output logic                    ExecutionUnitReadyD,       // EU can take a micro-op this cycle
  output logic                    CaptureD,                  // EU takes the micro-op in Decode
  output logic [BEATBITS-1:0]     BeatE,                     // beat in Execute
  output logic [BANKBEATBITS-1:0] BankBeatE,                 // beat within the VRF bank in Execute
  output logic                    BeatValidE,                // a beat is in Execute
  output logic                    BeatDoneE,                 // the beat leaves Execute this cycle
  output logic                    ExecutionUnitResultValidE, // the last beat leaves Execute this cycle
  output logic                    HoldE,                     // stall the VRF bank stream: the bank has beats left
  output logic                    BankLoadE                  // load the operand bank registers from the stream
);

  logic                BankDoneE;                            // the bank's last beat leaves Execute
  logic [BEATBITS:0]   BankEndBeatE;                         // index of the bank's last beat, past LastBeatE on an extra beat

  assign BeatDoneE                 = BeatValidE & ~LocalStallE;
  assign ExecutionUnitResultValidE = BeatDoneE & (BeatE == LastBeatE);

  assign ExecutionUnitReadyD = ExecutionUnitResultValidE | ~BeatValidE & ~LocalStallE;
  assign CaptureD            = ControllerValidD & ExecutionUnitReadyD;

  // busy with a micro-op
  flopenr #(1) busyreg(clk, reset, ExecutionUnitReadyD, CaptureD, BeatValidE);

  // beat counter, 0 when idle
  // *** skip beats past vl
  counter #(BEATBITS) beatcounter(clk, reset | ExecutionUnitReadyD, BeatDoneE, BeatE);

  // beat within the bank, back to 0 as the bank's last beat leaves
  assign BankDoneE = BeatDoneE & (BankBeatE == BankLastBeatE);
  counter #(BANKBEATBITS) bankbeatcounter(clk, reset | ExecutionUnitReadyD | BankDoneE, BeatDoneE, BankBeatE);
  assign BankLoadE = CaptureD | BankDoneE;

  // hold until the bank's last beat, unless this is the micro-op's last bank
  assign BankEndBeatE = {1'b0, BeatE} + (BEATBITS+1)'(BankLastBeatE - BankBeatE);
  assign HoldE        = BeatValidE & (BankBeatE != BankLastBeatE) & (BankEndBeatE < {1'b0, LastBeatE});
endmodule
