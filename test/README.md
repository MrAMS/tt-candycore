# Simulation

From the repository root, install Icarus Verilog (11 or later) and the Python requirements, then run:

```sh
python -m pip install -r test/requirements.txt
cd test
make
python -m cocotb_tools.check_results results.xml
```

For gate simulation, place the powered Verilog netlist from the GDS artifact in `test/gate_level_netlist.v`, set `PDK_ROOT` to the directory containing `gf180mcuD`, and run `make GATES=yes` in `test/`. GitHub Actions performs these steps in the GDS workflow.
