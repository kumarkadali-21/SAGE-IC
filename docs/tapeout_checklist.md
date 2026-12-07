# Tape-out readiness checklist

- [ ] Freeze the colour algorithm on a labelled crop/plant dataset and document accuracy limits
- [x] Verify the complete RGB frame protocol and malformed-frame behaviour (all 6 error types)
- [x] Directed and randomized RTL regression against a Python reference model
- [x] Gate-level simulation of the synthesized netlist (generic cells)
- [x] Lint with no unexplained warnings (Verilator -Wall: 0)
- [x] Synthesis review: no latches, no multiple drivers (Yosys)
- [x] Reset synchronisation, async-input synchronisers, latched e-stop and explicit recovery
- [ ] Formal proof of the safety properties (SymbiYosys)
- [ ] Sky130 synthesis report reviewed (cell area, max fanout, unconstrained paths)
- [ ] 25 MHz timing at all required PVT corners (post-route STA, setup and hold)
- [ ] Choose the harness: own pad ring vs Caravel vs Tiny Tapeout (pin budget, see new_ideas.md)
- [ ] Pad ring, ESD, package and I/O electrical design
- [ ] Floorplan, PDN, placement, CTS, routing (LibreLane)
- [ ] Transition / capacitance / fanout clean
- [ ] Power integrity: IR drop, electromigration where supported
- [ ] DRC clean with the shuttle-approved deck
- [ ] LVS clean against the top-level netlist including pads
- [ ] Antenna and density/fill checks
- [ ] GDS review: layers, seal ring, die boundary, labels, top cell
- [ ] Shuttle-specific deliverables and legal/IP requirements
- [ ] Archive tool versions, PDK revision, configs, reports, netlists and GDS checksum

A generated GDS is not tape-out ready until the foundry/shuttle signoff and submission
requirements are met. This prototype must not drive real pesticide equipment without a
separately engineered and certified safety and driver design.
