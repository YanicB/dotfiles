#!/bin/bash
# Run the headless plenary test suite
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
nvim --headless --noplugin -u tests/minimal_init.lua \
    -c "PlenaryBustedDirectory tests/devnotes { minimal_init = 'tests/minimal_init.lua', sequential = true }"
